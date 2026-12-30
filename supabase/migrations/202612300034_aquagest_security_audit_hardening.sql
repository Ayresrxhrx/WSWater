-- AquaGest security hardening and audit trail
-- Covers tenant-scoped business data, audit immutability and authenticated session events.

drop policy if exists audit_log_insert_member on public.audit_log;
drop policy if exists audit_log_delete_admin on public.audit_log;
drop policy if exists audit_log_select_org on public.audit_log;
drop policy if exists audit_log_select_security_team on public.audit_log;
create policy audit_log_select_security_team on public.audit_log for select to authenticated
using (private.has_org_role(org_id,array['owner','admin','manager']));

revoke all on table public.audit_log from anon;
revoke insert,update,delete,truncate,references,trigger on table public.audit_log from authenticated;
grant select on table public.audit_log to authenticated;
revoke update,delete,truncate,references,trigger on table public.audit_log from service_role;

create or replace function private.prevent_audit_log_mutation()
returns trigger language plpgsql security definer set search_path='' as $$
begin raise exception 'O registo de auditoria é imutável.' using errcode='42501'; end; $$;
revoke all on function private.prevent_audit_log_mutation() from public,anon,authenticated;
drop trigger if exists audit_log_immutable on public.audit_log;
create trigger audit_log_immutable before update or delete on public.audit_log
for each row execute function private.prevent_audit_log_mutation();

create or replace function private.audit_business_row()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 v_row jsonb; v_old jsonb; v_new jsonb; v_org uuid; v_id uuid; v_actor uuid:=auth.uid();
 v_changed text[]:=array[]::text[]; v_before jsonb:='{}'::jsonb; v_after jsonb:='{}'::jsonb; v_key jsonb; v_col record;
begin
 if TG_OP='DELETE' then v_row:=to_jsonb(OLD);v_old:=to_jsonb(OLD);v_new:=null;
 elsif TG_OP='UPDATE' then v_row:=to_jsonb(NEW);v_old:=to_jsonb(OLD);v_new:=to_jsonb(NEW);
 else v_row:=to_jsonb(NEW);v_old:=null;v_new:=to_jsonb(NEW); end if;
 if TG_TABLE_NAME='organizations' then v_org:=private.try_uuid(v_row->>'id'); else v_org:=private.try_uuid(v_row->>'org_id'); end if;
 v_id:=private.try_uuid(v_row->>'id');
 if v_org is null then if TG_OP='DELETE' then return OLD; else return NEW; end if; end if;
 if TG_OP in ('UPDATE','DELETE') then
  for v_col in select key,value from jsonb_each(coalesce(v_old,'{}'::jsonb)) loop
   if v_col.key !~* '(password|passwd|token|secret|auth|api.?key|private.?key|p256dh|email|phone|tax_number|nuit|address|latitude|longitude|endpoint|user_agent|metadata)' then
    if TG_OP='DELETE' or (v_new->v_col.key) is distinct from v_col.value then
     v_changed:=array_append(v_changed,v_col.key);v_before:=v_before||jsonb_build_object(v_col.key,v_col.value);
    end if;
   end if;
  end loop;
 end if;
 if TG_OP in ('INSERT','UPDATE') then
  for v_col in select key,value from jsonb_each(coalesce(v_new,'{}'::jsonb)) loop
   if v_col.key !~* '(password|passwd|token|secret|auth|api.?key|private.?key|p256dh|email|phone|tax_number|nuit|address|latitude|longitude|endpoint|user_agent|metadata)' then
    if TG_OP='INSERT' or (v_old->v_col.key) is distinct from v_col.value then
     if not (v_col.key=any(v_changed)) then v_changed:=array_append(v_changed,v_col.key); end if;
     v_after:=v_after||jsonb_build_object(v_col.key,v_col.value);
    end if;
   end if;
  end loop;
 end if;
 v_key:=case when v_id is not null then jsonb_build_object('id',v_id) else jsonb_build_object('org_id',v_org) end;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_org,v_actor,lower(TG_TABLE_NAME)||'.'||lower(TG_OP),TG_TABLE_NAME,v_id,
 jsonb_build_object('operation',TG_OP,'record_key',v_key,'changed_fields',to_jsonb(v_changed),'before',v_before,'after',v_after,'database_role',session_user));
 if TG_OP='DELETE' then return OLD; else return NEW; end if;
end; $$;
revoke all on function private.audit_business_row() from public,anon,authenticated;
do $$ declare r record; begin
 for r in select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
 join pg_attribute a on a.attrelid=c.oid and a.attname='org_id' and not a.attisdropped
 where n.nspname='public' and c.relkind='r' and c.relname<>'audit_log'
 loop
  execute format('drop trigger if exists %I on public.%I',r.relname||'_audit_business',r.relname);
  execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.audit_business_row()',r.relname||'_audit_business',r.relname);
 end loop;
end; $$;
drop trigger if exists organizations_audit_business on public.organizations;
create trigger organizations_audit_business after insert or update or delete on public.organizations
for each row execute function private.audit_business_row();

revoke execute on function public.record_payment(uuid,uuid,numeric,text,text) from anon,public;
revoke execute on function public.register_meter_reading(uuid,numeric,timestamp with time zone,text,double precision,double precision,text) from anon,public;
grant execute on function public.record_payment(uuid,uuid,numeric,text,text) to authenticated;
grant execute on function public.register_meter_reading(uuid,numeric,timestamp with time zone,text,double precision,double precision,text) to authenticated;

revoke insert,update,delete,truncate,references,trigger on table public.user_session_events from anon,authenticated;
drop policy if exists user_session_events_insert on public.user_session_events;
create or replace function private.record_user_session_event(p_org_id uuid,p_event_type text,p_device_label text default null,p_user_agent text default null,p_metadata jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;v_user uuid:=auth.uid();v_is_member boolean;v_is_customer boolean;
begin
 if v_user is null then raise exception 'Sessão inválida.' using errcode='42501'; end if;
 v_is_member:=private.has_org_role(p_org_id,null);
 select exists(select 1 from public.customers c where c.org_id=p_org_id and c.user_id=v_user) into v_is_customer;
 if not v_is_member and not v_is_customer then raise exception 'Sem acesso a esta organização.' using errcode='42501'; end if;
 if p_event_type not in ('app_open','login_success','logout','session_refreshed') then raise exception 'Tipo de evento inválido.' using errcode='22023'; end if;
 if p_metadata is not null and jsonb_typeof(p_metadata)<>'object' then raise exception 'Metadados inválidos.' using errcode='22023'; end if;
 insert into public.user_session_events(org_id,user_id,event_type,device_label,user_agent,metadata)
 values(p_org_id,v_user,p_event_type,left(regexp_replace(coalesce(p_device_label,''),'[[:cntrl:]]','','g'),160),left(regexp_replace(coalesce(p_user_agent,''),'[[:cntrl:]]','','g'),500),coalesce(p_metadata,'{}'::jsonb)-'password'-'token'-'secret'-'authorization')
 returning id into v_id;return v_id;
end; $$;
revoke all on function private.record_user_session_event(uuid,text,text,text,jsonb) from public,anon;
grant execute on function private.record_user_session_event(uuid,text,text,text,jsonb) to authenticated;
revoke all on function public.record_user_session_event(uuid,text,text,text,jsonb) from public,anon;
grant execute on function public.record_user_session_event(uuid,text,text,text,jsonb) to authenticated;
