-- Remove overlapping SELECT policies while preserving read access for all
-- members and role-restricted write access.

drop policy if exists service_level_policies_write on public.service_level_policies;
create policy service_level_policies_insert on public.service_level_policies for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
create policy service_level_policies_update on public.service_level_policies for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));
create policy service_level_policies_delete on public.service_level_policies for delete to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists scheduled_reports_write on public.scheduled_reports;
create policy scheduled_reports_insert on public.scheduled_reports for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
create policy scheduled_reports_update on public.scheduled_reports for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));
create policy scheduled_reports_delete on public.scheduled_reports for delete to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists report_runs_write on public.report_runs;
create policy report_runs_insert on public.report_runs for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
create policy report_runs_update on public.report_runs for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager','finance']))
with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
create policy report_runs_delete on public.report_runs for delete to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists automation_rules_write on public.automation_rules;
create policy automation_rules_insert on public.automation_rules for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager']));
create policy automation_rules_update on public.automation_rules for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));
create policy automation_rules_delete on public.automation_rules for delete to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists fleet_maintenance_records_write on public.fleet_maintenance_records;
create policy fleet_maintenance_records_insert on public.fleet_maintenance_records for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager','technician']));
create policy fleet_maintenance_records_update on public.fleet_maintenance_records for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager','technician']))
with check(private.has_org_role(org_id,array['owner','admin','manager','technician']));
create policy fleet_maintenance_records_delete on public.fleet_maintenance_records for delete to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists asset_inspections_write on public.asset_inspections;
create policy asset_inspections_insert on public.asset_inspections for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager','technician']));
create policy asset_inspections_update on public.asset_inspections for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager','technician']))
with check(private.has_org_role(org_id,array['owner','admin','manager','technician']));
create policy asset_inspections_delete on public.asset_inspections for delete to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));
