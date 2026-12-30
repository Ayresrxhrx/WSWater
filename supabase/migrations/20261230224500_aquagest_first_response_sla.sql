-- Complete first-response SLA deadlines and make overdue schedules catch up once.
alter table public.customer_service_cases
 add column if not exists first_response_due_at timestamptz,
 add column if not exists first_response_at timestamptz;

create or replace function private.apply_customer_case_sla()
returns trigger
language plpgsql
set search_path=''
as $$
declare
 v_first_response integer;
 v_resolution integer;
begin
 select p.first_response_minutes,p.resolution_minutes
 into v_first_response,v_resolution
 from public.service_level_policies p
 where p.org_id=new.org_id and p.category=new.category
   and p.priority=new.priority and p.is_active=true
 limit 1;

 if new.first_response_due_at is null and v_first_response is not null then
  new.first_response_due_at:=coalesce(new.created_at,now())+make_interval(mins=>v_first_response);
 end if;
 if new.due_at is null and v_resolution is not null then
  new.due_at:=coalesce(new.created_at,now())+make_interval(mins=>v_resolution);
 end if;
 return new;
end;
$$;

update public.customer_service_cases c
set first_response_due_at=c.created_at+make_interval(mins=>p.first_response_minutes),
    due_at=coalesce(c.due_at,c.created_at+make_interval(mins=>p.resolution_minutes))
from public.service_level_policies p
where p.org_id=c.org_id and p.category=c.category and p.priority=c.priority
  and p.is_active=true and c.first_response_due_at is null;

create or replace function public.enqueue_due_aquagest_reports(p_org_id uuid)
returns integer
language plpgsql
security invoker
set search_path=''
as $$
declare r record; v_count integer:=0; v_next timestamptz;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then
  raise exception 'Sem permissão para agendar relatórios';
 end if;
 for r in
  select id,report_key,frequency,next_run_at
  from public.scheduled_reports
  where org_id=p_org_id and is_active=true and next_run_at<=now()
  order by next_run_at for update
 loop
  insert into public.report_runs(org_id,scheduled_report_id,report_key,status)
  values(p_org_id,r.id,r.report_key,'queued');
  v_next:=r.next_run_at;
  while v_next<=now() loop
   v_next:=case r.frequency when 'daily' then v_next+interval '1 day'
    when 'weekly' then v_next+interval '7 days'
    else v_next+interval '1 month' end;
  end loop;
  update public.scheduled_reports set last_run_at=now(),next_run_at=v_next,updated_at=now()
  where id=r.id;
  v_count:=v_count+1;
 end loop;
 return v_count;
end;
$$;
revoke execute on function public.enqueue_due_aquagest_reports(uuid) from public,anon;
grant execute on function public.enqueue_due_aquagest_reports(uuid) to authenticated;

create or replace function public.enqueue_due_aquagest_scheduled_reports()
returns integer language plpgsql security definer set search_path=''
as $$
declare r record; v_count integer:=0; v_next timestamptz;
begin
 if coalesce(auth.role(),'postgres') not in ('postgres','service_role') then
  raise exception 'Apenas o agendador do sistema pode executar esta rotina';
 end if;
 for r in select id,org_id,report_key,frequency,next_run_at from public.scheduled_reports
  where is_active=true and next_run_at<=now() order by next_run_at for update skip locked limit 100
 loop
  insert into public.report_runs(org_id,scheduled_report_id,report_key,status)
  values(r.org_id,r.id,r.report_key,'queued');
  v_next:=r.next_run_at;
  while v_next<=now() loop
   v_next:=case r.frequency when 'daily' then v_next+interval '1 day'
    when 'weekly' then v_next+interval '7 days'
    else v_next+interval '1 month' end;
  end loop;
  update public.scheduled_reports set last_run_at=now(),next_run_at=v_next,updated_at=now() where id=r.id;
  v_count:=v_count+1;
 end loop;
 return v_count;
end;
$$;
revoke execute on function public.enqueue_due_aquagest_scheduled_reports() from public,anon,authenticated;
grant execute on function public.enqueue_due_aquagest_scheduled_reports() to service_role;

create index if not exists customer_service_cases_first_response_due_idx
 on public.customer_service_cases(org_id,first_response_due_at)
 where first_response_at is null and first_response_due_at is not null;
