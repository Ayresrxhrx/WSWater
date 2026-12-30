-- Cover every foreign-key lookup in the new completion tables.
create index if not exists service_level_policies_created_by_idx on public.service_level_policies(created_by) where created_by is not null;
create index if not exists scheduled_reports_created_by_idx on public.scheduled_reports(created_by) where created_by is not null;
create index if not exists report_runs_scheduled_report_id_idx on public.report_runs(scheduled_report_id) where scheduled_report_id is not null;
create index if not exists automation_rules_created_by_idx on public.automation_rules(created_by) where created_by is not null;
create index if not exists automation_runs_rule_id_idx on public.automation_runs(rule_id) where rule_id is not null;
create index if not exists fleet_maintenance_records_vehicle_id_idx on public.fleet_maintenance_records(vehicle_id);
create index if not exists fleet_maintenance_records_supplier_id_idx on public.fleet_maintenance_records(supplier_id) where supplier_id is not null;
create index if not exists fleet_maintenance_records_created_by_idx on public.fleet_maintenance_records(created_by) where created_by is not null;
create index if not exists asset_inspections_corrective_work_order_idx on public.asset_inspections(corrective_work_order_id) where corrective_work_order_id is not null;
create index if not exists asset_inspections_inspected_by_idx on public.asset_inspections(inspected_by) where inspected_by is not null;
create index if not exists automation_event_dedup_rule_id_idx on public.automation_event_dedup(rule_id,created_at desc);
