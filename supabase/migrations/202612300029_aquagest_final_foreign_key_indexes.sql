-- Cover the final two foreign keys added for approvals and operational thresholds.
create index if not exists idx_financial_approval_adjustment_id on public.financial_approval_requests(adjustment_id);
create index if not exists idx_operational_alert_settings_updated_by on public.operational_alert_settings(updated_by);
