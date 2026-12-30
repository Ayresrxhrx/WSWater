-- RLS policy expressions: evaluate auth.uid() once per statement.
drop policy if exists staff_location_consents_read on public.staff_location_consents;
create policy staff_location_consents_read on public.staff_location_consents
for select to authenticated
using ((select auth.uid())=user_id or private.has_org_role(org_id,array['owner','admin','manager']));

drop policy if exists staff_location_consents_write_own on public.staff_location_consents;
create policy staff_location_consents_write_own on public.staff_location_consents
for insert to authenticated
with check (user_id=(select auth.uid()) and private.has_org_role(org_id,array['owner','admin','manager','technician','reader']));

drop policy if exists staff_location_consents_update_own on public.staff_location_consents;
create policy staff_location_consents_update_own on public.staff_location_consents
for update to authenticated
using (user_id=(select auth.uid()))
with check (user_id=(select auth.uid()));

drop policy if exists staff_location_updates_read on public.staff_location_updates;
create policy staff_location_updates_read on public.staff_location_updates
for select to authenticated
using (user_id=(select auth.uid()) or private.has_org_role(org_id,array['owner','admin','manager']));
