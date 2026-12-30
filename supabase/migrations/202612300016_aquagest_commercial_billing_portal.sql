-- AquaGest expansion: commercial lifecycle, billing, cash control, field operations,
-- customer portal, documents, zones, reporting and auditability.
-- Additive migration: existing operational tables and records are preserved.

alter table public.meter_readings
  add column if not exists reviewed_by uuid references auth.users(id),
  add column if not exists reviewed_at timestamptz,
  add column if not exists review_notes text;

alter table public.work_orders
  add column if not exists maintenance_type text not null default 'corrective',
  add column if not exists resolution_notes text,
  add column if not exists estimated_cost numeric(14,2) not null default 0,
  add column if not exists actual_cost numeric(14,2) not null default 0,
  add column if not exists assigned_at timestamptz;

create table if not exists public.supply_zones (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 zone_code text not null,
 name text not null,
 zone_type text not null default 'distribution' check(zone_type in ('distribution','pressure','supply','maintenance')),
 description text,
 geometry jsonb not null default '{}'::jsonb,
 target_pressure_bar numeric(10,2),
 status text not null default 'active' check(status in ('active','inactive','maintenance')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(org_id,zone_code)
);
alter table public.assets add column if not exists zone_id uuid references public.supply_zones(id) on delete set null;
alter table public.service_connections add column if not exists zone_id uuid references public.supply_zones(id) on delete set null;

create table if not exists public.customer_contracts (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete restrict,
 connection_id uuid references public.service_connections(id) on delete set null,
 contract_number text not null,
 start_date date not null default current_date,
 end_date date,
 status text not null default 'draft' check(status in ('draft','active','suspended','terminated','expired')),
 deposit_amount numeric(14,2) not null default 0,
 monthly_fee numeric(14,2) not null default 0,
 contracted_use_m3 numeric(14,3),
 terms text,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 unique(org_id,contract_number),
 check(end_date is null or end_date>=start_date)
);

create table if not exists public.service_requests (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete cascade,
 connection_id uuid references public.service_connections(id) on delete set null,
 request_number text not null,
 request_type text not null check(request_type in ('new_connection','transfer','suspension','reactivation','disconnection','meter_change','inspection','other')),
 description text,
 priority text not null default 'normal' check(priority in ('low','normal','high','urgent')),
 status text not null default 'submitted' check(status in ('submitted','approved','scheduled','in_progress','completed','rejected','cancelled')),
 fee_amount numeric(14,2) not null default 0,
 assigned_to uuid references auth.users(id),
 scheduled_at timestamptz,
 completed_at timestamptz,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 unique(org_id,request_number)
);

create table if not exists public.meter_service_events (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 meter_id uuid not null references public.meters(id) on delete restrict,
 customer_id uuid not null references public.customers(id) on delete restrict,
 event_type text not null check(event_type in ('installed','inspected','repaired','replaced','removed','calibrated','transferred')),
 event_date timestamptz not null default now(),
 reading_before numeric(14,3),
 notes text,
 performed_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);

create table if not exists public.billing_cycles (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 cycle_code text not null,
 period_start date not null,
 period_end date not null,
 issue_date date not null default current_date,
 due_date date not null,
 status text not null default 'draft' check(status in ('draft','issued','closed','cancelled')),
 invoices_count integer not null default 0,
 total_amount numeric(14,2) not null default 0,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 unique(org_id,cycle_code),
 check(period_end>=period_start),
 check(due_date>=issue_date)
);

create table if not exists public.billing_cycle_invoices (
 org_id uuid not null references public.organizations(id) on delete cascade,
 cycle_id uuid not null references public.billing_cycles(id) on delete cascade,
 invoice_id uuid not null references public.invoices(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(cycle_id,invoice_id),
 unique(invoice_id)
);

create table if not exists public.cash_sessions (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 opened_by uuid not null references auth.users(id),
 opened_at timestamptz not null default now(),
 closed_by uuid references auth.users(id),
 closed_at timestamptz,
 opening_balance numeric(14,2) not null default 0,
 expected_cash numeric(14,2),
 counted_cash numeric(14,2),
 cash_difference numeric(14,2),
 status text not null default 'open' check(status in ('open','closed','cancelled')),
 notes text,
 closing_notes text,
 created_at timestamptz not null default now()
);
create unique index if not exists uq_cash_sessions_one_open_per_org
 on public.cash_sessions(org_id) where status='open';

create table if not exists public.invoice_adjustments (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 invoice_id uuid not null references public.invoices(id) on delete restrict,
 adjustment_type text not null check(adjustment_type in ('credit','debit','discount','late_fee','writeoff')),
 amount numeric(14,2) not null check(amount>0),
 reason text not null,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);

create table if not exists public.document_records (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 title text not null,
 category text not null default 'general',
 entity_type text,
 entity_id uuid,
 storage_path text not null,
 original_name text not null,
 mime_type text,
 file_size bigint not null default 0,
 uploaded_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);

create table if not exists public.notification_preferences (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 in_app_enabled boolean not null default true,
 sms_enabled boolean not null default true,
 email_enabled boolean not null default true,
 billing_alerts boolean not null default true,
 operations_alerts boolean not null default true,
 security_alerts boolean not null default true,
 updated_at timestamptz not null default now(),
 unique(org_id,user_id)
);

create table if not exists public.report_presets (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 name text not null,
 report_key text not null,
 filters jsonb not null default '{}'::jsonb,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);

create table if not exists public.maintenance_parts (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 work_order_id uuid not null references public.work_orders(id) on delete cascade,
 item_id uuid not null references public.inventory_items(id) on delete restrict,
 quantity numeric(14,3) not null check(quantity>0),
 unit_cost numeric(14,2) not null default 0,
 used_at timestamptz not null default now(),
 used_by uuid references auth.users(id)
);

create table if not exists public.outage_events (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 zone_id uuid references public.supply_zones(id) on delete set null,
 asset_id uuid references public.assets(id) on delete set null,
 title text not null,
 description text,
 cause text,
 started_at timestamptz not null default now(),
 estimated_restore_at timestamptz,
 restored_at timestamptz,
 status text not null default 'active' check(status in ('planned','active','restored','cancelled')),
 affected_customers integer not null default 0,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);

create index if not exists idx_service_requests_org_status on public.service_requests(org_id,status,created_at desc);
create index if not exists idx_contracts_org_customer on public.customer_contracts(org_id,customer_id,status);
create index if not exists idx_meter_events_org_meter on public.meter_service_events(org_id,meter_id,event_date desc);
create index if not exists idx_cycles_org_period on public.billing_cycles(org_id,period_start desc);
create index if not exists idx_cash_sessions_org_opened on public.cash_sessions(org_id,opened_at desc);
create index if not exists idx_documents_org_created on public.document_records(org_id,created_at desc);
create index if not exists idx_zones_org_status on public.supply_zones(org_id,status);
create index if not exists idx_outages_org_status on public.outage_events(org_id,status,started_at desc);
create index if not exists idx_adjustments_org_invoice on public.invoice_adjustments(org_id,invoice_id);

-- Every new business table receives organization-scoped RLS.
do $$
declare t text;
begin
 foreach t in array array[
  'supply_zones','customer_contracts','service_requests','meter_service_events',
  'billing_cycles','billing_cycle_invoices','cash_sessions','invoice_adjustments',
  'document_records','notification_preferences','report_presets','maintenance_parts','outage_events'
 ] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('drop policy if exists %I on public.%I',t||'_org_select',t);
  execute format('drop policy if exists %I on public.%I',t||'_org_insert',t);
  execute format('drop policy if exists %I on public.%I',t||'_org_update',t);
  execute format('drop policy if exists %I on public.%I',t||'_org_delete',t);
  execute format('create policy %I on public.%I for select to authenticated using (private.has_org_role(org_id,null))',t||'_org_select',t);
  execute format('create policy %I on public.%I for insert to authenticated with check (private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''reader'',''technician'',''customer_service'',''cashier'']))',t||'_org_insert',t);
  execute format('create policy %I on public.%I for update to authenticated using (private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''reader'',''technician'',''customer_service'',''cashier''])) with check (private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''reader'',''technician'',''customer_service'',''cashier'']))',t||'_org_update',t);
  execute format('create policy %I on public.%I for delete to authenticated using (private.has_org_role(org_id,array[''owner'',''admin'',''manager'']))',t||'_org_delete',t);
 end loop;
end $$;

grant select,insert,update,delete on
 public.supply_zones,public.customer_contracts,public.service_requests,public.meter_service_events,
 public.billing_cycles,public.billing_cycle_invoices,public.cash_sessions,public.invoice_adjustments,
 public.document_records,public.notification_preferences,public.report_presets,public.maintenance_parts,public.outage_events
 to authenticated;

-- Secure read-only customer portal access. A customer can only see their own data.
drop policy if exists customers_portal_select on public.customers;
create policy customers_portal_select on public.customers for select to authenticated using(user_id=auth.uid());
drop policy if exists invoices_portal_select on public.invoices;
create policy invoices_portal_select on public.invoices for select to authenticated
using(exists(select 1 from public.customers c where c.id=invoices.customer_id and c.user_id=auth.uid()));
drop policy if exists invoice_items_portal_select on public.invoice_items;
create policy invoice_items_portal_select on public.invoice_items for select to authenticated
using(exists(select 1 from public.invoices i join public.customers c on c.id=i.customer_id where i.id=invoice_items.invoice_id and c.user_id=auth.uid()));
drop policy if exists payments_portal_select on public.payments;
create policy payments_portal_select on public.payments for select to authenticated
using(exists(select 1 from public.customers c where c.id=payments.customer_id and c.user_id=auth.uid()));
drop policy if exists readings_portal_select on public.meter_readings;
create policy readings_portal_select on public.meter_readings for select to authenticated
using(exists(select 1 from public.customers c where c.id=meter_readings.customer_id and c.user_id=auth.uid()));
drop policy if exists contracts_portal_select on public.customer_contracts;
create policy contracts_portal_select on public.customer_contracts for select to authenticated
using(exists(select 1 from public.customers c where c.id=customer_contracts.customer_id and c.user_id=auth.uid()));
drop policy if exists requests_portal_select on public.service_requests;
create policy requests_portal_select on public.service_requests for select to authenticated
using(exists(select 1 from public.customers c where c.id=service_requests.customer_id and c.user_id=auth.uid()));
drop policy if exists requests_portal_insert on public.service_requests;
create policy requests_portal_insert on public.service_requests for insert to authenticated
with check(exists(select 1 from public.customers c where c.id=service_requests.customer_id and c.org_id=service_requests.org_id and c.user_id=auth.uid()));

-- Link a customer to an existing authenticated account by email; no arbitrary user_id writes.
create or replace function public.link_customer_account(p_customer_id uuid,p_email text)
returns void language plpgsql security definer set search_path=''
as $$
declare v_org uuid; v_user uuid;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select org_id into v_org from public.customers where id=p_customer_id;
 if v_org is null or not private.has_org_role(v_org,array['owner','admin']) then raise exception 'Sem permissão para associar contas.'; end if;
 select id into v_user from auth.users where lower(email)=lower(trim(p_email)) and email_confirmed_at is not null;
 if v_user is null then raise exception 'Não existe uma conta confirmada com esse email.'; end if;
 update public.customers set user_id=v_user,updated_at=now() where id=p_customer_id and org_id=v_org;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_org,auth.uid(),'customer.portal_linked','customers',p_customer_id,jsonb_build_object('email',lower(trim(p_email))));
end;
$$;
revoke all on function public.link_customer_account(uuid,text) from public;
grant execute on function public.link_customer_account(uuid,text) to authenticated;

-- Create a monthly billing batch from invoices already issued during that period.
-- Meter readings already issue invoices atomically, so this groups them rather than duplicating charges.
create or replace function public.create_billing_cycle(p_org_id uuid,p_period_start date,p_period_end date,p_issue_date date,p_due_date date)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid; v_code text;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager','finance']) then raise exception 'Sem permissão para processar facturação.'; end if;
 if p_period_end<p_period_start or p_due_date<p_issue_date then raise exception 'Período ou vencimento inválido.'; end if;
 v_code:='CIC-'||to_char(p_period_start,'YYYYMM')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
 insert into public.billing_cycles(org_id,cycle_code,period_start,period_end,issue_date,due_date,status,created_by)
 values(p_org_id,v_code,p_period_start,p_period_end,p_issue_date,p_due_date,'draft',auth.uid()) returning id into v_id;
 insert into public.billing_cycle_invoices(org_id,cycle_id,invoice_id)
 select p_org_id,v_id,i.id from public.invoices i
 where i.org_id=p_org_id and i.issue_date between p_period_start and p_period_end
 and i.status<>'void' and not exists(select 1 from public.billing_cycle_invoices x where x.invoice_id=i.id);
 update public.billing_cycles c set invoices_count=(select count(*) from public.billing_cycle_invoices x where x.cycle_id=v_id),
 total_amount=coalesce((select sum(i.total_amount) from public.billing_cycle_invoices x join public.invoices i on i.id=x.invoice_id where x.cycle_id=v_id),0),
 status='issued' where c.id=v_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(p_org_id,auth.uid(),'billing.cycle_created','billing_cycles',v_id,jsonb_build_object('period_start',p_period_start,'period_end',p_period_end));
 return v_id;
end;
$$;
revoke all on function public.create_billing_cycle(uuid,date,date,date,date) from public;
grant execute on function public.create_billing_cycle(uuid,date,date,date,date) to authenticated;

create or replace function public.open_cash_session(p_org_id uuid,p_opening_balance numeric default 0,p_notes text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager','finance','cashier']) then raise exception 'Sem permissão para abrir caixa.'; end if;
 if coalesce(p_opening_balance,0)<0 then raise exception 'O fundo inicial não pode ser negativo.'; end if;
 insert into public.cash_sessions(org_id,opened_by,opening_balance,notes) values(p_org_id,auth.uid(),coalesce(p_opening_balance,0),p_notes) returning id into v_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(p_org_id,auth.uid(),'cash.session_opened','cash_sessions',v_id,jsonb_build_object('opening_balance',coalesce(p_opening_balance,0)));
 return v_id;
end;
$$;
revoke all on function public.open_cash_session(uuid,numeric,text) from public;
grant execute on function public.open_cash_session(uuid,numeric,text) to authenticated;

create or replace function public.close_cash_session(p_session_id uuid,p_counted_cash numeric,p_closing_notes text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_session public.cash_sessions%rowtype; v_expected numeric(14,2); v_diff numeric(14,2);
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_session from public.cash_sessions where id=p_session_id for update;
 if not found or v_session.status<>'open' then raise exception 'Caixa não está aberto.'; end if;
 if not private.has_org_role(v_session.org_id,array['owner','admin','manager','finance','cashier']) then raise exception 'Sem permissão para fechar caixa.'; end if;
 if p_counted_cash is null or p_counted_cash<0 then raise exception 'Valor contado inválido.'; end if;
 select v_session.opening_balance+coalesce(sum(p.amount),0) into v_expected
 from public.payments p where p.org_id=v_session.org_id and p.payment_method='cash' and p.status='confirmed'
 and p.paid_at>=v_session.opened_at and p.paid_at<=now();
 v_diff:=p_counted_cash-v_expected;
 update public.cash_sessions set closed_by=auth.uid(),closed_at=now(),expected_cash=v_expected,counted_cash=p_counted_cash,cash_difference=v_diff,status='closed',closing_notes=p_closing_notes where id=p_session_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_session.org_id,auth.uid(),'cash.session_closed','cash_sessions',p_session_id,jsonb_build_object('expected_cash',v_expected,'counted_cash',p_counted_cash,'difference',v_diff));
 return jsonb_build_object('expected_cash',v_expected,'counted_cash',p_counted_cash,'difference',v_diff);
end;
$$;
revoke all on function public.close_cash_session(uuid,numeric,text) from public;
grant execute on function public.close_cash_session(uuid,numeric,text) to authenticated;

create or replace function public.apply_invoice_adjustment(p_invoice_id uuid,p_adjustment_type text,p_amount numeric,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_invoice public.invoices%rowtype; v_id uuid; v_delta numeric(14,2); v_role_ok boolean;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_invoice from public.invoices where id=p_invoice_id for update;
 if not found then raise exception 'Factura não encontrada.'; end if;
 if not private.has_org_role(v_invoice.org_id,array['owner','admin','manager','finance']) then raise exception 'Sem permissão para ajustar facturas.'; end if;
 if p_adjustment_type not in ('credit','debit','discount','late_fee','writeoff') or p_amount is null or p_amount<=0 then raise exception 'Ajuste inválido.'; end if;
 if length(trim(coalesce(p_reason,'')))<4 then raise exception 'Indique um motivo para o ajuste.'; end if;
 v_delta:=case when p_adjustment_type in ('credit','discount','writeoff') then -p_amount else p_amount end;
 if v_invoice.balance_due+v_delta<0 then raise exception 'O ajuste não pode criar saldo negativo.'; end if;
 insert into public.invoice_adjustments(org_id,invoice_id,adjustment_type,amount,reason,created_by)
 values(v_invoice.org_id,p_invoice_id,p_adjustment_type,p_amount,trim(p_reason),auth.uid()) returning id into v_id;
 update public.invoices set balance_due=greatest(0,balance_due+v_delta),status=case when greatest(0,balance_due+v_delta)=0 then 'paid' when due_date<current_date then 'overdue' else 'partially_paid' end where id=p_invoice_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_invoice.org_id,auth.uid(),'invoice.adjusted','invoice_adjustments',v_id,jsonb_build_object('invoice_id',p_invoice_id,'type',p_adjustment_type,'amount',p_amount,'reason',trim(p_reason)));
 return v_id;
end;
$$;
revoke all on function public.apply_invoice_adjustment(uuid,text,numeric,text) from public;
grant execute on function public.apply_invoice_adjustment(uuid,text,numeric,text) to authenticated;

-- Private document storage; paths are prefixed with the organization UUID.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('aquagest-documents','aquagest-documents',false,20971520,
 array['application/pdf','image/jpeg','image/png','image/webp','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'])
on conflict(id) do nothing;
drop policy if exists aquagest_documents_read_org on storage.objects;
create policy aquagest_documents_read_org on storage.objects for select to authenticated
using(bucket_id='aquagest-documents' and private.has_org_role(private.try_uuid(split_part(name,'/',1)),null));
drop policy if exists aquagest_documents_upload_org on storage.objects;
create policy aquagest_documents_upload_org on storage.objects for insert to authenticated
with check(bucket_id='aquagest-documents' and private.has_org_role(private.try_uuid(split_part(name,'/',1)),array['owner','admin','manager','finance','technician','customer_service']));
drop policy if exists aquagest_documents_delete_org on storage.objects;
create policy aquagest_documents_delete_org on storage.objects for delete to authenticated
using(bucket_id='aquagest-documents' and private.has_org_role(private.try_uuid(split_part(name,'/',1)),array['owner','admin','manager']));

-- Auditable lifecycle operations. Store action metadata, never full personal payloads.
create or replace function private.audit_business_row()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_row jsonb; v_org uuid; v_id uuid;
begin
 v_row:=case when TG_OP='DELETE' then to_jsonb(OLD) else to_jsonb(NEW) end;
 v_org:=private.try_uuid(v_row->>'org_id');
 v_id:=private.try_uuid(v_row->>'id');
 if v_org is not null and v_id is not null and auth.uid() is not null then
  insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
  values(v_org,auth.uid(),lower(TG_TABLE_NAME)||'.'||lower(TG_OP),TG_TABLE_NAME,v_id,jsonb_build_object('operation',TG_OP));
 end if;
 if TG_OP='DELETE' then return OLD; else return NEW; end if;
end;
$$;
revoke all on function private.audit_business_row() from public;
do $$
declare t text;
begin
 foreach t in array array['customers','service_connections','meters','invoices','payments','assets','work_orders','customer_contracts','service_requests','billing_cycles','outage_events'] loop
  execute format('drop trigger if exists %I on public.%I',t||'_audit_business',t);
  execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.audit_business_row()',t||'_audit_business',t);
 end loop;
end $$;

