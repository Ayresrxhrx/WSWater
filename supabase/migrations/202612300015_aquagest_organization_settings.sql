create or replace function public.update_organization_settings(
 p_org_id uuid,p_name text,p_currency_code text,p_locale text,p_timezone text
) returns void language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if not private.has_org_role(p_org_id,array['owner','admin']) then raise exception 'Sem permissão para alterar as definições da organização.'; end if;
 if length(trim(coalesce(p_name,'')))<2 then raise exception 'O nome da organização deve ter pelo menos 2 caracteres.'; end if;
 if p_currency_code not in ('MZN','ZAR','USD','EUR') then raise exception 'Moeda não suportada.'; end if;
 if p_locale not in ('pt-MZ','pt-PT','en') then raise exception 'Idioma não suportado.'; end if;
 if p_timezone not in ('Africa/Maputo','Africa/Johannesburg','UTC','Europe/Lisbon') then raise exception 'Fuso horário não suportado.'; end if;
 update public.organizations set name=trim(p_name),currency_code=p_currency_code,locale=p_locale,timezone=p_timezone,updated_at=now() where id=p_org_id;
 if not found then raise exception 'Organização não encontrada.'; end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(p_org_id,auth.uid(),'organization.settings_updated','organizations',p_org_id,jsonb_build_object('name',trim(p_name),'currency_code',p_currency_code,'locale',p_locale,'timezone',p_timezone));
end;
$$;
revoke all on function public.update_organization_settings(uuid,text,text,text,text) from public;
revoke execute on function public.update_organization_settings(uuid,text,text,text,text) from anon;
grant execute on function public.update_organization_settings(uuid,text,text,text,text) to authenticated;
