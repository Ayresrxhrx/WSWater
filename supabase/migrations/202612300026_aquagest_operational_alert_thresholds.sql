-- Configurable operational thresholds: no legal water-quality defaults are imposed.
create table if not exists public.operational_alert_settings (
 org_id uuid primary key references public.organizations(id) on delete cascade,
 ph_min numeric(8,3),
 ph_max numeric(8,3),
 turbidity_max_ntu numeric(10,3),
 chlorine_min numeric(10,3),
 chlorine_max numeric(10,3),
 reservoir_low_pct numeric(8,3) not null default 20,
 reservoir_high_pct numeric(8,3) not null default 95,
 updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now(),
 check(ph_min is null or ph_max is null or ph_min<ph_max),
 check(chlorine_min is null or chlorine_max is null or chlorine_min<chlorine_max),
 check(reservoir_low_pct>=0 and reservoir_high_pct<=100 and reservoir_low_pct<reservoir_high_pct)
);
alter table public.operational_alert_settings enable row level security;
drop policy if exists operational_alert_settings_select on public.operational_alert_settings;
create policy operational_alert_settings_select on public.operational_alert_settings for select to authenticated
using(private.has_org_role(org_id,null));
drop policy if exists operational_alert_settings_insert on public.operational_alert_settings;
create policy operational_alert_settings_insert on public.operational_alert_settings for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists operational_alert_settings_update on public.operational_alert_settings;
create policy operational_alert_settings_update on public.operational_alert_settings for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));
grant select,insert,update on public.operational_alert_settings to authenticated;
