-- Ensure the maintenance cost ledger exists in every deployed AquaGest database.
create table if not exists public.maintenance_cost_entries (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 work_order_id uuid not null references public.work_orders(id) on delete restrict,
 description text not null check (char_length(trim(description)) between 1 and 180),
 amount numeric(14,2) not null check (amount > 0 and amount <= 99999999999999.99),
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 constraint maintenance_cost_entries_id_org_unique unique (id,org_id)
);
create index if not exists maintenance_cost_entries_org_order_created_idx
 on public.maintenance_cost_entries(org_id,work_order_id,created_at desc);
alter table public.maintenance_cost_entries enable row level security;
drop policy if exists maintenance_cost_entries_select on public.maintenance_cost_entries;
create policy maintenance_cost_entries_select on public.maintenance_cost_entries
 for select to authenticated using (private.has_org_role(org_id,array['owner','admin','manager','technician']));
revoke all on public.maintenance_cost_entries from anon,authenticated;
grant select on public.maintenance_cost_entries to authenticated;
create or replace function public.record_maintenance_cost(p_work_order_id uuid,p_description text,p_amount numeric)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_order public.work_orders%rowtype; v_id uuid; v_description text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if p_work_order_id is null then raise exception 'A ordem de trabalho é obrigatória.'; end if;
 if p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity') or p_amount<=0 or p_amount>99999999999999.99 then raise exception 'O custo deve ser finito, positivo e válido.'; end if;
 v_description:=nullif(left(trim(coalesce(p_description,'')),180),'');
 if v_description is null then raise exception 'A descrição do custo é obrigatória.'; end if;
 select * into v_order from public.work_orders where id=p_work_order_id for update;
 if not found then raise exception 'Ordem de trabalho não encontrada.'; end if;
 if v_order.status in ('completed','cancelled') then raise exception 'Não é possível registar custos numa ordem concluída ou cancelada.'; end if;
 if not private.has_org_role(v_order.org_id,array['owner','admin','manager','technician']) then raise exception 'Sem permissão para registar custos.'; end if;
 insert into public.maintenance_cost_entries(org_id,work_order_id,description,amount,created_by)
 values(v_order.org_id,v_order.id,v_description,round(p_amount,2),auth.uid()) returning id into v_id;
 update public.work_orders set actual_cost=coalesce(actual_cost,0)+round(p_amount,2) where id=v_order.id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_order.org_id,auth.uid(),'maintenance.cost_recorded','maintenance_cost_entries',v_id,
 jsonb_build_object('work_order_id',v_order.id,'amount',round(p_amount,2),'description',v_description));
 return v_id;
end $$;
revoke all on function public.record_maintenance_cost(uuid,text,numeric) from public,anon;
grant execute on function public.record_maintenance_cost(uuid,text,numeric) to authenticated;
notify pgrst,'reload schema';
