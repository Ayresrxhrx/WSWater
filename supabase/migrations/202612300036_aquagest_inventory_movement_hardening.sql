-- Inventory movement RPC hardening: tenant authorization, finite quantities and bounded text.
create or replace function public.record_inventory_movement(
 p_item_id uuid,
 p_movement_type text,
 p_quantity numeric,
 p_reference text default null,
 p_notes text default null
) returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
 v_item public.inventory_items%rowtype;
 v_id uuid;
 v_new numeric;
 v_reference text;
 v_notes text;
begin
 if auth.uid() is null then
  raise exception 'Sessão inválida.';
 end if;
 if p_item_id is null then
  raise exception 'Artigo inválido.';
 end if;
 if p_movement_type not in ('in','out','adjustment') then
  raise exception 'Tipo de movimento inválido.';
 end if;
 if p_quantity is null or p_quantity::text in ('NaN','Infinity','-Infinity') or p_quantity<=0 or p_quantity>99999999999.999 then
  raise exception 'A quantidade deve ser finita, positiva e válida.';
 end if;
 if p_movement_type='adjustment' and p_quantity>99999999999.999 then
  raise exception 'O stock ajustado excede o limite permitido.';
 end if;

 select * into v_item
 from public.inventory_items
 where id=p_item_id
 for update;

 if not found then
  raise exception 'Artigo não encontrado.';
 end if;
 if not private.has_org_role(v_item.org_id,array['owner','admin','manager','technician']) then
  raise exception 'Sem permissão para movimentar inventário nesta organização.';
 end if;
 if v_item.quantity is null or v_item.quantity<0 then
  raise exception 'O stock actual está inconsistente. Corrige o artigo antes de movimentar.';
 end if;
 if p_movement_type='out' and v_item.quantity<p_quantity then
  raise exception 'Stock insuficiente. Disponível: %',v_item.quantity;
 end if;

 v_new:=case
  when p_movement_type='in' then v_item.quantity+p_quantity
  when p_movement_type='out' then v_item.quantity-p_quantity
  else p_quantity
 end;
 if v_new<0 or v_new>99999999999.999 then
  raise exception 'O resultado do movimento excede o intervalo de stock permitido.';
 end if;

 v_reference:=nullif(left(trim(coalesce(p_reference,'')),120),'');
 v_notes:=nullif(left(trim(coalesce(p_notes,'')),1000),'');

 update public.inventory_items
 set quantity=v_new
 where id=v_item.id;

 insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by)
 values(v_item.org_id,v_item.id,p_movement_type,p_quantity,v_reference,v_notes,auth.uid())
 returning id into v_id;

 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_item.org_id,auth.uid(),'inventory.movement','inventory_movements',v_id,
  jsonb_build_object('item_id',v_item.id,'type',p_movement_type,'quantity',p_quantity,'new_stock',v_new));

 return v_id;
end;
$$;

revoke all on function public.record_inventory_movement(uuid,text,numeric,text,text) from public,anon;
grant execute on function public.record_inventory_movement(uuid,text,numeric,text,text) to authenticated;
