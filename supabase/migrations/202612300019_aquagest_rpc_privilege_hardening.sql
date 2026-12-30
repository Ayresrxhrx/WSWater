-- Keep privileged implementations outside the exposed API schema.
-- Public RPC functions become SECURITY INVOKER wrappers; the private implementations
-- retain the explicit auth.uid()/organization-role checks.
grant usage on schema private to authenticated;

alter function public.apply_invoice_adjustment(uuid,text,numeric,text) set schema private;
alter function public.close_cash_session(uuid,numeric,text) set schema private;
alter function public.create_billing_cycle(uuid,date,date,date,date) set schema private;
alter function public.create_payment_plan(uuid,integer,text,date) set schema private;
alter function public.link_customer_account(uuid,text) set schema private;
alter function public.open_cash_session(uuid,numeric,text) set schema private;
alter function public.record_maintenance_part(uuid,uuid,numeric,text) set schema private;
alter function public.record_payment_plan_installment(uuid,numeric,text,text) set schema private;
alter function public.review_meter_reading(uuid,text,text) set schema private;

revoke all on function private.apply_invoice_adjustment(uuid,text,numeric,text) from public,anon;
revoke all on function private.close_cash_session(uuid,numeric,text) from public,anon;
revoke all on function private.create_billing_cycle(uuid,date,date,date,date) from public,anon;
revoke all on function private.create_payment_plan(uuid,integer,text,date) from public,anon;
revoke all on function private.link_customer_account(uuid,text) from public,anon;
revoke all on function private.open_cash_session(uuid,numeric,text) from public,anon;
revoke all on function private.record_maintenance_part(uuid,uuid,numeric,text) from public,anon;
revoke all on function private.record_payment_plan_installment(uuid,numeric,text,text) from public,anon;
revoke all on function private.review_meter_reading(uuid,text,text) from public,anon;

grant execute on function private.apply_invoice_adjustment(uuid,text,numeric,text) to authenticated;
grant execute on function private.close_cash_session(uuid,numeric,text) to authenticated;
grant execute on function private.create_billing_cycle(uuid,date,date,date,date) to authenticated;
grant execute on function private.create_payment_plan(uuid,integer,text,date) to authenticated;
grant execute on function private.link_customer_account(uuid,text) to authenticated;
grant execute on function private.open_cash_session(uuid,numeric,text) to authenticated;
grant execute on function private.record_maintenance_part(uuid,uuid,numeric,text) to authenticated;
grant execute on function private.record_payment_plan_installment(uuid,numeric,text,text) to authenticated;
grant execute on function private.review_meter_reading(uuid,text,text) to authenticated;

create or replace function public.apply_invoice_adjustment(p_invoice_id uuid,p_adjustment_type text,p_amount numeric,p_reason text)
returns uuid language sql security invoker set search_path=''
as $$ select private.apply_invoice_adjustment(p_invoice_id,p_adjustment_type,p_amount,p_reason); $$;
create or replace function public.close_cash_session(p_session_id uuid,p_counted_cash numeric,p_closing_notes text default null)
returns jsonb language sql security invoker set search_path=''
as $$ select private.close_cash_session(p_session_id,p_counted_cash,p_closing_notes); $$;
create or replace function public.create_billing_cycle(p_org_id uuid,p_period_start date,p_period_end date,p_issue_date date,p_due_date date)
returns uuid language sql security invoker set search_path=''
as $$ select private.create_billing_cycle(p_org_id,p_period_start,p_period_end,p_issue_date,p_due_date); $$;
create or replace function public.create_payment_plan(p_invoice_id uuid,p_installment_count integer,p_frequency text,p_first_due_date date)
returns uuid language sql security invoker set search_path=''
as $$ select private.create_payment_plan(p_invoice_id,p_installment_count,p_frequency,p_first_due_date); $$;
create or replace function public.link_customer_account(p_customer_id uuid,p_email text)
returns void language sql security invoker set search_path=''
as $$ select private.link_customer_account(p_customer_id,p_email); $$;
create or replace function public.open_cash_session(p_org_id uuid,p_opening_balance numeric default 0,p_notes text default null)
returns uuid language sql security invoker set search_path=''
as $$ select private.open_cash_session(p_org_id,p_opening_balance,p_notes); $$;
create or replace function public.record_maintenance_part(p_work_order_id uuid,p_item_id uuid,p_quantity numeric,p_notes text default null)
returns uuid language sql security invoker set search_path=''
as $$ select private.record_maintenance_part(p_work_order_id,p_item_id,p_quantity,p_notes); $$;
create or replace function public.record_payment_plan_installment(p_installment_id uuid,p_amount numeric,p_payment_method text,p_reference text default null)
returns uuid language sql security invoker set search_path=''
as $$ select private.record_payment_plan_installment(p_installment_id,p_amount,p_payment_method,p_reference); $$;
create or replace function public.review_meter_reading(p_reading_id uuid,p_status text,p_notes text default null)
returns void language sql security invoker set search_path=''
as $$ select private.review_meter_reading(p_reading_id,p_status,p_notes); $$;

revoke all on function public.apply_invoice_adjustment(uuid,text,numeric,text) from public,anon;
revoke all on function public.close_cash_session(uuid,numeric,text) from public,anon;
revoke all on function public.create_billing_cycle(uuid,date,date,date,date) from public,anon;
revoke all on function public.create_payment_plan(uuid,integer,text,date) from public,anon;
revoke all on function public.link_customer_account(uuid,text) from public,anon;
revoke all on function public.open_cash_session(uuid,numeric,text) from public,anon;
revoke all on function public.record_maintenance_part(uuid,uuid,numeric,text) from public,anon;
revoke all on function public.record_payment_plan_installment(uuid,numeric,text,text) from public,anon;
revoke all on function public.review_meter_reading(uuid,text,text) from public,anon;

grant execute on function public.apply_invoice_adjustment(uuid,text,numeric,text) to authenticated;
grant execute on function public.close_cash_session(uuid,numeric,text) to authenticated;
grant execute on function public.create_billing_cycle(uuid,date,date,date,date) to authenticated;
grant execute on function public.create_payment_plan(uuid,integer,text,date) to authenticated;
grant execute on function public.link_customer_account(uuid,text) to authenticated;
grant execute on function public.open_cash_session(uuid,numeric,text) to authenticated;
grant execute on function public.record_maintenance_part(uuid,uuid,numeric,text) to authenticated;
grant execute on function public.record_payment_plan_installment(uuid,numeric,text,text) to authenticated;
grant execute on function public.review_meter_reading(uuid,text,text) to authenticated;
