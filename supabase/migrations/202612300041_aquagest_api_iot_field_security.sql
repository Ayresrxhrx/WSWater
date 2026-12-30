-- AquaGest field consent, device ingestion and public API credentials.

-- Keep the stock-opening implementation private behind an invoker RPC.
alter function public.initialize_stock_location_balance(uuid,uuid,uuid) set schema private;
alter function private.initialize_stock_location_balance(uuid,uuid,uuid) rename to initialize_stock_location_balance_impl;
revoke all on function private.initialize_stock_location_balance_impl(uuid,uuid,uuid) from public,anon;
grant execute on function private.initialize_stock_location_balance_impl(uuid,uuid,uuid) to authenticated;
create or replace function public.initialize_stock_location_balance(p_org_id uuid,p_location_id uuid,p_item_id uuid)
returns numeric language sql security invoker set search_path=''
as $$ select private.initialize_stock_location_balance_impl(p_org_id,p_location_id,p_item_id); $$;
revoke all on function public.initialize_stock_location_balance(uuid,uuid,uuid) from public,anon;
grant execute on function public.initialize_stock_location_balance(uuid,uuid,uuid) to authenticated;

-- Consent-based field location updates: only during an assigned active work order.
create table if not exists public.staff_location_consents (
 org_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 enabled boolean not null default false,
 granted_at timestamptz,
 revoked_at timestamptz,
 updated_at timestamptz not null default now(),
 primary key(org_id,user_id)
);
create table if not exists public.staff_location_updates (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 work_order_id uuid not null references public.work_orders(id) on delete cascade,
 latitude double precision not null check(latitude between -90 and 90),
 longitude double precision not null check(longitude between -180 and 180),
 accuracy_m numeric(10,2) check(accuracy_m is null or accuracy_m>=0),
 recorded_at timestamptz not null default now()
);
alter table public.staff_location_consents enable row level security;
alter table public.staff_location_updates enable row level security;
drop policy if exists staff_location_consents_read on public.staff_location_consents;
create policy staff_location_consents_read on public.staff_location_consents for select to authenticated using(user_id=auth.uid() or private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists staff_location_consents_write_own on public.staff_location_consents;
create policy staff_location_consents_write_own on public.staff_location_consents for insert to authenticated with check(user_id=auth.uid() and private.has_org_role(org_id,array['owner','admin','manager','technician','reader']));
drop policy if exists staff_location_consents_update_own on public.staff_location_consents;
create policy staff_location_consents_update_own on public.staff_location_consents for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
grant select,insert,update on public.staff_location_consents to authenticated;
drop policy if exists staff_location_updates_read on public.staff_location_updates;
create policy staff_location_updates_read on public.staff_location_updates for select to authenticated using(user_id=auth.uid() or private.has_org_role(org_id,array['owner','admin','manager']));
grant select on public.staff_location_updates to authenticated;
revoke insert,update,delete on public.staff_location_updates from authenticated;

create or replace function private.record_staff_location_impl(p_org_id uuid,p_work_order_id uuid,p_latitude double precision,p_longitude double precision,p_accuracy_m numeric default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if p_latitude is null or p_latitude not between -90 and 90 or p_longitude is null or p_longitude not between -180 and 180 then raise exception 'Coordenadas GPS inválidas.'; end if;
 if not exists(select 1 from public.staff_location_consents c where c.org_id=p_org_id and c.user_id=auth.uid() and c.enabled) then raise exception 'A localização não está autorizada. Activa o consentimento primeiro.'; end if;
 if not exists(select 1 from public.work_orders w where w.id=p_work_order_id and w.org_id=p_org_id and w.assigned_to=auth.uid() and w.status='in_progress') then raise exception 'A localização só pode ser registada numa ordem atribuída e em curso.'; end if;
 insert into public.staff_location_updates(org_id,user_id,work_order_id,latitude,longitude,accuracy_m)
 values(p_org_id,auth.uid(),p_work_order_id,p_latitude,p_longitude,p_accuracy_m) returning id into v_id;
 return v_id;
end $$;
create or replace function public.record_staff_location(p_org_id uuid,p_work_order_id uuid,p_latitude double precision,p_longitude double precision,p_accuracy_m numeric default null)
returns uuid language sql security invoker set search_path=''
as $$ select private.record_staff_location_impl(p_org_id,p_work_order_id,p_latitude,p_longitude,p_accuracy_m); $$;
revoke all on function public.record_staff_location(uuid,uuid,double precision,double precision,numeric) from public,anon;
grant execute on function private.record_staff_location_impl(uuid,uuid,double precision,double precision,numeric) to authenticated;
grant execute on function public.record_staff_location(uuid,uuid,double precision,double precision,numeric) to authenticated;

-- Credentials for telemetry devices and API clients never appear in public tables.
create table if not exists private.iot_device_credentials (
 device_id uuid primary key references public.iot_devices(id) on delete cascade,
 org_id uuid not null references public.organizations(id) on delete cascade,
 token_hash text not null unique,
 created_at timestamptz not null default now(),
 rotated_at timestamptz not null default now()
);
revoke all on private.iot_device_credentials from public,anon,authenticated;

create or replace function private.rotate_iot_device_token_impl(p_device_id uuid)
returns text language plpgsql security definer set search_path=''
as $$
declare v_org uuid; v_token text; v_hash text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select org_id into v_org from public.iot_devices where id=p_device_id;
 if v_org is null or not private.has_org_role(v_org,array['owner','admin','manager']) then raise exception 'Dispositivo não encontrado ou sem permissão.'; end if;
 v_token:='aqiot_'||encode(gen_random_bytes(32),'hex');
 v_hash:=encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex');
 insert into private.iot_device_credentials(device_id,org_id,token_hash)
 values(p_device_id,v_org,v_hash)
 on conflict(device_id) do update set org_id=excluded.org_id,token_hash=excluded.token_hash,rotated_at=now();
 update public.iot_devices set status='registered',last_seen_at=null where id=p_device_id and org_id=v_org;
 return v_token;
end $$;
create or replace function public.rotate_iot_device_token(p_device_id uuid)
returns text language sql security invoker set search_path=''
as $$ select private.rotate_iot_device_token_impl(p_device_id); $$;
revoke all on function public.rotate_iot_device_token(uuid) from public,anon;
grant execute on function private.rotate_iot_device_token_impl(uuid) to authenticated;
grant execute on function public.rotate_iot_device_token(uuid) to authenticated;

create or replace function private.ingest_iot_telemetry_impl(
 p_org_id uuid,p_device_code text,p_token_hash text,p_metric_key text,p_numeric_value numeric,
 p_unit text default null,p_payload jsonb default '{}'::jsonb,p_recorded_at timestamptz default now()
) returns bigint language plpgsql security definer set search_path=''
as $$
declare v_device public.iot_devices%rowtype; v_id bigint; v_time timestamptz:=coalesce(p_recorded_at,now());
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Apenas o serviço de ingestão pode registar telemetria.'; end if;
 if length(trim(coalesce(p_metric_key,'')))=0 or length(p_metric_key)>100 then raise exception 'Métrica inválida.'; end if;
 select d.* into v_device
 from public.iot_devices d join private.iot_device_credentials c on c.device_id=d.id
 where d.org_id=p_org_id and d.device_code=p_device_code and c.token_hash=p_token_hash and d.status in ('registered','active')
 for update of d;
 if not found then raise exception 'Credenciais do dispositivo inválidas.'; end if;
 insert into public.iot_telemetry(org_id,device_id,metric_key,numeric_value,unit,recorded_at,payload)
 values(p_org_id,v_device.id,p_metric_key,p_numeric_value,p_unit,v_time,coalesce(p_payload,'{}'::jsonb))
 returning id into v_id;
 update public.iot_devices set status='active',last_seen_at=v_time where id=v_device.id;
 if v_device.asset_id is not null and p_numeric_value is not null then
  if p_metric_key='pressure_bar' then
   insert into public.pressure_readings(org_id,asset_id,pressure_bar,measured_at,source,notes)
   values(p_org_id,v_device.asset_id,greatest(0,p_numeric_value),v_time,'iot','Leitura IoT: '||v_device.device_code);
  elsif p_metric_key='flow_rate_m3h' then
   insert into public.water_flow_readings(org_id,asset_id,flow_direction,flow_rate_m3h,measured_at,source,notes)
   values(p_org_id,v_device.asset_id,'distribution',greatest(0,p_numeric_value),v_time,'iot','Leitura IoT: '||v_device.device_code);
  elsif p_metric_key='reservoir_level_m' then
   insert into public.reservoir_readings(org_id,asset_id,level_m,measured_at,source)
   values(p_org_id,v_device.asset_id,greatest(0,p_numeric_value),v_time,'iot');
  end if;
 end if;
 return v_id;
end $$;
create or replace function public.ingest_iot_telemetry(
 p_org_id uuid,p_device_code text,p_token_hash text,p_metric_key text,p_numeric_value numeric,
 p_unit text default null,p_payload jsonb default '{}'::jsonb,p_recorded_at timestamptz default now()
) returns bigint language sql security invoker set search_path=''
as $$ select private.ingest_iot_telemetry_impl(p_org_id,p_device_code,p_token_hash,p_metric_key,p_numeric_value,p_unit,p_payload,p_recorded_at); $$;
revoke all on function public.ingest_iot_telemetry(uuid,text,text,text,numeric,text,jsonb,timestamptz) from public,anon,authenticated;
grant execute on function private.ingest_iot_telemetry_impl(uuid,text,text,text,numeric,text,jsonb,timestamptz) to service_role;
grant execute on function public.ingest_iot_telemetry(uuid,text,text,text,numeric,text,jsonb,timestamptz) to service_role;

-- Customer API keys: token is returned only once, while only its SHA-256 digest is retained.
create or replace function private.create_api_client_impl(p_org_id uuid,p_client_name text,p_scopes text[],p_expires_at timestamptz default null)
returns table(client_id uuid,client_token text)
language plpgsql security definer set search_path=''
as $$
declare v_token text; v_id uuid; v_scopes text[];
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para criar chaves API.'; end if;
 if length(trim(coalesce(p_client_name,'')))<3 then raise exception 'Indica um nome com pelo menos 3 caracteres.'; end if;
 v_scopes:=coalesce(p_scopes,'{}'::text[]);
 if cardinality(v_scopes)=0 or exists(select 1 from unnest(v_scopes) x where x not in ('customers:read','meters:read','readings:read','invoices:read','payments:read','assets:read','work_orders:read','water:read')) then raise exception 'Scopes API inválidos.'; end if;
 if p_expires_at is not null and p_expires_at<=now() then raise exception 'A validade deve estar no futuro.'; end if;
 v_token:='aqg_'||encode(gen_random_bytes(32),'hex');
 insert into private.api_clients(org_id,client_name,token_hash,scopes,expires_at,created_by)
 values(p_org_id,trim(p_client_name),encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex'),v_scopes,p_expires_at,auth.uid())
 returning id into v_id;
 client_id:=v_id;client_token:=v_token;return next;
end $$;
create or replace function public.create_api_client(p_org_id uuid,p_client_name text,p_scopes text[],p_expires_at timestamptz default null)
returns table(client_id uuid,client_token text)
language sql security invoker set search_path=''
as $$ select * from private.create_api_client_impl(p_org_id,p_client_name,p_scopes,p_expires_at); $$;
revoke all on function public.create_api_client(uuid,text,text[],timestamptz) from public,anon;
grant execute on function private.create_api_client_impl(uuid,text,text[],timestamptz) to authenticated;
grant execute on function public.create_api_client(uuid,text,text[],timestamptz) to authenticated;

create or replace function private.list_api_clients_impl(p_org_id uuid)
returns table(id uuid,client_name text,scopes text[],is_active boolean,expires_at timestamptz,last_used_at timestamptz,created_at timestamptz)
language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para listar chaves API.'; end if;
 return query select a.id,a.client_name,a.scopes,a.is_active,a.expires_at,a.last_used_at,a.created_at from private.api_clients a where a.org_id=p_org_id order by a.created_at desc;
end $$;
create or replace function public.list_api_clients(p_org_id uuid)
returns table(id uuid,client_name text,scopes text[],is_active boolean,expires_at timestamptz,last_used_at timestamptz,created_at timestamptz)
language sql security invoker set search_path=''
as $$ select * from private.list_api_clients_impl(p_org_id); $$;
revoke all on function public.list_api_clients(uuid) from public,anon;
grant execute on function private.list_api_clients_impl(uuid) to authenticated;
grant execute on function public.list_api_clients(uuid) to authenticated;

create or replace function private.set_api_client_active_impl(p_org_id uuid,p_client_id uuid,p_active boolean)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para gerir chaves API.'; end if;
 update private.api_clients set is_active=coalesce(p_active,false) where id=p_client_id and org_id=p_org_id;
 if not found then raise exception 'Chave API não encontrada.'; end if;
end $$;
create or replace function public.set_api_client_active(p_org_id uuid,p_client_id uuid,p_active boolean)
returns void language sql security invoker set search_path=''
as $$ select private.set_api_client_active_impl(p_org_id,p_client_id,p_active); $$;
revoke all on function public.set_api_client_active(uuid,uuid,boolean) from public,anon;
grant execute on function private.set_api_client_active_impl(uuid,uuid,boolean) to authenticated;
grant execute on function public.set_api_client_active(uuid,uuid,boolean) to authenticated;

create or replace function private.verify_api_client_impl(p_token_hash text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_client private.api_clients%rowtype;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Apenas o gateway pode validar chaves API.'; end if;
 select * into v_client from private.api_clients where token_hash=p_token_hash and is_active and (expires_at is null or expires_at>now()) for update;
 if not found then return null; end if;
 update private.api_clients set last_used_at=now() where id=v_client.id;
 return jsonb_build_object('org_id',v_client.org_id,'client_id',v_client.id,'scopes',v_client.scopes);
end $$;
create or replace function public.verify_api_client(p_token_hash text)
returns jsonb language sql security invoker set search_path=''
as $$ select private.verify_api_client_impl(p_token_hash); $$;
revoke all on function public.verify_api_client(text) from public,anon,authenticated;
grant execute on function private.verify_api_client_impl(text) to service_role;
grant execute on function public.verify_api_client(text) to service_role;

create index if not exists idx_staff_location_updates_org_user_date on public.staff_location_updates(org_id,user_id,recorded_at desc);
create index if not exists idx_staff_location_updates_work_order on public.staff_location_updates(org_id,work_order_id,recorded_at desc);
