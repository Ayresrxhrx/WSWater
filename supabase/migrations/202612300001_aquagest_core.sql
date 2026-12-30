create extension if not exists pgcrypto;
create schema if not exists private;

create table if not exists public.organizations (
 id uuid primary key default gen_random_uuid(), name text not null check(length(trim(name))>=2),
 slug text not null unique, currency_code text not null default 'MZN', locale text not null default 'pt-MZ',
 timezone text not null default 'Africa/Maputo', created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade, full_name text, phone text, avatar_url text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.organization_members (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null default 'reader' check(role in ('owner','admin','manager','finance','reader','technician','customer_service','cashier')),
 created_at timestamptz not null default now(), unique(org_id,user_id)
);
create table if not exists public.tariffs (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 name text not null, customer_category text not null default 'domestic' check(customer_category in ('domestic','commercial','industrial','institutional','public')),
 price_per_m3 numeric(14,4) not null check(price_per_m3>=0), fixed_fee numeric(14,2) not null default 0 check(fixed_fee>=0),
 tax_rate numeric(7,4) not null default 0 check(tax_rate between 0 and 100), active boolean not null default true,
 valid_from date not null default current_date, valid_to date, created_at timestamptz not null default now(),
 check(valid_to is null or valid_to>=valid_from)
);
create table if not exists public.tariff_tiers (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 tariff_id uuid not null references public.tariffs(id) on delete cascade, range_from numeric(14,3) not null check(range_from>=0),
 range_to numeric(14,3), price_per_m3 numeric(14,4) not null check(price_per_m3>=0),
 check(range_to is null or range_to>range_from), unique(tariff_id,range_from)
);
create table if not exists public.customers (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 customer_code text not null default ('CLI-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
 full_name text not null, phone text, email text, tax_number text,
 customer_type text not null default 'domestic' check(customer_type in ('domestic','commercial','industrial','institutional','public')),
 address text, locality text, latitude double precision, longitude double precision, tariff_id uuid references public.tariffs(id) on delete set null,
 user_id uuid references auth.users(id) on delete set null,
 status text not null default 'active' check(status in ('active','inactive','suspended')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(org_id,customer_code), check(latitude is null or latitude between -90 and 90), check(longitude is null or longitude between -180 and 180)
);
create table if not exists public.service_connections (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete restrict,
 connection_code text not null default ('LIG-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
 connection_type text not null default 'domestic', address text, latitude double precision, longitude double precision,
 pipe_diameter_mm numeric(8,2), installed_at date, status text not null default 'active' check(status in ('active','suspended','disconnected','pending')),
 created_at timestamptz not null default now(), unique(org_id,connection_code)
);
create table if not exists public.meters (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete restrict, connection_id uuid references public.service_connections(id) on delete set null,
 meter_number text not null default ('CNT-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
 serial_number text, brand text, model text, initial_reading numeric(14,3) not null default 0 check(initial_reading>=0),
 installed_at date, latitude double precision, longitude double precision,
 status text not null default 'active' check(status in ('active','faulty','removed','replaced','inactive')),
 created_at timestamptz not null default now(), unique(org_id,meter_number)
);
create table if not exists public.meter_reading_assignments (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 meter_id uuid not null references public.meters(id) on delete cascade, reader_user_id uuid not null references auth.users(id) on delete cascade,
 scheduled_for date not null default current_date, status text not null default 'assigned' check(status in ('assigned','in_progress','completed','not_accessible','cancelled')),
 created_at timestamptz not null default now(), unique(meter_id,reader_user_id,scheduled_for)
);
create table if not exists public.meter_readings (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 meter_id uuid not null references public.meters(id) on delete restrict, customer_id uuid not null references public.customers(id) on delete restrict,
 previous_reading numeric(14,3) not null, current_reading numeric(14,3) not null check(current_reading>=0),
 consumption_m3 numeric(14,3) not null check(consumption_m3>=0), read_at timestamptz not null default now(),
 photo_path text, latitude double precision, longitude double precision, notes text,
 status text not null default 'submitted' check(status in ('submitted','approved','rejected','exception')),
 created_by uuid not null references auth.users(id), created_at timestamptz not null default now(),
 check(current_reading>=previous_reading)
);
create table if not exists public.invoices (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete restrict, reading_id uuid references public.meter_readings(id) on delete set null,
 invoice_number text not null default ('FAT-'||to_char(now(),'YYYYMM')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8))),
 issue_date date not null default current_date, due_date date not null default(current_date+15),
 period_start date, period_end date, consumption_m3 numeric(14,3) not null default 0,
 subtotal numeric(14,2) not null default 0, tax_amount numeric(14,2) not null default 0,
 total_amount numeric(14,2) not null default 0, balance_due numeric(14,2) not null default 0,
 currency_code text not null default 'MZN', status text not null default 'draft' check(status in ('draft','issued','partially_paid','paid','overdue','void')),
 tariff_snapshot jsonb not null default '{}'::jsonb, created_at timestamptz not null default now(),
 unique(org_id,invoice_number), check(total_amount>=0 and balance_due>=0)
);
create table if not exists public.invoice_items (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 invoice_id uuid not null references public.invoices(id) on delete cascade, description text not null,
 quantity numeric(14,3) not null default 1, unit_price numeric(14,4) not null default 0, line_total numeric(14,2) not null default 0
);
create table if not exists public.payments (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete restrict, invoice_id uuid references public.invoices(id) on delete restrict,
 amount numeric(14,2) not null check(amount>0), payment_method text not null check(payment_method in ('cash','bank_transfer','card','mpesa','emola','mkesh','other')),
 reference text, paid_at timestamptz not null default now(), status text not null default 'confirmed' check(status in ('pending','confirmed','reversed')),
 received_by uuid references auth.users(id), created_at timestamptz not null default now()
);
create table if not exists public.notifications (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid references public.customers(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade,
 channel text not null check(channel in ('in_app','sms')), title text not null, body text not null, phone_number text,
 status text not null default 'queued' check(status in ('queued','sent','delivered','failed','read')),
 provider_reference text, error_message text, created_at timestamptz not null default now(), sent_at timestamptz, delivered_at timestamptz, read_at timestamptz
);
create table if not exists public.notification_devices (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade, endpoint text not null, p256dh text not null, auth_key text not null,
 created_at timestamptz not null default now(), unique(user_id,endpoint)
);
create table if not exists public.assets (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 name text not null, asset_type text not null check(asset_type in ('reservoir','borehole','pump','treatment_plant','valve','pipe','hydrant','distribution_point','other')),
 status text not null default 'active', location_description text, latitude double precision, longitude double precision,
 capacity_m3 numeric(14,3), attributes jsonb not null default '{}'::jsonb, created_at timestamptz not null default now()
);
create table if not exists public.work_orders (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 code text not null default ('OS-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
 title text not null, description text, priority text not null default 'normal' check(priority in ('low','normal','high','urgent')),
 status text not null default 'open' check(status in ('open','assigned','in_progress','completed','cancelled')),
 asset_id uuid references public.assets(id) on delete set null, assigned_to uuid references auth.users(id),
 latitude double precision, longitude double precision, due_at timestamptz, completed_at timestamptz, created_at timestamptz not null default now(), unique(org_id,code)
);
create table if not exists public.reservoir_readings (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 asset_id uuid not null references public.assets(id) on delete cascade, level_m numeric(12,3) not null, volume_m3 numeric(14,3),
 measured_at timestamptz not null default now(), source text not null default 'manual'
);
create table if not exists public.water_quality_samples (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 asset_id uuid references public.assets(id) on delete set null, sample_code text not null, sampled_at timestamptz not null default now(),
 ph numeric(6,3), turbidity_ntu numeric(10,3), residual_chlorine numeric(10,3), temperature_c numeric(8,3),
 results jsonb not null default '{}'::jsonb, status text not null default 'pending'
);
create table if not exists public.inventory_items (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 sku text not null, name text not null, category text, unit text not null default 'un', quantity numeric(14,3) not null default 0,
 minimum_quantity numeric(14,3) not null default 0, unit_cost numeric(14,2) not null default 0, created_at timestamptz not null default now(), unique(org_id,sku)
);
create table if not exists public.inventory_movements (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 item_id uuid not null references public.inventory_items(id) on delete restrict,
 movement_type text not null check(movement_type in ('in','out','adjustment')), quantity numeric(14,3) not null check(quantity>0),
 reference text, notes text, created_by uuid references auth.users(id), created_at timestamptz not null default now()
);
create table if not exists public.complaints (
 id uuid primary key default gen_random_uuid(), org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid references public.customers(id) on delete set null, protocol text not null default ('REC-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
 category text not null, description text not null, status text not null default 'open' check(status in ('open','assigned','in_progress','resolved','closed')),
 priority text not null default 'normal', created_at timestamptz not null default now(), unique(org_id,protocol)
);
create table if not exists public.audit_log (
 id bigint generated always as identity primary key, org_id uuid not null references public.organizations(id) on delete cascade,
 actor_id uuid references auth.users(id), action text not null, entity_table text not null, entity_id uuid,
 details jsonb not null default '{}'::jsonb, created_at timestamptz not null default now()
);

create index if not exists customers_org_name_idx on public.customers(org_id,full_name);
create index if not exists meters_org_customer_idx on public.meters(org_id,customer_id);
create index if not exists readings_meter_date_idx on public.meter_readings(meter_id,read_at desc);
create index if not exists invoices_org_due_idx on public.invoices(org_id,due_date,status);
create index if not exists payments_org_date_idx on public.payments(org_id,paid_at desc);

create or replace function private.has_org_role(p_org_id uuid,p_roles text[] default null)
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from public.organization_members m where m.org_id=p_org_id and m.user_id=auth.uid() and (p_roles is null or m.role=any(p_roles))); $$;
revoke all on function private.has_org_role(uuid,text[]) from public;
grant usage on schema private to authenticated;
grant execute on function private.has_org_role(uuid,text[]) to authenticated;

create or replace function public.create_organization_for_current_user(p_name text)
returns uuid language plpgsql security definer set search_path=''
as $$ declare v_id uuid; v_slug text; begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if length(trim(coalesce(p_name,'')))<2 then raise exception 'Indica o nome da organização.'; end if;
 v_slug:=lower(regexp_replace(trim(p_name),'[^a-zA-Z0-9]+','-','g'))||'-'||substr(replace(gen_random_uuid()::text,'-',''),1,6);
 insert into public.organizations(name,slug) values(trim(p_name),v_slug) returning id into v_id;
 insert into public.organization_members(org_id,user_id,role) values(v_id,auth.uid(),'owner');
 insert into public.profiles(id,full_name) values(auth.uid(),coalesce(auth.jwt()->'user_metadata'->>'full_name','')) on conflict(id) do update set full_name=excluded.full_name;
 return v_id;
end; $$;
revoke all on function public.create_organization_for_current_user(text) from public;
grant execute on function public.create_organization_for_current_user(text) to authenticated;

create or replace function public.register_meter_reading(p_meter_id uuid,p_current_reading numeric,p_read_at timestamptz default now(),p_photo_path text default null,p_latitude double precision default null,p_longitude double precision default null,p_notes text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$ declare
 v_meter public.meters%rowtype; v_customer public.customers%rowtype; v_tariff public.tariffs%rowtype;
 v_prev numeric(14,3); v_usage numeric(14,3); v_sub numeric(14,2); v_tax numeric(14,2); v_total numeric(14,2);
 v_reading uuid; v_invoice uuid; v_role text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_meter from public.meters where id=p_meter_id for update;
 if not found then raise exception 'Contador não encontrado.'; end if;
 select role into v_role from public.organization_members where org_id=v_meter.org_id and user_id=auth.uid();
 if v_role is null or v_role not in ('owner','admin','manager','reader') then raise exception 'Sem permissão para registar leituras.'; end if;
 if v_meter.status<>'active' then raise exception 'O contador não está activo.'; end if;
 select current_reading into v_prev from public.meter_readings where meter_id=p_meter_id and status<>'rejected' order by read_at desc,created_at desc limit 1;
 if v_prev is null then v_prev:=v_meter.initial_reading; end if;
 if p_current_reading is null or p_current_reading<v_prev then raise exception 'A leitura actual não pode ser inferior à anterior (%).',v_prev; end if;
 v_usage:=p_current_reading-v_prev;
 select * into v_customer from public.customers where id=v_meter.customer_id;
 if v_customer.tariff_id is null then raise exception 'Associe um tarifário ao cliente antes de registar a leitura.'; end if;
 select * into v_tariff from public.tariffs where id=v_customer.tariff_id and org_id=v_meter.org_id and active and valid_from<=coalesce(p_read_at::date,current_date) and (valid_to is null or valid_to>=coalesce(p_read_at::date,current_date));
 if not found then raise exception 'Não existe tarifário activo e válido para este cliente.'; end if;
 if exists(select 1 from public.tariff_tiers where tariff_id=v_tariff.id) then
  select coalesce(sum(greatest(0,least(v_usage,coalesce(range_to,v_usage))-range_from)*price_per_m3),0) into v_sub from public.tariff_tiers where tariff_id=v_tariff.id and v_usage>range_from;
 else v_sub:=v_usage*v_tariff.price_per_m3; end if;
 v_sub:=round(v_sub+v_tariff.fixed_fee,2); v_tax:=round(v_sub*v_tariff.tax_rate/100,2); v_total:=v_sub+v_tax;
 insert into public.meter_readings(org_id,meter_id,customer_id,previous_reading,current_reading,consumption_m3,read_at,photo_path,latitude,longitude,notes,status,created_by)
 values(v_meter.org_id,v_meter.id,v_customer.id,v_prev,p_current_reading,v_usage,coalesce(p_read_at,now()),p_photo_path,p_latitude,p_longitude,p_notes,'submitted',auth.uid()) returning id into v_reading;
 insert into public.invoices(org_id,customer_id,reading_id,issue_date,due_date,consumption_m3,subtotal,tax_amount,total_amount,balance_due,currency_code,status,tariff_snapshot)
 values(v_meter.org_id,v_customer.id,v_reading,coalesce(p_read_at::date,current_date),coalesce(p_read_at::date,current_date)+15,v_usage,v_sub,v_tax,v_total,v_total,'MZN','issued',
 jsonb_build_object('tariff_id',v_tariff.id,'tariff_name',v_tariff.name,'price_per_m3',v_tariff.price_per_m3,'fixed_fee',v_tariff.fixed_fee,'tax_rate',v_tariff.tax_rate,'calculated_at',now())) returning id into v_invoice;
 insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total) values(v_meter.org_id,v_invoice,'Consumo de água',v_usage,v_tariff.price_per_m3,round(v_usage*v_tariff.price_per_m3,2));
 if v_tariff.fixed_fee>0 then insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total) values(v_meter.org_id,v_invoice,'Taxa fixa',1,v_tariff.fixed_fee,v_tariff.fixed_fee); end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details) values(v_meter.org_id,auth.uid(),'meter_reading.registered','meter_readings',v_reading,jsonb_build_object('meter_id',p_meter_id,'consumption_m3',v_usage,'invoice_id',v_invoice,'invoice_total',v_total));
 if v_customer.user_id is not null then
  insert into public.notifications(org_id,customer_id,user_id,channel,title,body) values(v_meter.org_id,v_customer.id,v_customer.user_id,'in_app','Leitura registada','Consumo registado: '||v_usage||' m³. Valor calculado: '||v_total||' MT.');
 end if;
 if v_customer.phone is not null and length(trim(v_customer.phone))>0 then
  insert into public.notifications(org_id,customer_id,channel,title,body,phone_number) values(v_meter.org_id,v_customer.id,'sms','Leitura e consumo','Consumo: '||v_usage||' m³. Valor calculado: '||v_total||' MT.',v_customer.phone);
 end if;
 return jsonb_build_object('reading_id',v_reading,'invoice_id',v_invoice,'previous_reading',v_prev,'current_reading',p_current_reading,'consumption_m3',v_usage,'subtotal',v_sub,'tax_amount',v_tax,'invoice_total',v_total);
end; $$;
revoke all on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) from public;
grant execute on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) to authenticated;

create or replace function public.record_payment(p_customer_id uuid,p_invoice_id uuid,p_amount numeric,p_payment_method text,p_reference text default null)
returns uuid language plpgsql security definer set search_path=''
as $$ declare v_org uuid; v_invoice public.invoices%rowtype; v_id uuid; v_role text; begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select org_id into v_org from public.customers where id=p_customer_id;
 if v_org is null then raise exception 'Cliente não encontrado.'; end if;
 select role into v_role from public.organization_members where org_id=v_org and user_id=auth.uid();
 if v_role is null or v_role not in ('owner','admin','manager','finance','cashier') then raise exception 'Sem permissão para registar pagamentos.'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'O valor deve ser positivo.'; end if;
 if p_invoice_id is not null then
  select * into v_invoice from public.invoices where id=p_invoice_id and customer_id=p_customer_id and org_id=v_org for update;
  if not found then raise exception 'Factura não encontrada.'; end if;
  if p_amount>v_invoice.balance_due then raise exception 'O pagamento excede o saldo da factura.'; end if;
 end if;
 insert into public.payments(org_id,customer_id,invoice_id,amount,payment_method,reference,received_by) values(v_org,p_customer_id,p_invoice_id,p_amount,p_payment_method,p_reference,auth.uid()) returning id into v_id;
 if p_invoice_id is not null then update public.invoices set balance_due=balance_due-p_amount,status=case when balance_due-p_amount<=0 then 'paid' else 'partially_paid' end where id=p_invoice_id; end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details) values(v_org,auth.uid(),'payment.recorded','payments',v_id,jsonb_build_object('amount',p_amount,'invoice_id',p_invoice_id));
 return v_id;
end; $$;
revoke all on function public.record_payment(uuid,uuid,numeric,text,text) from public;
grant execute on function public.record_payment(uuid,uuid,numeric,text,text) to authenticated;

create or replace function private.try_uuid(v text) returns uuid language plpgsql immutable set search_path='' as $$ begin return v::uuid; exception when others then return null; end; $$;
revoke all on function private.try_uuid(text) from public;
grant execute on function private.try_uuid(text) to authenticated;

alter table public.organizations enable row level security;
alter table public.profiles enable row level security;
alter table public.organization_members enable row level security;
create policy profiles_select_self on public.profiles for select to authenticated using(id=auth.uid());
create policy profiles_insert_self on public.profiles for insert to authenticated with check(id=auth.uid());
create policy profiles_update_self on public.profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
create policy organizations_select_member on public.organizations for select to authenticated using(private.has_org_role(id,null));
create policy organization_members_select_self_or_admin on public.organization_members for select to authenticated using(user_id=auth.uid() or private.has_org_role(org_id,array['owner','admin']));

do $$ declare t text; begin
 foreach t in array array['tariffs','tariff_tiers','customers','service_connections','meters','meter_reading_assignments','meter_readings','invoices','invoice_items','payments','notifications','notification_devices','assets','work_orders','reservoir_readings','water_quality_samples','inventory_items','inventory_movements','complaints','audit_log'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('create policy %I on public.%I for select to authenticated using(private.has_org_role(org_id,null))',t||'_select_org',t);
  execute format('create policy %I on public.%I for insert to authenticated with check(private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''reader'',''technician'',''customer_service'',''cashier'']))',t||'_insert_org',t);
  execute format('create policy %I on public.%I for update to authenticated using(private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''reader'',''technician'',''customer_service'',''cashier''])) with check(private.has_org_role(org_id,array[''owner'',''admin'',''manager'',''finance'',''reader'',''technician'',''customer_service'',''cashier'']))',t||'_update_org',t);
  execute format('create policy %I on public.%I for delete to authenticated using(private.has_org_role(org_id,array[''owner'',''admin'',''manager'']))',t||'_delete_org',t);
 end loop;
end $$;

grant select,insert,update,delete on public.organizations,public.profiles,public.organization_members,public.tariffs,public.tariff_tiers,public.customers,public.service_connections,public.meters,public.meter_reading_assignments,public.meter_readings,public.invoices,public.invoice_items,public.payments,public.notifications,public.notification_devices,public.assets,public.work_orders,public.reservoir_readings,public.water_quality_samples,public.inventory_items,public.inventory_movements,public.complaints,public.audit_log to authenticated;
grant usage,select on all sequences in schema public to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('meter-reading-photos','meter-reading-photos',false,10485760,array['image/jpeg','image/png','image/webp']) on conflict(id) do nothing;
create policy meter_photos_read_org on storage.objects for select to authenticated
using(bucket_id='meter-reading-photos' and private.has_org_role(private.try_uuid(split_part(name,'/',1)),null));
create policy meter_photos_upload_org on storage.objects for insert to authenticated
with check(bucket_id='meter-reading-photos' and private.has_org_role(private.try_uuid(split_part(name,'/',1)),array['owner','admin','manager','reader']));
