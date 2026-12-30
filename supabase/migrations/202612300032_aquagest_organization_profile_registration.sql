alter table public.organizations add column if not exists profile jsonb not null default '{}'::jsonb;
alter table public.organizations drop constraint if exists organizations_profile_is_object;
alter table public.organizations add constraint organizations_profile_is_object check (jsonb_typeof(profile)='object');
create or replace function public.create_organization_profile(p_name text,p_profile jsonb default '{}'::jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare v_org_id uuid; v_profile jsonb;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if length(trim(coalesce(p_name,'')))<2 or length(trim(p_name))>120 then raise exception 'O nome deve ter entre 2 e 120 caracteres.'; end if;
 if p_profile is not null and jsonb_typeof(p_profile)<>'object' then raise exception 'Perfil inválido.'; end if;
 v_org_id:=private.create_organization_for_current_user(trim(p_name));
 v_profile:=jsonb_strip_nulls(jsonb_build_object('nuit',nullif(left(trim(coalesce(p_profile->>'nuit','')),30),''),'phone',nullif(left(trim(coalesce(p_profile->>'phone','')),40),''),'email',nullif(left(trim(coalesce(p_profile->>'email','')),254),''),'website',nullif(left(trim(coalesce(p_profile->>'website','')),200),''),'address',nullif(left(trim(coalesce(p_profile->>'address','')),250),''),'province',nullif(left(trim(coalesce(p_profile->>'province','')),80),''),'district',nullif(left(trim(coalesce(p_profile->>'district','')),100),''),'postal_code',nullif(left(trim(coalesce(p_profile->>'postal_code','')),20),''),'contact_person',nullif(left(trim(coalesce(p_profile->>'contact_person','')),120),'')));
 update public.organizations set profile=v_profile where id=v_org_id; return v_org_id;
end; $$;
create or replace function public.update_organization_profile(p_org_id uuid,p_name text,p_profile jsonb) returns void language plpgsql security definer set search_path='' as $$
declare v_profile jsonb;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if not private.has_org_role(p_org_id,array['owner','admin']) then raise exception 'Sem permissão.'; end if;
 if length(trim(coalesce(p_name,'')))<2 or length(trim(p_name))>120 then raise exception 'O nome deve ter entre 2 e 120 caracteres.'; end if;
 if p_profile is null or jsonb_typeof(p_profile)<>'object' then raise exception 'Perfil inválido.'; end if;
 v_profile:=jsonb_strip_nulls(jsonb_build_object('nuit',nullif(left(trim(coalesce(p_profile->>'nuit','')),30),''),'phone',nullif(left(trim(coalesce(p_profile->>'phone','')),40),''),'email',nullif(left(trim(coalesce(p_profile->>'email','')),254),''),'website',nullif(left(trim(coalesce(p_profile->>'website','')),200),''),'address',nullif(left(trim(coalesce(p_profile->>'address','')),250),''),'province',nullif(left(trim(coalesce(p_profile->>'province','')),80),''),'district',nullif(left(trim(coalesce(p_profile->>'district','')),100),''),'postal_code',nullif(left(trim(coalesce(p_profile->>'postal_code','')),20),''),'contact_person',nullif(left(trim(coalesce(p_profile->>'contact_person','')),120),'')));
 update public.organizations set name=trim(p_name),profile=v_profile,updated_at=now() where id=p_org_id;
end; $$;
revoke all on function public.create_organization_profile(text,jsonb) from public,anon;
revoke all on function public.update_organization_profile(uuid,text,jsonb) from public,anon;
grant execute on function public.create_organization_profile(text,jsonb) to authenticated;
grant execute on function public.update_organization_profile(uuid,text,jsonb) to authenticated;