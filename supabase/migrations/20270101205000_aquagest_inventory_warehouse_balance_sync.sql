-- Keep item balances aligned with warehouse assignments and movement transactions.
create or replace function private.sync_inventory_item_location_balance()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if TG_OP='INSERT' then
  if new.stock_location_id is not null then insert into public.stock_balances(org_id,location_id,item_id,quantity) values(new.org_id,new.stock_location_id,new.id,new.quantity) on conflict(org_id,location_id,item_id) do nothing;end if;
 elsif new.stock_location_id is distinct from old.stock_location_id then
  if old.stock_location_id is not null then update public.stock_balances set quantity=0,updated_at=now() where org_id=old.org_id and location_id=old.stock_location_id and item_id=old.id;end if;
  if new.stock_location_id is not null then insert into public.stock_balances(org_id,location_id,item_id,quantity) values(new.org_id,new.stock_location_id,new.id,new.quantity) on conflict(org_id,location_id,item_id) do update set quantity=excluded.quantity,updated_at=now();end if;
 end if;return new;
end $$;
drop trigger if exists inventory_items_location_balance_sync on public.inventory_items;
create trigger inventory_items_location_balance_sync after insert or update of stock_location_id on public.inventory_items for each row execute function private.sync_inventory_item_location_balance();
create or replace function private.record_inventory_movement(p_item_id uuid,p_movement_type text,p_quantity numeric,p_reference text default null,p_notes text default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_item public.inventory_items%rowtype;v_id uuid;v_role text;v_new numeric;v_balance numeric;
begin
if auth.uid() is null then raise exception 'Sessão inválida.';end if;
if p_movement_type not in ('in','out','adjustment') then raise exception 'Tipo de movimento inválido.';end if;
if p_quantity is null or p_quantity<=0 then raise exception 'A quantidade deve ser superior a zero.';end if;
select * into v_item from public.inventory_items where id=p_item_id for update;
if not found then raise exception 'Artigo não encontrado.';end if;
select role into v_role from public.organization_members where org_id=v_item.org_id and user_id=auth.uid();
if v_role is null or v_role not in ('owner','admin','manager','technician') then raise exception 'Sem permissão para movimentar inventário.';end if;
if p_movement_type='out' and v_item.quantity<p_quantity then raise exception 'Stock insuficiente. Disponível: %',v_item.quantity;end if;
v_new:=case when p_movement_type='in' then v_item.quantity+p_quantity when p_movement_type='out' then v_item.quantity-p_quantity else p_quantity end;
update public.inventory_items set quantity=v_new where id=v_item.id;
if v_item.stock_location_id is not null then
 select quantity into v_balance from public.stock_balances where org_id=v_item.org_id and location_id=v_item.stock_location_id and item_id=v_item.id for update;
 if v_balance is null then insert into public.stock_balances(org_id,location_id,item_id,quantity) values(v_item.org_id,v_item.stock_location_id,v_item.id,v_new);
 else update public.stock_balances set quantity=case when p_movement_type='in' then quantity+p_quantity when p_movement_type='out' then quantity-p_quantity else p_quantity end,updated_at=now() where org_id=v_item.org_id and location_id=v_item.stock_location_id and item_id=v_item.id;end if;
end if;
insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by) values(v_item.org_id,v_item.id,p_movement_type,p_quantity,p_reference,p_notes,auth.uid()) returning id into v_id;
insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details) values(v_item.org_id,auth.uid(),'inventory.movement','inventory_movements',v_id,jsonb_build_object('item_id',v_item.id,'type',p_movement_type,'quantity',p_quantity,'new_stock',v_new));
return v_id;
end $$;
-- Sale RPC uses stock_balances for the selected warehouse; an item with no balance
-- in another warehouse is unavailable there rather than borrowing global stock.
create or replace function public.record_inventory_sale(p_location_id uuid,p_items jsonb,p_payment_method_id uuid,p_reference text default null,p_customer_id uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_org uuid;v_user uuid:=auth.uid();v_method public.inventory_payment_methods%rowtype;v_sale uuid;v_number text;v_total numeric(14,2):=0;v_item jsonb;v_product public.inventory_items%rowtype;v_qty numeric(14,3);v_price numeric(14,2);v_balance numeric(14,3);v_line numeric(14,2);v_count integer:=0;
begin
if v_user is null then raise exception 'Sessão inválida.';end if;
if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 or jsonb_array_length(p_items)>100 then raise exception 'Adiciona pelo menos um produto à venda.';end if;
select org_id into v_org from public.stock_locations where id=p_location_id and is_active;
if v_org is null then raise exception 'Armazém inválido ou inactivo.';end if;
if not private.has_org_role(v_org,array['owner','admin','manager','cashier']) then raise exception 'Sem permissão para vender produtos.';end if;
select * into v_method from public.inventory_payment_methods where id=p_payment_method_id and org_id=v_org and is_active;
if not found then raise exception 'Método de pagamento inválido.';end if;
if v_method.requires_reference and nullif(trim(coalesce(p_reference,'')),'') is null then raise exception 'Este método exige referência de pagamento.';end if;
if p_customer_id is not null and not exists(select 1 from public.customers where id=p_customer_id and org_id=v_org) then raise exception 'Cliente não pertence à organização.';end if;
insert into public.inventory_sales(org_id,location_id,customer_id,payment_method_id,payment_reference,subtotal,total_amount,created_by) values(v_org,p_location_id,p_customer_id,p_payment_method_id,nullif(trim(p_reference),''),0,0,v_user) returning id,sale_number into v_sale,v_number;
for v_item in select value from jsonb_array_elements(p_items) loop
v_qty:=nullif(v_item->>'quantity','')::numeric;if v_qty is null or v_qty<=0 or v_qty>999999999 then raise exception 'Quantidade inválida.';end if;
select * into v_product from public.inventory_items where id=(v_item->>'item_id')::uuid and org_id=v_org for update;
if not found or not v_product.is_active or v_product.product_type<>'sale' then raise exception 'Produto não disponível para venda.';end if;
select quantity into v_balance from public.stock_balances where org_id=v_org and location_id=p_location_id and item_id=v_product.id for update;
if v_balance is null then v_balance:=case when v_product.stock_location_id is null or v_product.stock_location_id=p_location_id then v_product.quantity else 0 end;end if;
if v_balance<v_qty then raise exception 'Stock insuficiente para %. Disponível neste armazém: %',v_product.name,v_balance;end if;
v_price:=round(v_product.sale_price,2);v_line:=round(v_qty*v_price,2);v_total:=v_total+v_line;
update public.stock_balances set quantity=quantity-v_qty,updated_at=now() where org_id=v_org and location_id=p_location_id and item_id=v_product.id;
if not found then insert into public.stock_balances(org_id,location_id,item_id,quantity) values(v_org,p_location_id,v_product.id,v_balance-v_qty);end if;
update public.inventory_items set quantity=greatest(0,quantity-v_qty) where id=v_product.id;
insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by) values(v_org,v_product.id,'out',v_qty,v_number,'Venda POS · '+v_method.name,v_user);
insert into public.inventory_sale_items(org_id,sale_id,item_id,description,quantity,unit_price,line_total) values(v_org,v_sale,v_product.id,v_product.name,v_qty,v_price,v_line);v_count:=v_count+1;
end loop;
update public.inventory_sales set subtotal=v_total,total_amount=v_total where id=v_sale;
insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details) values(v_org,v_user,'inventory.sale_confirmed','inventory_sales',v_sale,jsonb_build_object('sale_number',v_number,'total',v_total,'lines',v_count,'method',v_method.code,'location_id',p_location_id));
return jsonb_build_object('sale_id',v_sale,'sale_number',v_number,'total_amount',v_total,'lines',v_count);
end $$;
notify pgrst,'reload schema';
