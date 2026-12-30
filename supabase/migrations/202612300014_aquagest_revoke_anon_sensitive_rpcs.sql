revoke execute on function public.record_inventory_movement(uuid,text,numeric,text,text) from anon;
revoke execute on function public.update_org_member_role(uuid,text) from anon;
grant execute on function public.record_inventory_movement(uuid,text,numeric,text,text) to authenticated;
grant execute on function public.update_org_member_role(uuid,text) to authenticated;