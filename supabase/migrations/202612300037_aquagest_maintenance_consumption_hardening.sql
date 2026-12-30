-- Harden maintenance material consumption against invalid quantities, costs and closed work orders.
create or replace function public.record_maintenance_part(
 p_work_order_id uuid,
 p_item_id uuid,
 p_quantity numeric,
 p_notes text default null
) returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
 v_order public.work_orders%rowtype;
 v_item public.inventory_items%rowtype;
 v_id uuid;
 v_cost numeric(14,2);
 v_notes text;
begin
 if auth.uid() is null then
  raise exception 'Sessão inválida.';
 end if;
 if p_work_order_id is null or p_item_id is null then
  raise exception 'Ordem de trabalho e artigo são obrigatórios.';
 end if;
 if p_quantity is null or p_quantity::text in ('NaN','Infinity','-Infinity') or p_quantity<=0 or p_quantity>99999999999.999 then
  raise exception 'A quantidade deve ser finita, positiva e válida.';
 end if;

 select * into v_order
 from public.work_orders
 where id=p_work_order_id
 for update;
 if not found then
  raise exception 'Ordem de trabalho não encontrada.';
 end if;
 if v_order.status in ('completed','cancelled') then
  raise exception 'Não é possível consumir materiais numa ordem concluída ou cancelada.';
 end if;
 if not private.has_org_role(v_order.org_id,array['owner','admin','manager','technician']) then
  raise exception 'Sem permissão para registar materiais.';
 end if;

 select * into v_item
 from public.inventory_items
 where id=p_item_id and org_id=v_order.org_id
 for update;
 if not found then
  raise exception 'Artigo de inventário não encontrado nesta organização.';
 end if;
 if v_item.quantity is null or v_item.quantity<0 or v_item.unit_cost is null or v_item.unit_cost<0 then
  raise exception 'O artigo tem stock ou custo inválido. Corrige o artigo antes de continuar.';
 end if;
 if v_item.quantity<p_quantity then
  raise exception 'Stock insuficiente. Disponível: %',v_item.quantity;
 end if;

 v_cost:=round(p_quantity*v_item.unit_cost,2);
 if v_cost is null or v_cost<0 or v_cost>99999999999999.99 then
  raise exception 'O custo calculado excede o limite permitido.';
 end if;
 v_notes:=nullif(left(trim(coalesce(p_notes,'')),1000),'');

 update public.inventory_items
 set quantity=quantity-p_quantity
 where id=v_item.id;

 insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by)
 values(v_order.org_id,v_item.id,'out',p_quantity,v_order.code,
  coalesce(v_notes,'Consumo na ordem de trabalho'),auth.uid());

 insert into public.maintenance_parts(org_id,work_order_id,item_id,quantity,unit_cost,used_by)
 values(v_order.org_id,v_order.id,v_item.id,p_quantity,v_item.unit_cost,auth.uid())
 returning id into v_id;

 update public.work_orders
 set actual_cost=coalesce(actual_cost,0)+v_cost
 where id=v_order.id;

 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_order.org_id,auth.uid(),'maintenance.part_used','maintenance_parts',v_id,
  jsonb_build_object('work_order_id',v_order.id,'item_id',v_item.id,'quantity',p_quantity,'cost',v_cost));

 return v_id;
end;
$$;

revoke all on function public.record_maintenance_part(uuid,uuid,numeric,text) from public,anon;
grant execute on function public.record_maintenance_part(uuid,uuid,numeric,text) to authenticated;
