-- Human-readable profiles for organization staff and audit actors.
alter table public.profiles add column if not exists email text;

create or replace function private.sync_auth_user_profile()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  insert into public.profiles(id,full_name,email,updated_at)
  values(new.id,
    coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''),nullif(trim(new.raw_user_meta_data->>'name'),'')),
    new.email,now())
  on conflict(id) do update set
    full_name=coalesce(nullif(trim(excluded.full_name),''),public.profiles.full_name),
    email=excluded.email,updated_at=now();
  return new;
end $$;
drop trigger if exists on_auth_user_profile_sync on auth.users;
create trigger on_auth_user_profile_sync
after insert or update of email,raw_user_meta_data on auth.users
for each row execute function private.sync_auth_user_profile();

insert into public.profiles(id,full_name,email)
select id,coalesce(nullif(trim(raw_user_meta_data->>'full_name'),''),nullif(trim(raw_user_meta_data->>'name'),'')),email
from auth.users
on conflict(id) do update set
 full_name=coalesce(nullif(trim(excluded.full_name),''),public.profiles.full_name),
 email=excluded.email,updated_at=now();

alter table public.organization_members drop constraint if exists organization_members_user_id_profiles_fkey;
alter table public.organization_members add constraint organization_members_user_id_profiles_fkey
 foreign key(user_id) references public.profiles(id) on delete cascade;
alter table public.audit_log drop constraint if exists audit_log_actor_profile_fkey;
alter table public.audit_log add constraint audit_log_actor_profile_fkey
 foreign key(actor_id) references public.profiles(id) on delete set null;

-- Serialise default-location changes per organisation to avoid unique-index conflicts.
create or replace function private.enforce_single_default_stock_location()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 if new.is_default then
  perform 1 from public.organizations where id=new.org_id for update;
  update public.stock_locations set is_default=false
   where org_id=new.org_id and is_default=true and (tg_op='INSERT' or id<>new.id);
 end if;
 return new;
end $$;
drop trigger if exists trg_stock_locations_single_default on public.stock_locations;
create trigger trg_stock_locations_single_default
before insert or update of is_default,org_id on public.stock_locations
for each row execute function private.enforce_single_default_stock_location();

-- pgcrypto is installed in the extensions schema; the hardened functions have an empty search_path.
create or replace function private.rotate_iot_device_token_impl(p_device_id uuid)
returns text language plpgsql security definer set search_path=''
as $$
declare v_org uuid; v_token text; v_hash text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select org_id into v_org from public.iot_devices where id=p_device_id;
 if v_org is null or not private.has_org_role(v_org,array['owner','admin','manager']) then raise exception 'Dispositivo não encontrado ou sem permissão.'; end if;
 v_token:='aqiot_'||encode(extensions.gen_random_bytes(32),'hex');
 v_hash:=encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex');
 insert into private.iot_device_credentials(device_id,org_id,token_hash)
 values(p_device_id,v_org,v_hash)
 on conflict(device_id) do update set org_id=excluded.org_id,token_hash=excluded.token_hash,rotated_at=now();
 update public.iot_devices set status='registered',last_seen_at=null where id=p_device_id and org_id=v_org;
 return v_token;
end $$;

create or replace function private.create_api_client_impl(
 p_org_id uuid,p_client_name text,p_scopes text[],p_expires_at timestamptz default null
)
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
 v_token:='aqg_'||encode(extensions.gen_random_bytes(32),'hex');
 insert into private.api_clients(org_id,client_name,token_hash,scopes,expires_at,created_by)
 values(p_org_id,trim(p_client_name),encode(extensions.digest(convert_to(v_token,'UTF8'),'sha256'),'hex'),v_scopes,p_expires_at,auth.uid())
 returning id into v_id;
 client_id:=v_id;client_token:=v_token;return next;
end $$;

notify pgrst,'reload schema';
