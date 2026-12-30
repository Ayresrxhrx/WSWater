create index if not exists idx_work_orders_org_status_due on public.work_orders(org_id,status,due_at);
create index if not exists idx_complaints_org_status_created on public.complaints(org_id,status,created_at desc);
create index if not exists idx_inventory_movements_org_created on public.inventory_movements(org_id,created_at desc);
create index if not exists idx_quality_samples_org_sampled on public.water_quality_samples(org_id,sampled_at desc);
create index if not exists idx_reservoir_readings_org_measured on public.reservoir_readings(org_id,measured_at desc);

create or replace function public.record_inventory_movement(
 p_item_id uuid,p_movement_type text,p_quantity numeric,p_reference text default null,p_notes text default null
) returns uuid language plpgsql security invoker set search_path=''
as $$
declare v_item public.inventory_items%rowtype; v_id uuid; v_role text; v_new numeric;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if p_movement_type not in ('in','out','adjustment') then raise exception 'Tipo de movimento inválido.'; end if;
 if p_quantity is null or p_quantity<=0 then raise exception 'A quantidade deve ser superior a zero.'; end if;
 select * into v_item from public.inventory_items where id=p_item_id for update;
 if not found then raise exception 'Artigo não encontrado.'; end if;
 select role into v_role from public.organization_members where org_id=v_item.org_id and user_id=auth.uid();
 if v_role is null or v_role not in ('owner','admin','manager','technician') then raise exception 'Sem permissão para movimentar inventário.'; end if;
 if p_movement_type='out' and v_item.quantity<p_quantity then raise exception 'Stock insuficiente. Disponível: %',v_item.quantity; end if;
 v_new:=case when p_movement_type='in' then v_item.quantity+p_quantity when p_movement_type='out' then v_item.quantity-p_quantity else p_quantity end;
 update public.inventory_items set quantity=v_new where id=v_item.id;
 insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by)
 values(v_item.org_id,v_item.id,p_movement_type,p_quantity,p_reference,p_notes,auth.uid()) returning id into v_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_item.org_id,auth.uid(),'inventory.movement','inventory_movements',v_id,jsonb_build_object('item_id',v_item.id,'type',p_movement_type,'quantity',p_quantity,'new_stock',v_new));
 return v_id;
end;
$$;
revoke all on function public.record_inventory_movement(uuid,text,numeric,text,text) from public;
grant execute on function public.record_inventory_movement(uuid,text,numeric,text,text) to authenticated;
