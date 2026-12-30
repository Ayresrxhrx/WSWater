-- Atomic maintenance part consumption and safer generic audit trigger return.
create or replace function private.audit_business_row()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_row jsonb; v_org uuid; v_id uuid;
begin
 v_row:=case when TG_OP='DELETE' then to_jsonb(OLD) else to_jsonb(NEW) end;
 v_org:=private.try_uuid(v_row->>'org_id');
 v_id:=private.try_uuid(v_row->>'id');
 if v_org is not null and v_id is not null and auth.uid() is not null then
  insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
  values(v_org,auth.uid(),lower(TG_TABLE_NAME)||'.'||lower(TG_OP),TG_TABLE_NAME,v_id,jsonb_build_object('operation',TG_OP));
 end if;
 if TG_OP='DELETE' then return OLD; else return NEW; end if;
end;
$$;

create or replace function public.record_maintenance_part(p_work_order_id uuid,p_item_id uuid,p_quantity numeric,p_notes text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_order public.work_orders%rowtype; v_item public.inventory_items%rowtype; v_id uuid; v_cost numeric(14,2);
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if p_quantity is null or p_quantity<=0 then raise exception 'A quantidade deve ser superior a zero.'; end if;
 select * into v_order from public.work_orders where id=p_work_order_id for update;
 if not found then raise exception 'Ordem de trabalho não encontrada.'; end if;
 if not private.has_org_role(v_order.org_id,array['owner','admin','manager','technician']) then raise exception 'Sem permissão para registar materiais.'; end if;
 select * into v_item from public.inventory_items where id=p_item_id and org_id=v_order.org_id for update;
 if not found then raise exception 'Artigo de inventário não encontrado.'; end if;
 if v_item.quantity<p_quantity then raise exception 'Stock insuficiente. Disponível: %',v_item.quantity; end if;
 v_cost:=round(p_quantity*v_item.unit_cost,2);
 update public.inventory_items set quantity=quantity-p_quantity where id=v_item.id;
 insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by)
 values(v_order.org_id,v_item.id,'out',p_quantity,v_order.code,coalesce(p_notes,'Consumo na ordem de trabalho'),auth.uid());
 insert into public.maintenance_parts(org_id,work_order_id,item_id,quantity,unit_cost,used_by)
 values(v_order.org_id,v_order.id,v_item.id,p_quantity,v_item.unit_cost,auth.uid()) returning id into v_id;
 update public.work_orders set actual_cost=actual_cost+v_cost where id=v_order.id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_order.org_id,auth.uid(),'maintenance.part_used','maintenance_parts',v_id,jsonb_build_object('work_order_id',v_order.id,'item_id',v_item.id,'quantity',p_quantity,'cost',v_cost));
 return v_id;
end;
$$;
revoke all on function public.record_maintenance_part(uuid,uuid,numeric,text) from public;
grant execute on function public.record_maintenance_part(uuid,uuid,numeric,text) to authenticated;
