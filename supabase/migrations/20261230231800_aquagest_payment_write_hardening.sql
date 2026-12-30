-- Keep payment and receipt writes behind atomic SECURITY DEFINER RPCs.
drop policy if exists payment_receipts_read on public.payment_receipts;
create policy payment_receipts_read on public.payment_receipts
for select to authenticated
using (
 private.has_org_role(payment_receipts.org_id,array['owner','admin','manager','finance','cashier'])
 or exists(
  select 1 from public.customers c
  where c.id=payment_receipts.customer_id
    and c.org_id=payment_receipts.org_id
    and c.user_id=auth.uid()
 )
);

drop policy if exists payments_insert_finance on public.payments;
drop policy if exists payments_update_finance on public.payments;
drop policy if exists payments_delete_admin on public.payments;
revoke insert,update,delete on public.payments from authenticated;
grant select on public.payments to authenticated;

revoke all on public.payment_receipts from public,anon,authenticated;
grant select on public.payment_receipts to authenticated;
