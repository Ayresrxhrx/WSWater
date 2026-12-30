-- AquaGest completion layer: quality assurance, SLAs, scheduled reports,
-- automation rule queue, fleet maintenance and real water-balance KPIs.

alter table public.operational_alert_settings
  add column if not exists temperature_min_c numeric(8,3),
  add column if not exists temperature_max_c numeric(8,3);

alter table public.water_quality_samples
  add column if not exists lab_name text,
  add column if not exists location_description text,
  add column if not exists recorded_by uuid references auth.users(id),
  add column if not exists assessed_at timestamptz,
  add column if not exists assessment_details jsonb not null default '{}'::jsonb;

create table if not exists public.service_level_policies (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  category text not null,
  priority text not null default 'normal' check(priority in ('low','normal','high','urgent')),
  first_response_minutes integer not null default 240 check(first_response_minutes between 1 and 525600),
  resolution_minutes integer not null default 1440 check(resolution_minutes between 1 and 525600),
  is_active boolean not null default true,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(org_id,category,priority)
);

create table if not exists public.scheduled_reports (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  name text not null check(length(trim(name)) between 2 and 120),
  report_key text not null check(report_key in ('billing','payments','customers','readings','water_balance','maintenance','quality','inventory','service_desk','fleet')),
  frequency text not null check(frequency in ('daily','weekly','monthly')),
  recipient_email text,
  filters jsonb not null default '{}'::jsonb check(jsonb_typeof(filters)='object'),
  next_run_at timestamptz not null,
  last_run_at timestamptz,
  is_active boolean not null default true,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.report_runs (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  scheduled_report_id uuid references public.scheduled_reports(id) on delete set null,
  report_key text not null,
  status text not null default 'queued' check(status in ('queued','running','completed','failed')),
  file_path text,
  row_count integer not null default 0 check(row_count>=0),
  error_message text,
  started_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.automation_rules (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  name text not null check(length(trim(name)) between 2 and 120),
  trigger_key text not null check(trigger_key in ('quality_non_compliant','case_overdue','work_order_overdue','invoice_overdue','reservoir_low','stock_below_minimum','vehicle_service_due')),
  action_key text not null check(action_key in ('create_in_app_alert','queue_email','queue_sms','create_work_order')),
  config jsonb not null default '{}'::jsonb check(jsonb_typeof(config)='object'),
  is_active boolean not null default false,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.automation_runs (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  rule_id uuid references public.automation_rules(id) on delete set null,
  trigger_key text not null,
  action_key text not null,
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'queued' check(status in ('queued','running','completed','failed','skipped')),
  result jsonb not null default '{}'::jsonb,
  error_message text,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create table if not exists public.fleet_maintenance_records (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  vehicle_id uuid not null references public.fleet_vehicles(id) on delete restrict,
  service_type text not null check(service_type in ('preventive','repair','inspection','tyres','oil','other')),
  description text not null,
  service_date date not null default current_date,
  odometer_km numeric(14,2) check(odometer_km is null or odometer_km>=0),
  next_service_date date,
  cost numeric(14,2) not null default 0 check(cost>=0),
  supplier_id uuid references public.suppliers(id) on delete set null,
  notes text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  check(next_service_date is null or next_service_date>=service_date)
);

create table if not exists public.asset_inspections (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  asset_id uuid not null references public.assets(id) on delete restrict,
  inspection_type text not null,
  inspected_at timestamptz not null default now(),
  condition text not null check(condition in ('good','watch','poor','critical')),
  findings text,
  corrective_work_order_id uuid references public.work_orders(id) on delete set null,
  inspected_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists service_level_policies_org_idx on public.service_level_policies(org_id,category,priority) where is_active;
create index if not exists scheduled_reports_due_idx on public.scheduled_reports(next_run_at) where is_active;
create index if not exists report_runs_org_created_idx on public.report_runs(org_id,created_at desc);
create index if not exists automation_runs_org_created_idx on public.automation_runs(org_id,created_at desc);
create index if not exists fleet_maintenance_due_idx on public.fleet_maintenance_records(org_id,next_service_date);
create index if not exists asset_inspections_asset_idx on public.asset_inspections(org_id,asset_id,inspected_at desc);
create index if not exists water_quality_assessed_idx on public.water_quality_samples(org_id,sampled_at desc,status);

alter table public.service_level_policies enable row level security;
alter table public.scheduled_reports enable row level security;
alter table public.report_runs enable row level security;
alter table public.automation_rules enable row level security;
alter table public.automation_runs enable row level security;
alter table public.fleet_maintenance_records enable row level security;
alter table public.asset_inspections enable row level security;

do $$
declare t text;
begin
  foreach t in array array[
    'service_level_policies','scheduled_reports','report_runs',
    'automation_rules','automation_runs','fleet_maintenance_records','asset_inspections'
  ] loop
    execute format('drop policy if exists %I on public.%I',t||'_read',t);
    execute format('create policy %I on public.%I for select to authenticated using (private.has_org_role(org_id,null))',t||'_read',t);
  end loop;
end $$;

drop policy if exists service_level_policies_write on public.service_level_policies;
create policy service_level_policies_write on public.service_level_policies for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists scheduled_reports_write on public.scheduled_reports;
create policy scheduled_reports_write on public.scheduled_reports for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists report_runs_write on public.report_runs;
create policy report_runs_write on public.report_runs for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager','finance']))
with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));

drop policy if exists automation_rules_write on public.automation_rules;
create policy automation_rules_write on public.automation_rules for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists automation_runs_write on public.automation_runs;
create policy automation_runs_write on public.automation_runs for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
create policy automation_runs_update on public.automation_runs for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists fleet_maintenance_records_write on public.fleet_maintenance_records;
create policy fleet_maintenance_records_write on public.fleet_maintenance_records for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager','technician']))
with check(private.has_org_role(org_id,array['owner','admin','manager','technician']));

drop policy if exists asset_inspections_write on public.asset_inspections;
create policy asset_inspections_write on public.asset_inspections for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager','technician']))
with check(private.has_org_role(org_id,array['owner','admin','manager','technician']));

grant select,insert,update,delete on public.service_level_policies to authenticated;
grant select,insert,update,delete on public.scheduled_reports to authenticated;
grant select,insert,update,delete on public.report_runs to authenticated;
grant select,insert,update,delete on public.automation_rules to authenticated;
grant select,insert,update on public.automation_runs to authenticated;
grant select,insert,update,delete on public.fleet_maintenance_records to authenticated;
grant select,insert,update,delete on public.asset_inspections to authenticated;

create or replace function private.apply_customer_case_sla()
returns trigger
language plpgsql
set search_path = ''
as $$
declare v_minutes integer;
begin
  if new.due_at is not null then return new; end if;
  select p.resolution_minutes into v_minutes
  from public.service_level_policies p
  where p.org_id=new.org_id and p.category=new.category
    and p.priority=new.priority and p.is_active=true
  limit 1;
  if v_minutes is not null then
    new.due_at := coalesce(new.created_at,now()) + make_interval(mins=>v_minutes);
  end if;
  return new;
end;
$$;

drop trigger if exists customer_service_case_apply_sla on public.customer_service_cases;
create trigger customer_service_case_apply_sla
before insert or update of category,priority,due_at on public.customer_service_cases
for each row execute function private.apply_customer_case_sla();

create or replace function public.assess_water_quality_sample(p_sample_id uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  s public.water_quality_samples%rowtype;
  lim public.operational_alert_settings%rowtype;
  v_checks integer := 0;
  v_violations jsonb := '[]'::jsonb;
  v_details jsonb;
  v_status text;
begin
  if auth.uid() is null then raise exception 'Autenticação necessária'; end if;
  select * into s from public.water_quality_samples where id=p_sample_id;
  if not found or not private.has_org_role(s.org_id,array['owner','admin','manager','technician']) then
    raise exception 'Amostra não encontrada ou sem permissão';
  end if;
  select * into lim from public.operational_alert_settings where org_id=s.org_id;

  if s.ph is not null and lim.ph_min is not null then
    v_checks:=v_checks+1;
    if s.ph<lim.ph_min then v_violations:=v_violations||jsonb_build_array(jsonb_build_object('parameter','pH','value',s.ph,'limit','minimum','expected',lim.ph_min)); end if;
  end if;
  if s.ph is not null and lim.ph_max is not null then
    v_checks:=v_checks+1;
    if s.ph>lim.ph_max then v_violations:=v_violations||jsonb_build_array(jsonb_build_object('parameter','pH','value',s.ph,'limit','maximum','expected',lim.ph_max)); end if;
  end if;
  if s.turbidity_ntu is not null and lim.turbidity_max_ntu is not null then
    v_checks:=v_checks+1;
    if s.turbidity_ntu>lim.turbidity_max_ntu then v_violations:=v_violations||jsonb_build_array(jsonb_build_object('parameter','turbidity_ntu','value',s.turbidity_ntu,'limit','maximum','expected',lim.turbidity_max_ntu)); end if;
  end if;
  if s.residual_chlorine is not null and lim.chlorine_min is not null then
    v_checks:=v_checks+1;
    if s.residual_chlorine<lim.chlorine_min then v_violations:=v_violations||jsonb_build_array(jsonb_build_object('parameter','residual_chlorine','value',s.residual_chlorine,'limit','minimum','expected',lim.chlorine_min)); end if;
  end if;
  if s.residual_chlorine is not null and lim.chlorine_max is not null then
    v_checks:=v_checks+1;
    if s.residual_chlorine>lim.chlorine_max then v_violations:=v_violations||jsonb_build_array(jsonb_build_object('parameter','residual_chlorine','value',s.residual_chlorine,'limit','maximum','expected',lim.chlorine_max)); end if;
  end if;
  if s.temperature_c is not null and lim.temperature_min_c is not null then
    v_checks:=v_checks+1;
    if s.temperature_c<lim.temperature_min_c then v_violations:=v_violations||jsonb_build_array(jsonb_build_object('parameter','temperature_c','value',s.temperature_c,'limit','minimum','expected',lim.temperature_min_c)); end if;
  end if;
  if s.temperature_c is not null and lim.temperature_max_c is not null then
    v_checks:=v_checks+1;
    if s.temperature_c>lim.temperature_max_c then v_violations:=v_violations||jsonb_build_array(jsonb_build_object('parameter','temperature_c','value',s.temperature_c,'limit','maximum','expected',lim.temperature_max_c)); end if;
  end if;

  v_status:=case when v_checks=0 then 'awaiting_limits' when jsonb_array_length(v_violations)>0 then 'non_compliant' else 'compliant' end;
  v_details:=jsonb_build_object(
    'evaluated_at',now(),
    'checks_count',v_checks,
    'violations',v_violations,
    'threshold_source','operational_alert_settings'
  );
  update public.water_quality_samples
  set status=v_status,assessment_details=v_details,assessed_at=now()
  where id=p_sample_id and org_id=s.org_id;
  return jsonb_build_object('sample_id',p_sample_id,'status',v_status,'details',v_details);
end;
$$;

revoke execute on function public.assess_water_quality_sample(uuid) from public,anon;
grant execute on function public.assess_water_quality_sample(uuid) to authenticated;

create or replace function public.enqueue_aquagest_automation_event(
  p_org_id uuid,p_trigger_key text,p_payload jsonb default '{}'::jsonb
)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare v_count integer;
begin
  if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then
    raise exception 'Sem permissão para enfileirar automações';
  end if;
  insert into public.automation_runs(org_id,rule_id,trigger_key,action_key,payload)
  select r.org_id,r.id,r.trigger_key,r.action_key,coalesce(p_payload,'{}'::jsonb)
  from public.automation_rules r
  where r.org_id=p_org_id and r.trigger_key=p_trigger_key and r.is_active=true;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke execute on function public.enqueue_aquagest_automation_event(uuid,text,jsonb) from public,anon;
grant execute on function public.enqueue_aquagest_automation_event(uuid,text,jsonb) to authenticated;

create or replace function public.enqueue_due_aquagest_reports(p_org_id uuid)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare r record; v_count integer := 0;
begin
  if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then
    raise exception 'Sem permissão para agendar relatórios';
  end if;
  for r in
    select id,report_key,frequency,next_run_at
    from public.scheduled_reports
    where org_id=p_org_id and is_active=true and next_run_at<=now()
    for update
  loop
    insert into public.report_runs(org_id,scheduled_report_id,report_key,status)
    values(p_org_id,r.id,r.report_key,'queued');
    update public.scheduled_reports
    set last_run_at=now(),
        next_run_at=case r.frequency
          when 'daily' then r.next_run_at+interval '1 day'
          when 'weekly' then r.next_run_at+interval '7 days'
          else (r.next_run_at+interval '1 month')
        end,
        updated_at=now()
    where id=r.id;
    v_count:=v_count+1;
  end loop;
  return v_count;
end;
$$;
revoke execute on function public.enqueue_due_aquagest_reports(uuid) from public,anon;
grant execute on function public.enqueue_due_aquagest_reports(uuid) to authenticated;

create or replace view public.v_water_balance_daily
with (security_invoker=true)
as
with production as (
  select org_id,(measured_at at time zone 'Africa/Maputo')::date as day,sum(produced_m3)::numeric(16,3) as produced_m3
  from public.water_production_records group by org_id,(measured_at at time zone 'Africa/Maputo')::date
), consumption as (
  select org_id,(read_at at time zone 'Africa/Maputo')::date as day,sum(consumption_m3)::numeric(16,3) as consumption_m3
  from public.meter_readings where status='approved'
  group by org_id,(read_at at time zone 'Africa/Maputo')::date
)
select coalesce(p.org_id,c.org_id) as org_id,
       coalesce(p.day,c.day) as day,
       coalesce(p.produced_m3,0)::numeric(16,3) as produced_m3,
       coalesce(c.consumption_m3,0)::numeric(16,3) as consumption_m3,
       greatest(coalesce(p.produced_m3,0)-coalesce(c.consumption_m3,0),0)::numeric(16,3) as estimated_unbilled_m3,
       case when coalesce(p.produced_m3,0)>0
         then greatest((p.produced_m3-coalesce(c.consumption_m3,0))/p.produced_m3*100,0)
         else null end::numeric(8,3) as estimated_loss_pct
from production p full outer join consumption c on c.org_id=p.org_id and c.day=p.day;

grant select on public.v_water_balance_daily to authenticated;
