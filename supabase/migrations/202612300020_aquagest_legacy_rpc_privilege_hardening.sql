-- Move remaining privileged application RPC implementations to private schema.
grant usage on schema private to authenticated;

alter function public.create_organization_for_current_user(text) set schema private;
alter function public.record_inventory_movement(uuid,text,numeric,text,text) set schema private;
alter function public.update_org_member_role(uuid,text) set schema private;
alter function public.update_organization_settings(uuid,text,text,text,text) set schema private;

revoke all on function private.create_organization_for_current_user(text) from public,anon;
revoke all on function private.record_inventory_movement(uuid,text,numeric,text,text) from public,anon;
revoke all on function private.update_org_member_role(uuid,text) from public,anon;
revoke all on function private.update_organization_settings(uuid,text,text,text,text) from public,anon;

grant execute on function private.create_organization_for_current_user(text) to authenticated;
grant execute on function private.record_inventory_movement(uuid,text,numeric,text,text) to authenticated;
grant execute on function private.update_org_member_role(uuid,text) to authenticated;
grant execute on function private.update_organization_settings(uuid,text,text,text,text) to authenticated;

create or replace function public.create_organization_for_current_user(p_name text)
returns uuid language sql security invoker set search_path=''
as $$ select private.create_organization_for_current_user(p_name); $$;
create or replace function public.record_inventory_movement(p_item_id uuid,p_movement_type text,p_quantity numeric,p_reference text,p_notes text)
returns uuid language sql security invoker set search_path=''
as $$ select private.record_inventory_movement(p_item_id,p_movement_type,p_quantity,p_reference,p_notes); $$;
create or replace function public.update_org_member_role(p_member_id uuid,p_role text)
returns void language sql security invoker set search_path=''
as $$ select private.update_org_member_role(p_member_id,p_role); $$;
create or replace function public.update_organization_settings(p_org_id uuid,p_name text,p_currency_code text,p_locale text,p_timezone text)
returns void language sql security invoker set search_path=''
as $$ select private.update_organization_settings(p_org_id,p_name,p_currency_code,p_locale,p_timezone); $$;

revoke all on function public.create_organization_for_current_user(text) from public,anon;
revoke all on function public.record_inventory_movement(uuid,text,numeric,text,text) from public,anon;
revoke all on function public.update_org_member_role(uuid,text) from public,anon;
revoke all on function public.update_organization_settings(uuid,text,text,text,text) from public,anon;

grant execute on function public.create_organization_for_current_user(text) to authenticated;
grant execute on function public.record_inventory_movement(uuid,text,numeric,text,text) to authenticated;
grant execute on function public.update_org_member_role(uuid,text) to authenticated;
grant execute on function public.update_organization_settings(uuid,text,text,text,text) to authenticated;
