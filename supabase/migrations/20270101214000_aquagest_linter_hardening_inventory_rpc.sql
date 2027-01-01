-- Remove redundant policies/indexes and expose audited writes through invoker wrappers.
drop index if exists public.stock_balances_org_location_item_uidx;
drop policy if exists inventory_categories_manage on public.inventory_categories;
drop policy if exists inventory_payment_methods_manage on public.inventory_payment_methods;
drop policy if exists inventory_categories_insert on public.inventory_categories;
create policy inventory_categories_insert on public.inventory_categories for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists inventory_categories_update on public.inventory_categories;
create policy inventory_categories_update on public.inventory_categories for update to authenticated using(private.has_org_role(org_id,array['owner','admin','manager'])) with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists inventory_categories_delete on public.inventory_categories;
create policy inventory_categories_delete on public.inventory_categories for delete to authenticated using(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists inventory_payment_methods_insert on public.inventory_payment_methods;
create policy inventory_payment_methods_insert on public.inventory_payment_methods for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists inventory_payment_methods_update on public.inventory_payment_methods;
create policy inventory_payment_methods_update on public.inventory_payment_methods for update to authenticated using(private.has_org_role(org_id,array['owner','admin','manager'])) with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists inventory_payment_methods_delete on public.inventory_payment_methods;
create policy inventory_payment_methods_delete on public.inventory_payment_methods for delete to authenticated using(private.has_org_role(org_id,array['owner','admin','manager']));
create or replace function private.record_inventory_sale(p_location_id uuid,p_items jsonb,p_payment_method_id uuid,p_reference text default null,p_customer_id uuid default null)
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
revoke all on function private.record_inventory_sale(uuid,jsonb,uuid,text,uuid) from public,anon,authenticated;
grant usage on schema private to authenticated;
grant execute on function private.record_inventory_sale(uuid,jsonb,uuid,text,uuid) to authenticated;
create or replace function public.record_inventory_sale(p_location_id uuid,p_items jsonb,p_payment_method_id uuid,p_reference text default null,p_customer_id uuid default null)
returns jsonb language sql security invoker set search_path='' as $$ select private.record_inventory_sale(p_location_id,p_items,p_payment_method_id,p_reference,p_customer_id); $$;
revoke all on function public.record_inventory_sale(uuid,jsonb,uuid,text,uuid) from public,anon;
grant execute on function public.record_inventory_sale(uuid,jsonb,uuid,text,uuid) to authenticated;
create or replace function private.record_maintenance_cost(p_work_order_id uuid,p_description text,p_amount numeric)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_order public.work_orders%rowtype;v_id uuid;v_description text;
begin
if auth.uid() is null then raise exception 'Sessão inválida.';end if;
if p_work_order_id is null then raise exception 'A ordem de trabalho é obrigatória.';end if;
if p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity') or p_amount<=0 or p_amount>99999999999999.99 then raise exception 'O custo deve ser finito, positivo e válido.';end if;
v_description:=nullif(left(trim(coalesce(p_description,'')),180),'');if v_description is null then raise exception 'A descrição do custo é obrigatória.';end if;
select * into v_order from public.work_orders where id=p_work_order_id for update;if not found then raise exception 'Ordem de trabalho não encontrada.';end if;
if v_order.status in ('completed','cancelled') then raise exception 'Não é possível registar custos numa ordem concluída ou cancelada.';end if;
if not private.has_org_role(v_order.org_id,array['owner','admin','manager','technician']) then raise exception 'Sem permissão para registar custos.';end if;
insert into public.maintenance_cost_entries(org_id,work_order_id,description,amount,created_by) values(v_order.org_id,v_order.id,v_description,round(p_amount,2),auth.uid()) returning id into v_id;
update public.work_orders set actual_cost=coalesce(actual_cost,0)+round(p_amount,2) where id=v_order.id;
insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details) values(v_order.org_id,auth.uid(),'maintenance.cost_recorded','maintenance_cost_entries',v_id,jsonb_build_object('work_order_id',v_order.id,'amount',round(p_amount,2),'description',v_description));
return v_id;
end $$;
revoke all on function private.record_maintenance_cost(uuid,text,numeric) from public,anon,authenticated;
grant execute on function private.record_maintenance_cost(uuid,text,numeric) to authenticated;
create or replace function public.record_maintenance_cost(p_work_order_id uuid,p_description text,p_amount numeric)
returns uuid language sql security invoker set search_path='' as $$ select private.record_maintenance_cost(p_work_order_id,p_description,p_amount); $$;
revoke all on function public.record_maintenance_cost(uuid,text,numeric) from public,anon;
grant execute on function public.record_maintenance_cost(uuid,text,numeric) to authenticated;
notify pgrst,'reload schema';
