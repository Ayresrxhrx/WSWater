drop policy if exists profiles_select_org_members on public.profiles;
create policy profiles_select_org_members on public.profiles for select to authenticated
using(exists(select 1 from public.organization_members mine join public.organization_members target on target.org_id=mine.org_id where mine.user_id=auth.uid() and target.user_id=profiles.id));

create or replace function public.update_org_member_role(p_member_id uuid,p_role text)
returns void language plpgsql security invoker set search_path=''
as $$
declare v_target public.organization_members%rowtype; v_actor_role text; v_owner_count integer;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if p_role not in ('admin','manager','finance','reader','technician','customer_service','cashier') then raise exception 'Perfil inválido.'; end if;
 select * into v_target from public.organization_members where id=p_member_id for update;
 if not found then raise exception 'Membro não encontrado.'; end if;
 select role into v_actor_role from public.organization_members where org_id=v_target.org_id and user_id=auth.uid();
 if v_actor_role is null or v_actor_role not in ('owner','admin') then raise exception 'Sem permissão para gerir membros.'; end if;
 if v_target.role='owner' and v_actor_role<>'owner' then raise exception 'Apenas o proprietário pode alterar o perfil de outro proprietário.'; end if;
 if v_actor_role='admin' and p_role='admin' then raise exception 'Apenas o proprietário pode promover administradores.'; end if;
 if v_target.role='owner' then
  select count(*) into v_owner_count from public.organization_members where org_id=v_target.org_id and role='owner';
  if v_owner_count<=1 then raise exception 'A organização precisa de manter pelo menos um proprietário.'; end if;
 end if;
 update public.organization_members set role=p_role where id=p_member_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_target.org_id,auth.uid(),'organization.member_role_updated','organization_members',p_member_id,jsonb_build_object('old_role',v_target.role,'new_role',p_role));
end;
$$;
revoke all on function public.update_org_member_role(uuid,text) from public;
grant execute on function public.update_org_member_role(uuid,text) to authenticated;
