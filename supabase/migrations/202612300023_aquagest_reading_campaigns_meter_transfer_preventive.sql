-- Reading campaigns, real meter transfers and recurring preventive maintenance.
create table if not exists public.reading_campaigns (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 campaign_code text not null,
 name text not null,
 zone_id uuid references public.supply_zones(id) on delete set null,
 reader_user_id uuid not null references auth.users(id) on delete restrict,
 due_date date not null,
 status text not null default 'active' check(status in ('draft','active','completed','cancelled')),
 total_meters integer not null default 0,
 completed_meters integer not null default 0,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 unique(org_id,campaign_code)
);
create table if not exists public.reading_campaign_meters (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 campaign_id uuid not null references public.reading_campaigns(id) on delete cascade,
 meter_id uuid not null references public.meters(id) on delete restrict,
 reader_user_id uuid not null references auth.users(id) on delete restrict,
 due_date date not null,
 reading_id uuid references public.meter_readings(id) on delete set null,
 status text not null default 'assigned' check(status in ('assigned','completed','skipped','cancelled')),
 created_at timestamptz not null default now(),
 unique(campaign_id,meter_id)
);
create table if not exists public.maintenance_schedules (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 asset_id uuid not null references public.assets(id) on delete cascade,
 title text not null,
 description text,
 recurrence_interval_days integer not null check(recurrence_interval_days between 1 and 3650),
 next_due_at date not null,
 assigned_to uuid references auth.users(id),
 priority text not null default 'normal' check(priority in ('low','normal','high','urgent')),
 estimated_cost numeric(14,2) not null default 0,
 is_active boolean not null default true,
 last_work_order_id uuid references public.work_orders(id) on delete set null,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
alter table public.reading_campaigns enable row level security;
alter table public.reading_campaign_meters enable row level security;
alter table public.maintenance_schedules enable row level security;

drop policy if exists reading_campaigns_org_select on public.reading_campaigns;
create policy reading_campaigns_org_select on public.reading_campaigns for select to authenticated
using(private.has_org_role(org_id,null));
drop policy if exists reading_campaigns_org_insert on public.reading_campaigns;
create policy reading_campaigns_org_insert on public.reading_campaigns for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists reading_campaigns_org_update on public.reading_campaigns;
create policy reading_campaigns_org_update on public.reading_campaigns for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager'])) with check(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists reading_campaign_meters_org_select on public.reading_campaign_meters;
create policy reading_campaign_meters_org_select on public.reading_campaign_meters for select to authenticated
using(private.has_org_role(org_id,null));
drop policy if exists reading_campaign_meters_org_insert on public.reading_campaign_meters;
create policy reading_campaign_meters_org_insert on public.reading_campaign_meters for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists reading_campaign_meters_org_update on public.reading_campaign_meters;
create policy reading_campaign_meters_org_update on public.reading_campaign_meters for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager'])) with check(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists maintenance_schedules_org_select on public.maintenance_schedules;
create policy maintenance_schedules_org_select on public.maintenance_schedules for select to authenticated
using(private.has_org_role(org_id,null));
drop policy if exists maintenance_schedules_org_insert on public.maintenance_schedules;
create policy maintenance_schedules_org_insert on public.maintenance_schedules for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists maintenance_schedules_org_update on public.maintenance_schedules;
create policy maintenance_schedules_org_update on public.maintenance_schedules for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager'])) with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists maintenance_schedules_org_delete on public.maintenance_schedules;
create policy maintenance_schedules_org_delete on public.maintenance_schedules for delete to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));
grant select,insert,update on public.reading_campaigns,public.reading_campaign_meters to authenticated;
grant select,insert,update,delete on public.maintenance_schedules to authenticated;

create index if not exists idx_reading_campaigns_org_status_due on public.reading_campaigns(org_id,status,due_date);
create index if not exists idx_reading_campaigns_zone_id on public.reading_campaigns(zone_id);
create index if not exists idx_reading_campaigns_reader_user on public.reading_campaigns(reader_user_id);
create index if not exists idx_reading_campaigns_created_by on public.reading_campaigns(created_by);
create index if not exists idx_campaign_meters_org_status on public.reading_campaign_meters(org_id,status);
create index if not exists idx_campaign_meters_campaign_id on public.reading_campaign_meters(campaign_id);
create index if not exists idx_campaign_meters_meter_id on public.reading_campaign_meters(meter_id);
create index if not exists idx_campaign_meters_reader_id on public.reading_campaign_meters(reader_user_id);
create index if not exists idx_campaign_meters_reading_id on public.reading_campaign_meters(reading_id);
create index if not exists idx_maintenance_schedules_org_due on public.maintenance_schedules(org_id,is_active,next_due_at);
create index if not exists idx_maintenance_schedules_asset_id on public.maintenance_schedules(asset_id);
create index if not exists idx_maintenance_schedules_assigned_to on public.maintenance_schedules(assigned_to);
create index if not exists idx_maintenance_schedules_last_work_order on public.maintenance_schedules(last_work_order_id);
create index if not exists idx_maintenance_schedules_created_by on public.maintenance_schedules(created_by);

create or replace function private.create_reading_campaign(
 p_org_id uuid,p_name text,p_zone_id uuid,p_reader_user_id uuid,p_due_date date
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid; v_code text; v_count integer;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para criar campanhas.'; end if;
 if length(trim(coalesce(p_name,'')))<3 then raise exception 'O nome da campanha é obrigatório.'; end if;
 if p_due_date<current_date then raise exception 'O prazo não pode estar no passado.'; end if;
 if not exists(select 1 from public.organization_members where org_id=p_org_id and user_id=p_reader_user_id) then raise exception 'O leitor não pertence à organização.'; end if;
 if p_zone_id is not null and not exists(select 1 from public.supply_zones where id=p_zone_id and org_id=p_org_id) then raise exception 'Zona inválida.'; end if;
 v_code:='LEI-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
 insert into public.reading_campaigns(org_id,campaign_code,name,zone_id,reader_user_id,due_date,created_by)
 values(p_org_id,v_code,trim(p_name),p_zone_id,p_reader_user_id,p_due_date,auth.uid()) returning id into v_id;
 insert into public.reading_campaign_meters(org_id,campaign_id,meter_id,reader_user_id,due_date)
 select p_org_id,v_id,m.id,p_reader_user_id,p_due_date
 from public.meters m
 where m.org_id=p_org_id and m.status='active'
 and (p_zone_id is null or exists(select 1 from public.service_connections c where c.id=m.connection_id and c.zone_id=p_zone_id))
 on conflict(campaign_id,meter_id) do nothing;
 get diagnostics v_count=row_count;
 update public.reading_campaigns set total_meters=v_count,status=case when v_count=0 then 'completed' else 'active' end,completed_meters=case when v_count=0 then 0 else 0 end where id=v_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(p_org_id,auth.uid(),'reading_campaign.created','reading_campaigns',v_id,jsonb_build_object('reader_user_id',p_reader_user_id,'zone_id',p_zone_id,'meters',v_count,'due_date',p_due_date));
 return v_id;
end;
$$;
revoke all on function private.create_reading_campaign(uuid,text,uuid,uuid,date) from public,anon;
grant execute on function private.create_reading_campaign(uuid,text,uuid,uuid,date) to authenticated;
create or replace function public.create_reading_campaign(p_org_id uuid,p_name text,p_zone_id uuid,p_reader_user_id uuid,p_due_date date)
returns uuid language sql security invoker set search_path=''
as $$ select private.create_reading_campaign(p_org_id,p_name,p_zone_id,p_reader_user_id,p_due_date); $$;
revoke all on function public.create_reading_campaign(uuid,text,uuid,uuid,date) from public,anon;
grant execute on function public.create_reading_campaign(uuid,text,uuid,uuid,date) to authenticated;

create or replace function private.transfer_meter(
 p_meter_id uuid,p_new_customer_id uuid,p_new_connection_id uuid,p_notes text default null
) returns void language plpgsql security definer set search_path=''
as $$
declare v_meter public.meters%rowtype; v_new_customer public.customers%rowtype;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_meter from public.meters where id=p_meter_id for update;
 if not found then raise exception 'Contador não encontrado.'; end if;
 if not private.has_org_role(v_meter.org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para transferir contadores.'; end if;
 select * into v_new_customer from public.customers where id=p_new_customer_id and org_id=v_meter.org_id;
 if not found then raise exception 'O novo consumidor não pertence à organização.'; end if;
 if p_new_connection_id is not null and not exists(select 1 from public.service_connections where id=p_new_connection_id and org_id=v_meter.org_id and customer_id=p_new_customer_id and status='active') then
  raise exception 'A ligação seleccionada não está activa ou não pertence ao novo consumidor.';
 end if;
 update public.meters set customer_id=p_new_customer_id,connection_id=p_new_connection_id,status='active' where id=p_meter_id;
 insert into public.meter_service_events(org_id,meter_id,customer_id,event_type,event_date,notes,performed_by)
 values(v_meter.org_id,p_meter_id,v_meter.customer_id,'transferred',now(),coalesce(p_notes,'Transferido para consumidor '||v_new_customer.customer_code),auth.uid());
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_meter.org_id,auth.uid(),'meter.transferred','meters',p_meter_id,jsonb_build_object('old_customer_id',v_meter.customer_id,'new_customer_id',p_new_customer_id,'old_connection_id',v_meter.connection_id,'new_connection_id',p_new_connection_id));
end;
$$;
revoke all on function private.transfer_meter(uuid,uuid,uuid,text) from public,anon;
grant execute on function private.transfer_meter(uuid,uuid,uuid,text) to authenticated;
create or replace function public.transfer_meter(p_meter_id uuid,p_new_customer_id uuid,p_new_connection_id uuid,p_notes text default null)
returns void language sql security invoker set search_path=''
as $$ select private.transfer_meter(p_meter_id,p_new_customer_id,p_new_connection_id,p_notes); $$;
revoke all on function public.transfer_meter(uuid,uuid,uuid,text) from public,anon;
grant execute on function public.transfer_meter(uuid,uuid,uuid,text) to authenticated;

create or replace function private.generate_preventive_work_orders(p_org_id uuid)
returns integer language plpgsql security definer set search_path=''
as $$
declare v_schedule public.maintenance_schedules%rowtype; v_count integer:=0; v_due date; v_order uuid;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para gerar ordens preventivas.'; end if;
 for v_schedule in select * from public.maintenance_schedules where org_id=p_org_id and is_active and next_due_at<=current_date for update loop
  insert into public.work_orders(org_id,code,title,description,priority,status,asset_id,assigned_to,due_at,maintenance_type,estimated_cost)
  values(p_org_id,'PREV-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,5)),
    v_schedule.title,v_schedule.description,v_schedule.priority,'open',v_schedule.asset_id,v_schedule.assigned_to,v_schedule.next_due_at::timestamptz,'preventive',v_schedule.estimated_cost)
  returning id into v_order;
  update public.maintenance_schedules set last_work_order_id=v_order,next_due_at=next_due_at+recurrence_interval_days,updated_at=now() where id=v_schedule.id;
  v_count:=v_count+1;
 end loop;
 insert into public.audit_log(org_id,actor_id,action,entity_table,details)
 values(p_org_id,auth.uid(),'maintenance.preventive_generated','maintenance_schedules',jsonb_build_object('work_orders_created',v_count));
 return v_count;
end;
$$;
revoke all on function private.generate_preventive_work_orders(uuid) from public,anon;
grant execute on function private.generate_preventive_work_orders(uuid) to authenticated;
create or replace function public.generate_preventive_work_orders(p_org_id uuid)
returns integer language sql security invoker set search_path=''
as $$ select private.generate_preventive_work_orders(p_org_id); $$;
revoke all on function public.generate_preventive_work_orders(uuid) from public,anon;
grant execute on function public.generate_preventive_work_orders(uuid) to authenticated;

create or replace function private.attach_reading_to_campaign()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_item uuid;
begin
 select id into v_item from public.reading_campaign_meters
 where meter_id=new.meter_id and reader_user_id=new.created_by and status='assigned'
 order by due_date asc,created_at asc limit 1 for update;
 if v_item is not null then
  update public.reading_campaign_meters set status='completed',reading_id=new.id where id=v_item;
  update public.reading_campaigns c set completed_meters=(select count(*) from public.reading_campaign_meters x where x.campaign_id=c.id and x.status='completed'),
   status=case when not exists(select 1 from public.reading_campaign_meters x where x.campaign_id=c.id and x.status='assigned') then 'completed' else c.status end
  where c.id=(select campaign_id from public.reading_campaign_meters where id=v_item);
 end if;
 return new;
end;
$$;
revoke all on function private.attach_reading_to_campaign() from public,anon;
drop trigger if exists trg_attach_reading_to_campaign on public.meter_readings;
create trigger trg_attach_reading_to_campaign after insert on public.meter_readings
for each row execute function private.attach_reading_to_campaign();
