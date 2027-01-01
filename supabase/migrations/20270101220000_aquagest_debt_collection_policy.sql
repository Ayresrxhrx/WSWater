create table if not exists public.debt_collection_policies (
 org_id uuid primary key references public.organizations(id) on delete cascade,
 overdue_days_before_cut integer not null default 30 check(overdue_days_before_cut between 1 and 365),
 notice_days_before_cut integer not null default 5 check(notice_days_before_cut between 0 and 90),
 email_notice_enabled boolean not null default true,
 sms_notice_enabled boolean not null default false,
 updated_at timestamptz not null default now(),
 updated_by uuid references auth.users(id)
);
alter table public.debt_collection_policies enable row level security;
drop policy if exists debt_collection_policy_read on public.debt_collection_policies;
create policy debt_collection_policy_read on public.debt_collection_policies for select to authenticated using(private.has_org_role(org_id,array['owner','admin','manager','finance','customer_service']));
create or replace function public.save_debt_collection_policy(p_org_id uuid,p_overdue_days_before_cut integer,p_notice_days_before_cut integer,p_email_notice_enabled boolean,p_sms_notice_enabled boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if not private.has_org_role(p_org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para configurar a política de cobrança.'; end if;
 if p_overdue_days_before_cut not between 1 and 365 or p_notice_days_before_cut not between 0 and 90 then raise exception 'Os prazos configurados estão fora dos limites permitidos.'; end if;
 insert into public.debt_collection_policies(org_id,overdue_days_before_cut,notice_days_before_cut,email_notice_enabled,sms_notice_enabled,updated_by)
 values(p_org_id,p_overdue_days_before_cut,p_notice_days_before_cut,coalesce(p_email_notice_enabled,true),coalesce(p_sms_notice_enabled,false),auth.uid())
 on conflict(org_id) do update set overdue_days_before_cut=excluded.overdue_days_before_cut,notice_days_before_cut=excluded.notice_days_before_cut,email_notice_enabled=excluded.email_notice_enabled,sms_notice_enabled=excluded.sms_notice_enabled,updated_at=now(),updated_by=auth.uid();
 insert into public.audit_log(org_id,actor_id,action,entity_table,details)
 values(p_org_id,auth.uid(),'debt_collection.policy_updated','debt_collection_policies',jsonb_build_object('overdue_days_before_cut',p_overdue_days_before_cut,'notice_days_before_cut',p_notice_days_before_cut,'email_notice_enabled',p_email_notice_enabled,'sms_notice_enabled',p_sms_notice_enabled));
 return jsonb_build_object('success',true);
end $$;
revoke all on function public.save_debt_collection_policy(uuid,integer,integer,boolean,boolean) from public,anon;
grant execute on function public.save_debt_collection_policy(uuid,integer,integer,boolean,boolean) to authenticated;
notify pgrst,'reload schema';