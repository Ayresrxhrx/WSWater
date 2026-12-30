-- Restrict session-event metadata to an allowlisted source label.
create or replace function private.record_user_session_event(
 p_org_id uuid,p_event_type text,p_device_label text default null,
 p_user_agent text default null,p_metadata jsonb default '{}'::jsonb
) returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;v_user uuid:=auth.uid();v_is_member boolean;v_is_customer boolean;v_source text;
begin
 if v_user is null then raise exception 'Sessão inválida.' using errcode='42501'; end if;
 v_is_member:=private.has_org_role(p_org_id,null);
 select exists(select 1 from public.customers c where c.org_id=p_org_id and c.user_id=v_user) into v_is_customer;
 if not v_is_member and not v_is_customer then raise exception 'Sem acesso a esta organização.' using errcode='42501'; end if;
 if p_event_type not in ('app_open','login_success','logout','session_refreshed') then raise exception 'Tipo de evento inválido.' using errcode='22023'; end if;
 if p_metadata is not null and jsonb_typeof(p_metadata)<>'object' then raise exception 'Metadados inválidos.' using errcode='22023'; end if;
 v_source:=left(regexp_replace(coalesce(p_metadata->>'source','client'),'[^a-zA-Z0-9_.:-]','','g'),40);
 insert into public.user_session_events(org_id,user_id,event_type,device_label,user_agent,metadata)
 values(p_org_id,v_user,p_event_type,left(regexp_replace(coalesce(p_device_label,''),'[[:cntrl:]]','','g'),160),left(regexp_replace(coalesce(p_user_agent,''),'[[:cntrl:]]','','g'),500),jsonb_build_object('source',v_source))
 returning id into v_id;return v_id;
end; $$;
revoke all on function private.record_user_session_event(uuid,text,text,text,jsonb) from public,anon;
grant execute on function private.record_user_session_event(uuid,text,text,text,jsonb) to authenticated;
