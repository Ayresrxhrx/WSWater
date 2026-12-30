-- AquaGest enterprise operations expansion.
-- Additive migration: procurement, warehouses, water operations, field service,
-- finance, customer care, communications, integrations, SaaS administration.

create table if not exists public.suppliers (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 supplier_code text not null default ('FOR-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8))),
 name text not null check(length(trim(name))>=2),
 nuit text, contact_name text, phone text, email text, address text,
 payment_terms_days integer not null default 0 check(payment_terms_days between 0 and 365),
 is_active boolean not null default true,
 created_at timestamptz not null default now(),
 unique(org_id,supplier_code)
);

create table if not exists public.purchase_orders (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 supplier_id uuid not null references public.suppliers(id) on delete restrict,
 order_number text not null default ('OC-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6))),
 status text not null default 'draft' check(status in ('draft','submitted','approved','partially_received','received','cancelled')),
 order_date date not null default current_date,
 expected_delivery date,
 currency_code text not null default 'MZN',
 subtotal numeric(14,2) not null default 0 check(subtotal>=0),
 tax_amount numeric(14,2) not null default 0 check(tax_amount>=0),
 total_amount numeric(14,2) not null default 0 check(total_amount>=0),
 notes text,
 created_by uuid references auth.users(id),
 approved_by uuid references auth.users(id),
 approved_at timestamptz,
 created_at timestamptz not null default now(),
 unique(org_id,order_number),
 check(expected_delivery is null or expected_delivery>=order_date)
);

create table if not exists public.purchase_order_lines (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 purchase_order_id uuid not null references public.purchase_orders(id) on delete cascade,
 item_id uuid not null references public.inventory_items(id) on delete restrict,
 description text,
 ordered_quantity numeric(14,3) not null check(ordered_quantity>0),
 received_quantity numeric(14,3) not null default 0 check(received_quantity>=0 and received_quantity<=ordered_quantity),
 unit_cost numeric(14,2) not null check(unit_cost>=0),
 line_total numeric(14,2) generated always as (round(ordered_quantity*unit_cost,2)) stored,
 created_at timestamptz not null default now()
);

create table if not exists public.goods_receipts (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 purchase_order_id uuid not null references public.purchase_orders(id) on delete restrict,
 receipt_number text not null default ('GR-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6))),
 received_by uuid references auth.users(id),
 received_at timestamptz not null default now(),
 notes text,
 unique(org_id,receipt_number)
);

create table if not exists public.goods_receipt_lines (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 receipt_id uuid not null references public.goods_receipts(id) on delete cascade,
 purchase_order_line_id uuid not null references public.purchase_order_lines(id) on delete restrict,
 item_id uuid not null references public.inventory_items(id) on delete restrict,
 quantity numeric(14,3) not null check(quantity>0),
 unit_cost numeric(14,2) not null check(unit_cost>=0)
);

create table if not exists public.stock_locations (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 location_code text not null,
 name text not null,
 location_type text not null default 'warehouse' check(location_type in ('warehouse','store','vehicle','site','other')),
 address text,
 is_default boolean not null default false,
 is_active boolean not null default true,
 created_at timestamptz not null default now(),
 unique(org_id,location_code)
);

create unique index if not exists ux_stock_locations_default on public.stock_locations(org_id) where is_default;

create table if not exists public.stock_balances (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 location_id uuid not null references public.stock_locations(id) on delete cascade,
 item_id uuid not null references public.inventory_items(id) on delete cascade,
 quantity numeric(14,3) not null default 0 check(quantity>=0),
 updated_at timestamptz not null default now(),
 unique(org_id,location_id,item_id)
);

create table if not exists public.stock_transfers (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 transfer_number text not null default ('TR-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6))),
 from_location_id uuid not null references public.stock_locations(id) on delete restrict,
 to_location_id uuid not null references public.stock_locations(id) on delete restrict,
 item_id uuid not null references public.inventory_items(id) on delete restrict,
 quantity numeric(14,3) not null check(quantity>0),
 status text not null default 'completed' check(status in ('draft','completed','cancelled')),
 notes text,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 unique(org_id,transfer_number),
 check(from_location_id<>to_location_id)
);

create table if not exists public.stock_counts (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 count_number text not null default ('INV-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6))),
 location_id uuid not null references public.stock_locations(id) on delete restrict,
 status text not null default 'draft' check(status in ('draft','counting','closed','cancelled')),
 notes text, created_by uuid references auth.users(id), closed_by uuid references auth.users(id),
 created_at timestamptz not null default now(), closed_at timestamptz,
 unique(org_id,count_number)
);

create table if not exists public.stock_count_lines (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 count_id uuid not null references public.stock_counts(id) on delete cascade,
 item_id uuid not null references public.inventory_items(id) on delete restrict,
 expected_quantity numeric(14,3) not null default 0,
 counted_quantity numeric(14,3) not null check(counted_quantity>=0),
 variance numeric(14,3) generated always as (counted_quantity-expected_quantity) stored,
 unique(count_id,item_id)
);

create table if not exists public.fleet_vehicles (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 vehicle_code text not null,
 registration_number text not null,
 make text, model text, vehicle_type text not null default 'utility',
 assigned_to uuid references auth.users(id),
 fuel_type text, odometer_km numeric(14,1) not null default 0 check(odometer_km>=0),
 next_service_km numeric(14,1), next_service_date date,
 status text not null default 'available' check(status in ('available','assigned','maintenance','inactive')),
 notes text, created_at timestamptz not null default now(),
 unique(org_id,vehicle_code), unique(org_id,registration_number)
);

create table if not exists public.fleet_logs (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 vehicle_id uuid not null references public.fleet_vehicles(id) on delete restrict,
 driver_id uuid references auth.users(id),
 log_type text not null check(log_type in ('trip','fuel','service','repair','inspection','incident')),
 logged_at timestamptz not null default now(),
 odometer_km numeric(14,1) check(odometer_km is null or odometer_km>=0),
 distance_km numeric(14,1) check(distance_km is null or distance_km>=0),
 litres numeric(14,3) check(litres is null or litres>=0),
 amount numeric(14,2) check(amount is null or amount>=0),
 destination text, notes text, created_by uuid references auth.users(id)
);

create table if not exists public.work_order_visits (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 work_order_id uuid not null references public.work_orders(id) on delete cascade,
 technician_id uuid not null references auth.users(id),
 check_in_at timestamptz not null default now(),
 check_out_at timestamptz,
 check_in_latitude double precision, check_in_longitude double precision,
 check_out_latitude double precision, check_out_longitude double precision,
 result text, notes text,
 status text not null default 'in_progress' check(status in ('in_progress','completed','cancelled')),
 created_at timestamptz not null default now(),
 check(check_out_at is null or check_out_at>=check_in_at)
);

create table if not exists public.work_order_attachments (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 work_order_id uuid not null references public.work_orders(id) on delete cascade,
 visit_id uuid references public.work_order_visits(id) on delete set null,
 file_kind text not null default 'photo' check(file_kind in ('photo','document','video','other')),
 stage text not null default 'during' check(stage in ('before','during','after')),
 storage_path text not null,
 original_name text not null,
 mime_type text, file_size bigint not null default 0 check(file_size>=0),
 uploaded_by uuid references auth.users(id), created_at timestamptz not null default now()
);

create table if not exists public.work_order_signatures (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 work_order_id uuid not null references public.work_orders(id) on delete cascade,
 visit_id uuid references public.work_order_visits(id) on delete set null,
 signer_name text not null,
 signer_role text,
 signature_path text not null,
 signed_at timestamptz not null default now(),
 signed_by uuid references auth.users(id)
);

create table if not exists public.water_production_records (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 asset_id uuid references public.assets(id) on delete set null,
 source_name text,
 produced_m3 numeric(16,3) not null check(produced_m3>=0),
 energy_kwh numeric(16,3) check(energy_kwh is null or energy_kwh>=0),
 measured_at timestamptz not null default now(),
 recorded_by uuid references auth.users(id),
 notes text
);

create table if not exists public.water_flow_readings (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 asset_id uuid not null references public.assets(id) on delete cascade,
 flow_direction text not null default 'distribution' check(flow_direction in ('source','treatment','distribution','customer')),
 flow_rate_m3h numeric(14,3) check(flow_rate_m3h is null or flow_rate_m3h>=0),
 cumulative_m3 numeric(16,3) check(cumulative_m3 is null or cumulative_m3>=0),
 measured_at timestamptz not null default now(),
 source text not null default 'manual' check(source in ('manual','iot','import')),
 notes text
);

create table if not exists public.pressure_readings (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 asset_id uuid references public.assets(id) on delete set null,
 zone_id uuid references public.supply_zones(id) on delete set null,
 pressure_bar numeric(10,3) not null check(pressure_bar>=0),
 measured_at timestamptz not null default now(),
 source text not null default 'manual' check(source in ('manual','iot','import')),
 recorded_by uuid references auth.users(id),
 notes text
);

create table if not exists public.iot_devices (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 asset_id uuid references public.assets(id) on delete set null,
 device_code text not null,
 device_type text not null check(device_type in ('flow_meter','pressure_sensor','level_sensor','quality_sensor','smart_meter','gateway','other')),
 protocol text not null default 'mqtt' check(protocol in ('mqtt','modbus_tcp','modbus_rtu','opcua','http','other')),
 external_id text,
 secret_hash text,
 status text not null default 'registered' check(status in ('registered','active','inactive','faulty')),
 last_seen_at timestamptz, metadata jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now(),
 unique(org_id,device_code)
);

create table if not exists public.iot_telemetry (
 id bigint generated always as identity primary key,
 org_id uuid not null references public.organizations(id) on delete cascade,
 device_id uuid not null references public.iot_devices(id) on delete cascade,
 metric_key text not null,
 numeric_value numeric(18,6),
 unit text,
 recorded_at timestamptz not null default now(),
 payload jsonb not null default '{}'::jsonb
);

create table if not exists public.bank_accounts (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 account_name text not null,
 bank_name text not null,
 account_number_masked text,
 iban text,
 currency_code text not null default 'MZN',
 opening_balance numeric(14,2) not null default 0,
 is_active boolean not null default true,
 created_at timestamptz not null default now()
);

create table if not exists public.bank_transactions (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 bank_account_id uuid not null references public.bank_accounts(id) on delete cascade,
 transaction_date date not null,
 external_reference text,
 description text not null,
 amount numeric(14,2) not null,
 status text not null default 'unmatched' check(status in ('unmatched','matched','ignored')),
 matched_payment_id uuid references public.payments(id) on delete set null,
 imported_at timestamptz not null default now(),
 matched_by uuid references auth.users(id),
 unique(bank_account_id,external_reference)
);

create table if not exists public.bank_reconciliations (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 bank_account_id uuid not null references public.bank_accounts(id) on delete restrict,
 period_start date not null, period_end date not null,
 statement_balance numeric(14,2) not null,
 book_balance numeric(14,2) not null,
 difference numeric(14,2) generated always as (statement_balance-book_balance) stored,
 status text not null default 'draft' check(status in ('draft','completed')),
 notes text, created_by uuid references auth.users(id), completed_at timestamptz,
 created_at timestamptz not null default now(),
 check(period_end>=period_start)
);

create table if not exists public.accounting_accounts (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 account_code text not null,
 name text not null,
 account_type text not null check(account_type in ('asset','liability','equity','revenue','expense')),
 parent_id uuid references public.accounting_accounts(id) on delete set null,
 is_active boolean not null default true,
 created_at timestamptz not null default now(),
 unique(org_id,account_code)
);

create table if not exists public.journal_entries (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 entry_number text not null default ('DI-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6))),
 entry_date date not null default current_date,
 description text not null,
 source_type text, source_id uuid,
 status text not null default 'draft' check(status in ('draft','posted','reversed')),
 total_debit numeric(14,2) not null default 0,
 total_credit numeric(14,2) not null default 0,
 created_by uuid references auth.users(id),
 posted_by uuid references auth.users(id),
 posted_at timestamptz,
 created_at timestamptz not null default now(),
 unique(org_id,entry_number)
);

create table if not exists public.journal_lines (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 journal_entry_id uuid not null references public.journal_entries(id) on delete cascade,
 account_id uuid not null references public.accounting_accounts(id) on delete restrict,
 description text,
 debit numeric(14,2) not null default 0 check(debit>=0),
 credit numeric(14,2) not null default 0 check(credit>=0),
 check((debit>0 and credit=0) or (credit>0 and debit=0))
);

create table if not exists public.recurring_billing_rules (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 contract_id uuid not null references public.customer_contracts(id) on delete cascade,
 description text not null,
 amount numeric(14,2) not null check(amount>0),
 interval_months integer not null default 1 check(interval_months between 1 and 12),
 next_run_date date not null,
 due_days integer not null default 15 check(due_days between 0 and 120),
 active boolean not null default true,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);

alter table public.invoices add column if not exists recurring_rule_id uuid references public.recurring_billing_rules(id) on delete set null;
create unique index if not exists ux_invoice_recurring_period on public.invoices(recurring_rule_id,period_start) where recurring_rule_id is not null;

create table if not exists public.late_fee_policies (
 org_id uuid primary key references public.organizations(id) on delete cascade,
 grace_days integer not null default 0 check(grace_days between 0 and 365),
 fee_type text not null default 'percentage' check(fee_type in ('percentage','fixed')),
 fee_value numeric(12,4) not null default 0 check(fee_value>=0),
 maximum_fee numeric(14,2),
 updated_by uuid references auth.users(id), updated_at timestamptz not null default now(),
 check(maximum_fee is null or maximum_fee>=0)
);

create table if not exists public.late_fee_assessments (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 invoice_id uuid not null references public.invoices(id) on delete cascade,
 assessed_on date not null,
 amount numeric(14,2) not null check(amount>0),
 created_at timestamptz not null default now(),
 unique(invoice_id)
);

create table if not exists public.customer_service_cases (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid references public.customers(id) on delete set null,
 case_number text not null default ('AT-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6))),
 category text not null check(category in ('billing','water_quality','supply','meter','connection','complaint','other')),
 subject text not null, description text,
 priority text not null default 'normal' check(priority in ('low','normal','high','urgent')),
 status text not null default 'open' check(status in ('open','assigned','in_progress','waiting_customer','resolved','closed')),
 assigned_to uuid references auth.users(id),
 due_at timestamptz, resolved_at timestamptz, resolution text,
 created_by uuid references auth.users(id), created_at timestamptz not null default now(),
 unique(org_id,case_number)
);

create table if not exists public.customer_feedback (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid references public.customers(id) on delete set null,
 case_id uuid references public.customer_service_cases(id) on delete set null,
 rating integer not null check(rating between 1 and 5),
 comments text, submitted_at timestamptz not null default now()
);

create table if not exists public.communication_outbox (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid references public.customers(id) on delete set null,
 channel text not null check(channel in ('sms','email')),
 recipient text not null,
 subject text, body text not null,
 status text not null default 'queued' check(status in ('queued','processing','sent','failed','cancelled')),
 attempt_count integer not null default 0,
 last_error text, provider_reference text,
 scheduled_at timestamptz not null default now(),
 sent_at timestamptz, created_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);

create table if not exists public.organization_branches (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 branch_code text not null, name text not null,
 address text, phone text, email text, manager_user_id uuid references auth.users(id),
 is_active boolean not null default true, created_at timestamptz not null default now(),
 unique(org_id,branch_code)
);

create table if not exists public.organization_branding (
 org_id uuid primary key references public.organizations(id) on delete cascade,
 legal_name text, nuit text, address text, phone text, email text, website text,
 logo_path text, primary_color text not null default '#167D9A',
 document_footer text, updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now()
);

create table if not exists public.role_permission_overrides (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 role text not null check(role in ('owner','admin','manager','finance','reader','technician','customer_service','cashier')),
 permission_key text not null,
 allowed boolean not null,
 updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now(),
 unique(org_id,role,permission_key)
);

create table if not exists public.webhook_endpoints (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 name text not null, endpoint_url text not null,
 event_types text[] not null default '{}',
 secret_hash text,
 is_active boolean not null default false,
 created_by uuid references auth.users(id), created_at timestamptz not null default now()
);

create table if not exists public.webhook_deliveries (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 endpoint_id uuid not null references public.webhook_endpoints(id) on delete cascade,
 event_type text not null, payload jsonb not null default '{}',
 status text not null default 'queued' check(status in ('queued','processing','delivered','failed')),
 attempt_count integer not null default 0,
 response_code integer, response_excerpt text, next_attempt_at timestamptz not null default now(),
 delivered_at timestamptz, created_at timestamptz not null default now()
);

create table if not exists public.subscription_plans (
 id uuid primary key default gen_random_uuid(),
 plan_code text not null unique, name text not null,
 monthly_price numeric(14,2) not null default 0 check(monthly_price>=0),
 annual_price numeric(14,2) not null default 0 check(annual_price>=0),
 limits jsonb not null default '{}', features jsonb not null default '{}',
 is_public boolean not null default true, is_active boolean not null default true,
 created_at timestamptz not null default now()
);

create table if not exists public.organization_subscriptions (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 plan_id uuid references public.subscription_plans(id) on delete set null,
 status text not null default 'trial' check(status in ('trial','active','past_due','suspended','cancelled')),
 billing_cycle text not null default 'monthly' check(billing_cycle in ('monthly','annual')),
 started_at date not null default current_date,
 current_period_start date, current_period_end date,
 external_customer_ref text, external_subscription_ref text,
 created_at timestamptz not null default now(),
 unique(org_id)
);

create table if not exists public.subscription_events (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 subscription_id uuid references public.organization_subscriptions(id) on delete set null,
 event_type text not null, details jsonb not null default '{}',
 created_at timestamptz not null default now()
);

create table if not exists public.dashboard_preferences (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 layout jsonb not null default '{}', updated_at timestamptz not null default now(),
 unique(org_id,user_id)
);

create table if not exists private.api_clients (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 client_name text not null, token_hash text not null unique,
 scopes text[] not null default '{}', is_active boolean not null default true,
 expires_at timestamptz, last_used_at timestamptz,
 created_by uuid references auth.users(id), created_at timestamptz not null default now()
);

-- Composite-tenant validation for related records.
create or replace function private.validate_aquagest_enterprise_tenant()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 if tg_table_name='purchase_orders' then
  if not exists(select 1 from public.suppliers s where s.id=new.supplier_id and s.org_id=new.org_id) then raise exception 'Fornecedor fora da organização.'; end if;
 elsif tg_table_name='purchase_order_lines' then
  if not exists(select 1 from public.purchase_orders p where p.id=new.purchase_order_id and p.org_id=new.org_id) then raise exception 'Encomenda fora da organização.'; end if;
  if not exists(select 1 from public.inventory_items i where i.id=new.item_id and i.org_id=new.org_id) then raise exception 'Artigo fora da organização.'; end if;
 elsif tg_table_name='stock_balances' then
  if not exists(select 1 from public.stock_locations l where l.id=new.location_id and l.org_id=new.org_id) or not exists(select 1 from public.inventory_items i where i.id=new.item_id and i.org_id=new.org_id) then raise exception 'Localização ou artigo fora da organização.'; end if;
 elsif tg_table_name='stock_transfers' then
  if not exists(select 1 from public.stock_locations l where l.id=new.from_location_id and l.org_id=new.org_id) or not exists(select 1 from public.stock_locations l where l.id=new.to_location_id and l.org_id=new.org_id) or not exists(select 1 from public.inventory_items i where i.id=new.item_id and i.org_id=new.org_id) then raise exception 'Transferência contém recursos de outra organização.'; end if;
 elsif tg_table_name='work_order_visits' or tg_table_name='work_order_attachments' or tg_table_name='work_order_signatures' then
  if not exists(select 1 from public.work_orders w where w.id=new.work_order_id and w.org_id=new.org_id) then raise exception 'Ordem de trabalho fora da organização.'; end if;
 elsif tg_table_name='recurring_billing_rules' then
  if not exists(select 1 from public.customer_contracts c where c.id=new.contract_id and c.org_id=new.org_id and c.status='active') then raise exception 'Contrato não pertence à organização ou não está activo.'; end if;
 elsif tg_table_name='journal_lines' then
  if not exists(select 1 from public.journal_entries j where j.id=new.journal_entry_id and j.org_id=new.org_id) or not exists(select 1 from public.accounting_accounts a where a.id=new.account_id and a.org_id=new.org_id and a.is_active) then raise exception 'Lançamento ou conta contabilística inválida.'; end if;
 elsif tg_table_name='bank_transactions' then
  if not exists(select 1 from public.bank_accounts b where b.id=new.bank_account_id and b.org_id=new.org_id) then raise exception 'Conta bancária fora da organização.'; end if;
 end if;
 return new;
end $$;

drop trigger if exists trg_po_tenant on public.purchase_orders;
create trigger trg_po_tenant before insert or update on public.purchase_orders for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_po_line_tenant on public.purchase_order_lines;
create trigger trg_po_line_tenant before insert or update on public.purchase_order_lines for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_stock_balance_tenant on public.stock_balances;
create trigger trg_stock_balance_tenant before insert or update on public.stock_balances for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_stock_transfer_tenant on public.stock_transfers;
create trigger trg_stock_transfer_tenant before insert or update on public.stock_transfers for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_work_visit_tenant on public.work_order_visits;
create trigger trg_work_visit_tenant before insert or update on public.work_order_visits for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_work_attachment_tenant on public.work_order_attachments;
create trigger trg_work_attachment_tenant before insert or update on public.work_order_attachments for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_work_signature_tenant on public.work_order_signatures;
create trigger trg_work_signature_tenant before insert or update on public.work_order_signatures for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_recurring_rule_tenant on public.recurring_billing_rules;
create trigger trg_recurring_rule_tenant before insert or update on public.recurring_billing_rules for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_journal_line_tenant on public.journal_lines;
create trigger trg_journal_line_tenant before insert or update on public.journal_lines for each row execute function private.validate_aquagest_enterprise_tenant();
drop trigger if exists trg_bank_transaction_tenant on public.bank_transactions;
create trigger trg_bank_transaction_tenant before insert or update on public.bank_transactions for each row execute function private.validate_aquagest_enterprise_tenant();

-- Keep purchase totals derived from their lines, never manually trusted.
create or replace function private.recalculate_purchase_order_total()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_org uuid; v_order uuid; v_total numeric(14,2);
begin
 v_org:=coalesce(new.org_id,old.org_id); v_order:=coalesce(new.purchase_order_id,old.purchase_order_id);
 select coalesce(sum(line_total),0) into v_total from public.purchase_order_lines where org_id=v_org and purchase_order_id=v_order;
 update public.purchase_orders set subtotal=v_total,total_amount=v_total+tax_amount where id=v_order and org_id=v_org;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
drop trigger if exists trg_recalculate_purchase_order_total on public.purchase_order_lines;
create trigger trg_recalculate_purchase_order_total after insert or update or delete on public.purchase_order_lines for each row execute function private.recalculate_purchase_order_total();

-- Organization-scoped policies. Reads are available to members; writes are role-gated.
do $$
declare t text;
begin
 foreach t in array array[
  'suppliers','purchase_orders','purchase_order_lines','goods_receipts','goods_receipt_lines',
  'stock_locations','stock_balances','stock_transfers','stock_counts','stock_count_lines',
  'fleet_vehicles','fleet_logs','work_order_visits','work_order_attachments','work_order_signatures',
  'water_production_records','water_flow_readings','pressure_readings','iot_devices','iot_telemetry',
  'bank_accounts','bank_transactions','bank_reconciliations','accounting_accounts','journal_entries','journal_lines',
  'recurring_billing_rules','late_fee_policies','late_fee_assessments',
  'customer_service_cases','customer_feedback','communication_outbox',
  'organization_branches','organization_branding','role_permission_overrides',
  'webhook_endpoints','webhook_deliveries','organization_subscriptions','subscription_events',
  'dashboard_preferences'
 ] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('drop policy if exists %I on public.%I',t||'_member_select',t);
  execute format('create policy %I on public.%I for select to authenticated using (private.has_org_role(org_id,null))',t||'_member_select',t);
  execute format('drop policy if exists %I on public.%I',t||'_staff_insert',t);
  execute format('create policy %I on public.%I for insert to authenticated with check (private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''technician'',''reader'',''customer_service'',''cashier'']))',t||'_staff_insert',t);
  execute format('drop policy if exists %I on public.%I',t||'_staff_update',t);
  execute format('create policy %I on public.%I for update to authenticated using (private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''technician'',''customer_service'',''cashier''])) with check (private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''technician'',''customer_service'',''cashier'']))',t||'_staff_update',t);
  execute format('drop policy if exists %I on public.%I',t||'_admin_delete',t);
  execute format('create policy %I on public.%I for delete to authenticated using (private.has_org_role(org_id,array[''owner'',''admin'',''manager'']))',t||'_admin_delete',t);
  execute format('grant select,insert,update,delete on public.%I to authenticated',t);
 end loop;
end $$;

-- Tables that are strictly manager-owned only.
drop policy if exists late_fee_policies_member_select on public.late_fee_policies;
create policy late_fee_policies_member_select on public.late_fee_policies for select to authenticated using(private.has_org_role(org_id,null));
drop policy if exists late_fee_policies_staff_insert on public.late_fee_policies;
create policy late_fee_policies_staff_insert on public.late_fee_policies for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists late_fee_policies_staff_update on public.late_fee_policies;
create policy late_fee_policies_staff_update on public.late_fee_policies for update to authenticated using(private.has_org_role(org_id,array['owner','admin','manager','finance'])) with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists organization_branding_admin_update on public.organization_branding;
create policy organization_branding_admin_update on public.organization_branding for update to authenticated using(private.has_org_role(org_id,array['owner','admin'])) with check(private.has_org_role(org_id,array['owner','admin']));
drop policy if exists organization_branding_admin_insert on public.organization_branding;
create policy organization_branding_admin_insert on public.organization_branding for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin']));
drop policy if exists role_permission_overrides_admin_insert on public.role_permission_overrides;
create policy role_permission_overrides_admin_insert on public.role_permission_overrides for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin']));
drop policy if exists role_permission_overrides_admin_update on public.role_permission_overrides;
create policy role_permission_overrides_admin_update on public.role_permission_overrides for update to authenticated using(private.has_org_role(org_id,array['owner','admin'])) with check(private.has_org_role(org_id,array['owner','admin']));
drop policy if exists role_permission_overrides_admin_delete on public.role_permission_overrides;
create policy role_permission_overrides_admin_delete on public.role_permission_overrides for delete to authenticated using(private.has_org_role(org_id,array['owner','admin']));

-- Permission helper. Owner/admin remain fully privileged; optional per-role overrides are explicit.
create or replace function public.has_org_permission(p_org_id uuid,p_permission_key text)
returns boolean language plpgsql stable security invoker set search_path=''
as $$
declare v_role text; v_override boolean;
begin
 if auth.uid() is null or p_permission_key is null or length(trim(p_permission_key))=0 then return false; end if;
 select role into v_role from public.organization_members where org_id=p_org_id and user_id=auth.uid();
 if not found then return false; end if;
 if v_role in ('owner','admin') then return true; end if;
 select allowed into v_override from public.role_permission_overrides where org_id=p_org_id and role=v_role and permission_key=p_permission_key;
 return coalesce(v_override,false);
end $$;
revoke all on function public.has_org_permission(uuid,text) from public,anon;
grant execute on function public.has_org_permission(uuid,text) to authenticated;

-- Purchase workflow.
create or replace function private.approve_purchase_order(p_order_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_order public.purchase_orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_order from public.purchase_orders where id=p_order_id for update;
 if not found or not private.has_org_role(v_order.org_id,array['owner','admin','manager']) then raise exception 'Encomenda inexistente ou sem permissão.'; end if;
 if v_order.status<>'submitted' then raise exception 'A encomenda tem de estar submetida para aprovação.'; end if;
 if not exists(select 1 from public.purchase_order_lines where purchase_order_id=p_order_id and org_id=v_order.org_id) then raise exception 'Adiciona pelo menos um artigo antes de aprovar.'; end if;
 perform set_config('aquagest.purchase_workflow','on',true);
 update public.purchase_orders set status='approved',approved_by=auth.uid(),approved_at=now() where id=p_order_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_order.org_id,auth.uid(),'purchase_order.approved','purchase_orders',p_order_id,'{}'::jsonb);
end $$;
create or replace function public.approve_purchase_order(p_order_id uuid)
returns void language sql security invoker set search_path=''
as $$ select private.approve_purchase_order(p_order_id); $$;
revoke all on function public.approve_purchase_order(uuid) from public,anon;
grant execute on function public.approve_purchase_order(uuid) to authenticated;

create or replace function private.receive_purchase_order(p_order_id uuid,p_notes text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_order public.purchase_orders%rowtype; v_receipt uuid; v_line record; v_qty numeric(14,3); v_location uuid;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_order from public.purchase_orders where id=p_order_id for update;
 if not found or not private.has_org_role(v_order.org_id,array['owner','admin','manager','technician']) then raise exception 'Encomenda inexistente ou sem permissão.'; end if;
 if v_order.status not in ('approved','partially_received') then raise exception 'A encomenda ainda não foi aprovada ou já foi recebida.'; end if;
 select id into v_location from public.stock_locations where org_id=v_order.org_id and is_default and is_active limit 1;
 if v_location is null then select id into v_location from public.stock_locations where org_id=v_order.org_id and is_active order by created_at limit 1; end if;
 if v_location is null then raise exception 'Cria primeiro uma localização de stock.'; end if;
 perform set_config('aquagest.purchase_workflow','on',true);
 insert into public.goods_receipts(org_id,purchase_order_id,received_by,notes) values(v_order.org_id,p_order_id,auth.uid(),p_notes) returning id into v_receipt;
 for v_line in select * from public.purchase_order_lines where purchase_order_id=p_order_id and org_id=v_order.org_id for update loop
  v_qty:=v_line.ordered_quantity-v_line.received_quantity;
  if v_qty>0 then
   update public.purchase_order_lines set received_quantity=ordered_quantity where id=v_line.id;
   update public.inventory_items set quantity=quantity+v_qty,unit_cost=v_line.unit_cost where id=v_line.item_id and org_id=v_order.org_id;
   insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by)
   values(v_order.org_id,v_line.item_id,'in',v_qty,v_order.order_number,'Recepção de encomenda '||v_order.order_number,auth.uid());
   insert into public.goods_receipt_lines(org_id,receipt_id,purchase_order_line_id,item_id,quantity,unit_cost)
   values(v_order.org_id,v_receipt,v_line.id,v_line.item_id,v_qty,v_line.unit_cost);
   insert into public.stock_balances(org_id,location_id,item_id,quantity)
   values(v_order.org_id,v_location,v_line.item_id,v_qty)
   on conflict(org_id,location_id,item_id) do update set quantity=public.stock_balances.quantity+excluded.quantity,updated_at=now();
  end if;
 end loop;
 update public.purchase_orders set status='received' where id=p_order_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_order.org_id,auth.uid(),'purchase_order.received','purchase_orders',p_order_id,jsonb_build_object('receipt_id',v_receipt));
 return v_receipt;
end $$;
create or replace function public.receive_purchase_order(p_order_id uuid,p_notes text default null)
returns uuid language sql security invoker set search_path=''
as $$ select private.receive_purchase_order(p_order_id,p_notes); $$;
revoke all on function public.receive_purchase_order(uuid,text) from public,anon;
grant execute on function public.receive_purchase_order(uuid,text) to authenticated;

create or replace function public.transfer_stock(p_org_id uuid,p_from_location_id uuid,p_to_location_id uuid,p_item_id uuid,p_quantity numeric,p_notes text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_source numeric(14,3); v_id uuid;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager','technician']) then raise exception 'Sem permissão para transferir stock.'; end if;
 if p_quantity is null or p_quantity<=0 or p_from_location_id=p_to_location_id then raise exception 'Quantidade ou localização inválida.'; end if;
 if not exists(select 1 from public.stock_locations where id=p_from_location_id and org_id=p_org_id and is_active) or not exists(select 1 from public.stock_locations where id=p_to_location_id and org_id=p_org_id and is_active) or not exists(select 1 from public.inventory_items where id=p_item_id and org_id=p_org_id) then raise exception 'Localizações ou artigo inválidos.'; end if;
 select quantity into v_source from public.stock_balances where org_id=p_org_id and location_id=p_from_location_id and item_id=p_item_id for update;
 if coalesce(v_source,0)<p_quantity then raise exception 'Stock insuficiente na localização de origem.'; end if;
 update public.stock_balances set quantity=quantity-p_quantity,updated_at=now() where org_id=p_org_id and location_id=p_from_location_id and item_id=p_item_id;
 insert into public.stock_balances(org_id,location_id,item_id,quantity) values(p_org_id,p_to_location_id,p_item_id,p_quantity)
 on conflict(org_id,location_id,item_id) do update set quantity=public.stock_balances.quantity+excluded.quantity,updated_at=now();
 insert into public.stock_transfers(org_id,from_location_id,to_location_id,item_id,quantity,notes,created_by)
 values(p_org_id,p_from_location_id,p_to_location_id,p_item_id,p_quantity,p_notes,auth.uid()) returning id into v_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(p_org_id,auth.uid(),'inventory.transferred','stock_transfers',v_id,jsonb_build_object('item_id',p_item_id,'quantity',p_quantity));
 return v_id;
end $$;
revoke all on function public.transfer_stock(uuid,uuid,uuid,uuid,numeric,text) from public,anon;
grant execute on function public.transfer_stock(uuid,uuid,uuid,uuid,numeric,text) to authenticated;

create or replace function public.close_stock_count(p_count_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_count public.stock_counts%rowtype; v_line record; v_current numeric(14,3); v_delta numeric(14,3);
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_count from public.stock_counts where id=p_count_id for update;
 if not found or not private.has_org_role(v_count.org_id,array['owner','admin','manager']) then raise exception 'Inventário inexistente ou sem permissão.'; end if;
 if v_count.status='closed' then raise exception 'Este inventário já foi fechado.'; end if;
 for v_line in select * from public.stock_count_lines where count_id=p_count_id and org_id=v_count.org_id for update loop
  select coalesce(quantity,0) into v_current from public.stock_balances where org_id=v_count.org_id and location_id=v_count.location_id and item_id=v_line.item_id for update;
  v_delta:=v_line.counted_quantity-coalesce(v_current,0);
  insert into public.stock_balances(org_id,location_id,item_id,quantity) values(v_count.org_id,v_count.location_id,v_line.item_id,v_line.counted_quantity)
  on conflict(org_id,location_id,item_id) do update set quantity=excluded.quantity,updated_at=now();
  if v_delta<>0 then
   update public.inventory_items set quantity=greatest(0,quantity+v_delta) where id=v_line.item_id and org_id=v_count.org_id;
   insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by)
   values(v_count.org_id,v_line.item_id,'adjustment',abs(v_delta),v_count.count_number,'Ajuste de inventário físico',auth.uid());
  end if;
 end loop;
 update public.stock_counts set status='closed',closed_by=auth.uid(),closed_at=now() where id=p_count_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_count.org_id,auth.uid(),'inventory.count_closed','stock_counts',p_count_id,'{}'::jsonb);
end $$;
revoke all on function public.close_stock_count(uuid) from public,anon;
grant execute on function public.close_stock_count(uuid) to authenticated;

-- Recurring contract charges produce draft invoices for review and are idempotent per period.
create or replace function private.generate_recurring_invoices(p_org_id uuid,p_until date default current_date)
returns integer language plpgsql security definer set search_path=''
as $$
declare v_rule record; v_contract public.customer_contracts%rowtype; v_period_end date; v_count integer:=0; v_invoice uuid; v_period_start date;
begin
 if auth.uid() is not null and not private.has_org_role(p_org_id,array['owner','admin','manager','finance']) then raise exception 'Sem permissão para gerar facturação recorrente.'; end if;
 for v_rule in select * from public.recurring_billing_rules where org_id=p_org_id and active and next_run_date<=p_until order by next_run_date for update loop
  select * into v_contract from public.customer_contracts where id=v_rule.contract_id and org_id=p_org_id and status='active';
  if found then
   v_period_start:=v_rule.next_run_date;
   v_period_end:=(v_period_start+make_interval(months=>v_rule.interval_months)-interval '1 day')::date;
   insert into public.invoices(org_id,customer_id,issue_date,due_date,period_start,period_end,consumption_m3,subtotal,tax_amount,total_amount,balance_due,currency_code,status,tariff_snapshot,recurring_rule_id)
   values(p_org_id,v_contract.customer_id,current_date,current_date+v_rule.due_days,v_period_start,v_period_end,0,v_rule.amount,0,v_rule.amount,v_rule.amount,'MZN','draft',jsonb_build_object('source','recurring_contract','description',v_rule.description),v_rule.id)
   on conflict(recurring_rule_id,period_start) where recurring_rule_id is not null do nothing returning id into v_invoice;
   if v_invoice is not null then
    insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total)
    values(p_org_id,v_invoice,v_rule.description,1,v_rule.amount,v_rule.amount);
    v_count:=v_count+1;
   end if;
   update public.recurring_billing_rules set next_run_date=(v_period_start+make_interval(months=>v_rule.interval_months))::date where id=v_rule.id;
  else
   update public.recurring_billing_rules set active=false where id=v_rule.id;
  end if;
  v_invoice:=null;
 end loop;
 return v_count;
end $$;
create or replace function public.generate_recurring_invoices(p_org_id uuid,p_until date default current_date)
returns integer language sql security invoker set search_path=''
as $$ select private.generate_recurring_invoices(p_org_id,p_until); $$;
revoke all on function public.generate_recurring_invoices(uuid,date) from public,anon;
grant execute on function public.generate_recurring_invoices(uuid,date) to authenticated;

create or replace function private.apply_late_fees(p_org_id uuid,p_as_of date default current_date)
returns integer language plpgsql security definer set search_path=''
as $$
declare v_policy public.late_fee_policies%rowtype; v_invoice record; v_fee numeric(14,2); v_count integer:=0;
begin
 if auth.uid() is not null and not private.has_org_role(p_org_id,array['owner','admin','manager','finance']) then raise exception 'Sem permissão para aplicar multas.'; end if;
 select * into v_policy from public.late_fee_policies where org_id=p_org_id;
 if not found or v_policy.fee_value<=0 then return 0; end if;
 for v_invoice in select * from public.invoices i where i.org_id=p_org_id and i.balance_due>0 and i.due_date+v_policy.grace_days<p_as_of and i.status not in ('void','draft') and not exists(select 1 from public.late_fee_assessments a where a.invoice_id=i.id) for update loop
  v_fee:=case when v_policy.fee_type='percentage' then round(v_invoice.balance_due*v_policy.fee_value/100,2) else round(v_policy.fee_value,2) end;
  if v_policy.maximum_fee is not null then v_fee:=least(v_fee,v_policy.maximum_fee); end if;
  v_fee:=least(v_fee,v_invoice.balance_due);
  if v_fee>0 then
   insert into public.invoice_adjustments(org_id,invoice_id,adjustment_type,amount,reason,created_by)
   values(p_org_id,v_invoice.id,'late_fee',v_fee,'Multa por atraso, aplicada segundo a política configurada',auth.uid());
   insert into public.late_fee_assessments(org_id,invoice_id,assessed_on,amount) values(p_org_id,v_invoice.id,p_as_of,v_fee);
   update public.invoices set total_amount=total_amount+v_fee,balance_due=balance_due+v_fee,status='overdue' where id=v_invoice.id;
   v_count:=v_count+1;
  end if;
 end loop;
 return v_count;
end $$;
create or replace function public.apply_late_fees(p_org_id uuid,p_as_of date default current_date)
returns integer language sql security invoker set search_path=''
as $$ select private.apply_late_fees(p_org_id,p_as_of); $$;
revoke all on function public.apply_late_fees(uuid,date) from public,anon;
grant execute on function public.apply_late_fees(uuid,date) to authenticated;

-- Accounting: a journal is posted only when debits and credits balance.
create or replace function public.post_journal_entry(p_org_id uuid,p_description text,p_entry_date date,p_lines jsonb)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_entry uuid; v_row jsonb; v_account uuid; v_debit numeric(14,2); v_credit numeric(14,2); v_debits numeric(14,2):=0; v_credits numeric(14,2):=0; v_count integer:=0;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager','finance']) then raise exception 'Sem permissão para lançar movimentos contabilísticos.'; end if;
 if length(trim(coalesce(p_description,'')))<3 or jsonb_typeof(p_lines)<>'array' then raise exception 'Descrição e linhas contabilísticas são obrigatórias.'; end if;
 insert into public.journal_entries(org_id,description,entry_date,created_by) values(p_org_id,trim(p_description),coalesce(p_entry_date,current_date),auth.uid()) returning id into v_entry;
 for v_row in select value from jsonb_array_elements(p_lines) loop
  v_account:=(v_row->>'account_id')::uuid;
  v_debit:=coalesce((v_row->>'debit')::numeric,0);
  v_credit:=coalesce((v_row->>'credit')::numeric,0);
  if v_debit<0 or v_credit<0 or ((v_debit>0)=(v_credit>0)) then raise exception 'Cada linha deve conter apenas débito ou crédito positivo.'; end if;
  if not exists(select 1 from public.accounting_accounts where id=v_account and org_id=p_org_id and is_active) then raise exception 'Conta contabilística inválida.'; end if;
  insert into public.journal_lines(org_id,journal_entry_id,account_id,debit,credit,description)
  values(p_org_id,v_entry,v_account,v_debit,v_credit,v_row->>'description');
  v_debits:=v_debits+v_debit; v_credits:=v_credits+v_credit; v_count:=v_count+1;
 end loop;
 if v_count<2 or round(v_debits,2)<>round(v_credits,2) or v_debits<=0 then raise exception 'O lançamento deve ter pelo menos duas linhas e débito igual ao crédito.'; end if;
 update public.journal_entries set status='posted',total_debit=v_debits,total_credit=v_credits,posted_by=auth.uid(),posted_at=now() where id=v_entry;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(p_org_id,auth.uid(),'accounting.journal_posted','journal_entries',v_entry,jsonb_build_object('debit',v_debits,'credit',v_credits));
 return v_entry;
end $$;
revoke all on function public.post_journal_entry(uuid,text,date,jsonb) from public,anon;
grant execute on function public.post_journal_entry(uuid,text,date,jsonb) to authenticated;

create or replace function public.match_bank_transaction(p_transaction_id uuid,p_payment_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_tx public.bank_transactions%rowtype; v_payment public.payments%rowtype;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_tx from public.bank_transactions where id=p_transaction_id for update;
 if not found or not private.has_org_role(v_tx.org_id,array['owner','admin','manager','finance']) then raise exception 'Movimento bancário inexistente ou sem permissão.'; end if;
 select * into v_payment from public.payments where id=p_payment_id and org_id=v_tx.org_id;
 if not found or v_payment.status<>'confirmed' or abs(v_tx.amount-v_payment.amount)>0.01 then raise exception 'Pagamento não confirmado ou valor incompatível.'; end if;
 if exists(select 1 from public.bank_transactions where matched_payment_id=p_payment_id and status='matched') then raise exception 'Este pagamento já foi conciliado.'; end if;
 update public.bank_transactions set matched_payment_id=p_payment_id,status='matched',matched_by=auth.uid() where id=p_transaction_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_tx.org_id,auth.uid(),'bank_transaction.matched','bank_transactions',p_transaction_id,jsonb_build_object('payment_id',p_payment_id));
end $$;
revoke all on function public.match_bank_transaction(uuid,uuid) from public,anon;
grant execute on function public.match_bank_transaction(uuid,uuid) to authenticated;

-- Automatic technician assignment uses the lowest active workload within the same organisation.
create or replace function public.auto_assign_work_order(p_work_order_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_order public.work_orders%rowtype; v_assignee uuid;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_order from public.work_orders where id=p_work_order_id for update;
 if not found or not private.has_org_role(v_order.org_id,array['owner','admin','manager']) then raise exception 'Ordem inexistente ou sem permissão.'; end if;
 select m.user_id into v_assignee
 from public.organization_members m
 where m.org_id=v_order.org_id and m.role='technician'
 order by (select count(*) from public.work_orders w where w.org_id=v_order.org_id and w.assigned_to=m.user_id and w.status in ('open','assigned','in_progress')),m.created_at
 limit 1;
 if v_assignee is null then raise exception 'Não existem técnicos activos nesta organização.'; end if;
 update public.work_orders set assigned_to=v_assignee,status='assigned' where id=p_work_order_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_order.org_id,auth.uid(),'work_order.auto_assigned','work_orders',p_work_order_id,jsonb_build_object('assigned_to',v_assignee));
 return v_assignee;
end $$;
revoke all on function public.auto_assign_work_order(uuid) from public,anon;
grant execute on function public.auto_assign_work_order(uuid) to authenticated;

-- Service role-only queue claim and acknowledgement for the communications Edge Function.
create or replace function private.claim_communication_outbox(p_batch_size integer default 20)
returns setof public.communication_outbox language plpgsql security definer set search_path=''
as $$
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Apenas o serviço de entrega pode reclamar mensagens.'; end if;
 return query
 with picked as (
  select id from public.communication_outbox
  where status='queued' and scheduled_at<=now() and attempt_count<5
  order by scheduled_at,created_at
  for update skip locked
  limit greatest(1,least(coalesce(p_batch_size,20),100))
 )
 update public.communication_outbox o set status='processing',attempt_count=attempt_count+1
 from picked where o.id=picked.id returning o.*;
end $$;
revoke all on function private.claim_communication_outbox(integer) from public,anon,authenticated;
grant execute on function private.claim_communication_outbox(integer) to service_role;

create or replace function private.complete_communication_outbox(p_message_id uuid,p_success boolean,p_provider_reference text default null,p_error text default null)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Apenas o serviço de entrega pode concluir mensagens.'; end if;
 update public.communication_outbox
 set status=case when p_success then 'sent' when attempt_count>=5 then 'failed' else 'queued' end,
     provider_reference=coalesce(p_provider_reference,provider_reference),
     last_error=case when p_success then null else left(coalesce(p_error,'Falha de entrega'),1000) end,
     sent_at=case when p_success then now() else sent_at end,
     scheduled_at=case when not p_success and attempt_count<5 then now()+make_interval(mins=>least(60,attempt_count*5)) else scheduled_at end
 where id=p_message_id and status='processing';
end $$;
revoke all on function private.complete_communication_outbox(uuid,boolean,text,text) from public,anon,authenticated;
grant execute on function private.complete_communication_outbox(uuid,boolean,text,text) to service_role;

-- Operational indexes.
create index if not exists idx_purchase_orders_org_status_date on public.purchase_orders(org_id,status,order_date desc);
create index if not exists idx_purchase_lines_order on public.purchase_order_lines(purchase_order_id);
create index if not exists idx_goods_receipts_order on public.goods_receipts(org_id,purchase_order_id,received_at desc);
create index if not exists idx_stock_balances_location on public.stock_balances(org_id,location_id,item_id);
create index if not exists idx_stock_transfers_org_date on public.stock_transfers(org_id,created_at desc);
create index if not exists idx_fleet_logs_vehicle_date on public.fleet_logs(org_id,vehicle_id,logged_at desc);
create index if not exists idx_work_visits_order_date on public.work_order_visits(org_id,work_order_id,check_in_at desc);
create index if not exists idx_water_production_org_date on public.water_production_records(org_id,measured_at desc);
create index if not exists idx_water_flow_org_date on public.water_flow_readings(org_id,measured_at desc);
create index if not exists idx_pressure_org_date on public.pressure_readings(org_id,measured_at desc);
create index if not exists idx_iot_telemetry_device_date on public.iot_telemetry(org_id,device_id,recorded_at desc);
create index if not exists idx_bank_transactions_org_date on public.bank_transactions(org_id,transaction_date desc);
create index if not exists idx_journal_entries_org_date on public.journal_entries(org_id,entry_date desc);
create index if not exists idx_recurring_billing_due on public.recurring_billing_rules(org_id,active,next_run_date);
create index if not exists idx_cases_org_status_due on public.customer_service_cases(org_id,status,due_at);
create index if not exists idx_outbox_dispatch on public.communication_outbox(status,scheduled_at) where status in ('queued','processing');
create index if not exists idx_webhook_delivery_queue on public.webhook_deliveries(status,next_attempt_at) where status in ('queued','failed');
create index if not exists idx_subscription_events_org_date on public.subscription_events(org_id,created_at desc);
create index if not exists idx_dashboard_prefs_org_user on public.dashboard_preferences(org_id,user_id);

-- Run recurring drafts and late-fee assessment each day when pg_cron is enabled.
create or replace function private.process_due_aquagest_billing()
returns void language plpgsql security definer set search_path=''
as $$
declare v_org record;
begin
 for v_org in select id from public.organizations loop
  perform private.generate_recurring_invoices(v_org.id,current_date);
  perform private.apply_late_fees(v_org.id,current_date);
 end loop;
end $$;
revoke all on function private.process_due_aquagest_billing() from public,anon,authenticated;

do $$
begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
  execute 'select cron.schedule(''aquagest-recurring-billing-daily'',''15 1 * * *'',''select private.process_due_aquagest_billing();'')';
 end if;
exception when others then
 raise notice 'Facturação diária não foi agendada automaticamente: %',sqlerrm;
end $$;


-- Harden financial and stock ledgers: mutations must pass through atomic workflows.
create or replace function private.guard_purchase_order_status()
returns trigger language plpgsql set search_path=''
as $$
begin
 if new.status is distinct from old.status and coalesce(current_setting('aquagest.purchase_workflow',true),'')<>'on' then
  raise exception 'O estado da encomenda só pode ser alterado pelo fluxo de aprovação/recepção.';
 end if;
 return new;
end $$;
drop trigger if exists trg_guard_purchase_order_status on public.purchase_orders;
create trigger trg_guard_purchase_order_status before update on public.purchase_orders for each row execute function private.guard_purchase_order_status();

create or replace function public.submit_purchase_order(p_order_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_order public.purchase_orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_order from public.purchase_orders where id=p_order_id for update;
 if not found or not private.has_org_role(v_order.org_id,array['owner','admin','manager']) then raise exception 'Encomenda inexistente ou sem permissão.'; end if;
 if v_order.status<>'draft' or not exists(select 1 from public.purchase_order_lines where purchase_order_id=p_order_id) then raise exception 'A encomenda deve estar em rascunho e ter artigos.'; end if;
 perform set_config('aquagest.purchase_workflow','on',true);
 update public.purchase_orders set status='submitted' where id=p_order_id;
end $$;
revoke all on function public.submit_purchase_order(uuid) from public,anon;
grant execute on function public.submit_purchase_order(uuid) to authenticated;

alter table public.subscription_plans enable row level security;
drop policy if exists subscription_plans_public_select on public.subscription_plans;
create policy subscription_plans_public_select on public.subscription_plans for select to authenticated using(is_public and is_active);
grant select on public.subscription_plans to authenticated;
revoke insert,update,delete on public.subscription_plans from authenticated;

-- Remove client write access from ledgers that can only be changed by their transaction RPCs.
drop policy if exists stock_balances_staff_insert on public.stock_balances;
drop policy if exists stock_balances_staff_update on public.stock_balances;
drop policy if exists stock_balances_admin_delete on public.stock_balances;
revoke insert,update,delete on public.stock_balances from authenticated;

drop policy if exists stock_transfers_staff_insert on public.stock_transfers;
drop policy if exists stock_transfers_staff_update on public.stock_transfers;
drop policy if exists stock_transfers_admin_delete on public.stock_transfers;
revoke insert,update,delete on public.stock_transfers from authenticated;

drop policy if exists goods_receipts_staff_insert on public.goods_receipts;
drop policy if exists goods_receipts_staff_update on public.goods_receipts;
drop policy if exists goods_receipts_admin_delete on public.goods_receipts;
drop policy if exists goods_receipt_lines_staff_insert on public.goods_receipt_lines;
drop policy if exists goods_receipt_lines_staff_update on public.goods_receipt_lines;
drop policy if exists goods_receipt_lines_admin_delete on public.goods_receipt_lines;
revoke insert,update,delete on public.goods_receipts,public.goods_receipt_lines from authenticated;

drop policy if exists late_fee_assessments_staff_insert on public.late_fee_assessments;
drop policy if exists late_fee_assessments_staff_update on public.late_fee_assessments;
drop policy if exists late_fee_assessments_admin_delete on public.late_fee_assessments;
revoke insert,update,delete on public.late_fee_assessments from authenticated;

drop policy if exists journal_entries_staff_insert on public.journal_entries;
drop policy if exists journal_entries_staff_update on public.journal_entries;
drop policy if exists journal_entries_admin_delete on public.journal_entries;
drop policy if exists journal_lines_staff_insert on public.journal_lines;
drop policy if exists journal_lines_staff_update on public.journal_lines;
drop policy if exists journal_lines_admin_delete on public.journal_lines;
revoke insert,update,delete on public.journal_entries,public.journal_lines from authenticated;

drop policy if exists communication_outbox_staff_update on public.communication_outbox;
drop policy if exists communication_outbox_admin_delete on public.communication_outbox;
revoke update,delete on public.communication_outbox from authenticated;

drop policy if exists bank_transactions_staff_update on public.bank_transactions;
drop policy if exists bank_transactions_admin_delete on public.bank_transactions;
revoke update,delete on public.bank_transactions from authenticated;

drop policy if exists role_permission_overrides_staff_insert on public.role_permission_overrides;
drop policy if exists role_permission_overrides_staff_update on public.role_permission_overrides;
drop policy if exists role_permission_overrides_admin_delete on public.role_permission_overrides;
-- Recreate the only allowed mutation policies for permission overrides.
create policy role_permission_overrides_admin_delete on public.role_permission_overrides for delete to authenticated using(private.has_org_role(org_id,array['owner','admin']));

drop policy if exists organization_branding_staff_insert on public.organization_branding;
drop policy if exists organization_branding_staff_update on public.organization_branding;

drop policy if exists late_fee_policies_staff_insert on public.late_fee_policies;
drop policy if exists late_fee_policies_staff_update on public.late_fee_policies;
