create table if not exists public.organization_mail_settings (
 org_id uuid primary key references public.organizations(id) on delete cascade,
 smtp_host text not null,
 smtp_port integer not null check(smtp_port between 1 and 65535),
 smtp_secure boolean not null default true,
 smtp_username text not null,
 sender_email text not null,
 sender_name text not null default 'AquaGest',
 password_secret_id uuid not null,
 updated_at timestamptz not null default now(),
 updated_by uuid references auth.users(id)
);
alter table public.organization_mail_settings enable row level security;
drop policy if exists organization_mail_settings_admin_read on public.organization_mail_settings;
create policy organization_mail_settings_admin_read on public.organization_mail_settings for select to authenticated using(private.has_org_role(org_id,array['owner','admin']));
create or replace function public.save_smtp_mail_settings(p_org_id uuid,p_smtp_host text,p_smtp_port integer,p_smtp_secure boolean,p_smtp_username text,p_sender_email text,p_sender_name text,p_smtp_password text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_secret uuid;v_old uuid;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin']) then raise exception 'Sem permissão para configurar o SMTP.'; end if;
 if length(trim(coalesce(p_smtp_host,'')))<3 or p_smtp_port not between 1 and 65535 or length(trim(coalesce(p_smtp_username,'')))<1 or position('@' in coalesce(p_sender_email,''))<2 or length(coalesce(p_smtp_password,''))<1 then raise exception 'Preenche host, porta, utilizador, email do remetente e senha SMTP válidos.'; end if;
 select password_secret_id into v_old from public.organization_mail_settings where org_id=p_org_id;
 if v_old is null then v_secret:=vault.create_secret(p_smtp_password,'aquagest-smtp-'||p_org_id::text,'Senha SMTP da organização '||p_org_id::text,null);
 else perform vault.update_secret(v_old,p_smtp_password,'aquagest-smtp-'||p_org_id::text,'Senha SMTP da organização '||p_org_id::text,null);v_secret:=v_old;end if;
 insert into public.organization_mail_settings(org_id,smtp_host,smtp_port,smtp_secure,smtp_username,sender_email,sender_name,password_secret_id,updated_by)
 values(p_org_id,trim(p_smtp_host),p_smtp_port,coalesce(p_smtp_secure,true),trim(p_smtp_username),trim(p_sender_email),coalesce(nullif(trim(p_sender_name),''),'AquaGest'),v_secret,auth.uid())
 on conflict(org_id) do update set smtp_host=excluded.smtp_host,smtp_port=excluded.smtp_port,smtp_secure=excluded.smtp_secure,smtp_username=excluded.smtp_username,sender_email=excluded.sender_email,sender_name=excluded.sender_name,password_secret_id=excluded.password_secret_id,updated_at=now(),updated_by=auth.uid();
 insert into public.audit_log(org_id,actor_id,action,entity_table,details) values(p_org_id,auth.uid(),'smtp.settings_updated','organization_mail_settings',jsonb_build_object('smtp_host',trim(p_smtp_host),'smtp_port',p_smtp_port,'smtp_secure',p_smtp_secure,'sender_email',trim(p_sender_email)));
 return jsonb_build_object('success',true);
end $$;
create or replace function public.get_smtp_mail_settings_public(p_org_id uuid)
returns table(smtp_host text,smtp_port integer,smtp_secure boolean,smtp_username text,sender_email text,sender_name text,configured boolean)
language sql security definer set search_path='' as $$ select m.smtp_host,m.smtp_port,m.smtp_secure,m.smtp_username,m.sender_email,m.sender_name,true from public.organization_mail_settings m where m.org_id=p_org_id and private.has_org_role(p_org_id,array['owner','admin']) $$;
create or replace function public.get_smtp_mail_settings_worker(p_org_id uuid)
returns table(smtp_host text,smtp_port integer,smtp_secure boolean,smtp_username text,sender_email text,sender_name text,smtp_password text)
language sql security definer set search_path='' as $$ select m.smtp_host,m.smtp_port,m.smtp_secure,m.smtp_username,m.sender_email,m.sender_name,v.decrypted_secret from public.organization_mail_settings m join vault.decrypted_secrets v on v.id=m.password_secret_id where m.org_id=p_org_id and auth.role()='service_role' $$;
revoke all on function public.save_smtp_mail_settings(uuid,text,integer,boolean,text,text,text,text) from public,anon;
revoke all on function public.get_smtp_mail_settings_public(uuid) from public,anon;
revoke all on function public.get_smtp_mail_settings_worker(uuid) from public,anon,authenticated;
grant execute on function public.save_smtp_mail_settings(uuid,text,integer,boolean,text,text,text,text) to authenticated;
grant execute on function public.get_smtp_mail_settings_public(uuid) to authenticated;
grant execute on function public.get_smtp_mail_settings_worker(uuid) to service_role;
notify pgrst,'reload schema';