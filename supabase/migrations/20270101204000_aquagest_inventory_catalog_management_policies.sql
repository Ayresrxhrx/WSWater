-- Permit only managers to maintain configurable inventory categories and POS methods.
drop policy if exists inventory_categories_manage on public.inventory_categories;
create policy inventory_categories_manage on public.inventory_categories for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists inventory_payment_methods_manage on public.inventory_payment_methods;
create policy inventory_payment_methods_manage on public.inventory_payment_methods for all to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']))
with check(private.has_org_role(org_id,array['owner','admin','manager']));
grant insert,update,delete on public.inventory_categories,public.inventory_payment_methods to authenticated;
notify pgrst,'reload schema';
