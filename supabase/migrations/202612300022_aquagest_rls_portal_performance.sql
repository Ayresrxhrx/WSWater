-- Cache auth.uid() once per statement in customer-portal RLS predicates.
drop policy if exists customers_portal_select on public.customers;
create policy customers_portal_select on public.customers for select to authenticated
using(user_id=(select auth.uid()));

drop policy if exists invoices_portal_select on public.invoices;
create policy invoices_portal_select on public.invoices for select to authenticated
using(exists(select 1 from public.customers c where c.id=invoices.customer_id and c.user_id=(select auth.uid())));

drop policy if exists invoice_items_portal_select on public.invoice_items;
create policy invoice_items_portal_select on public.invoice_items for select to authenticated
using(exists(select 1 from public.invoices i join public.customers c on c.id=i.customer_id where i.id=invoice_items.invoice_id and c.user_id=(select auth.uid())));

drop policy if exists payments_portal_select on public.payments;
create policy payments_portal_select on public.payments for select to authenticated
using(exists(select 1 from public.customers c where c.id=payments.customer_id and c.user_id=(select auth.uid())));

drop policy if exists readings_portal_select on public.meter_readings;
create policy readings_portal_select on public.meter_readings for select to authenticated
using(exists(select 1 from public.customers c where c.id=meter_readings.customer_id and c.user_id=(select auth.uid())));

drop policy if exists contracts_portal_select on public.customer_contracts;
create policy contracts_portal_select on public.customer_contracts for select to authenticated
using(exists(select 1 from public.customers c where c.id=customer_contracts.customer_id and c.user_id=(select auth.uid())));

drop policy if exists requests_portal_select on public.service_requests;
create policy requests_portal_select on public.service_requests for select to authenticated
using(exists(select 1 from public.customers c where c.id=service_requests.customer_id and c.user_id=(select auth.uid())));

drop policy if exists requests_portal_insert on public.service_requests;
create policy requests_portal_insert on public.service_requests for insert to authenticated
with check(exists(select 1 from public.customers c where c.id=service_requests.customer_id and c.org_id=service_requests.org_id and c.user_id=(select auth.uid())));

drop policy if exists payment_plans_portal_select on public.payment_plans;
create policy payment_plans_portal_select on public.payment_plans for select to authenticated
using(exists(select 1 from public.customers c where c.id=payment_plans.customer_id and c.user_id=(select auth.uid())));

drop policy if exists payment_plan_installments_portal_select on public.payment_plan_installments;
create policy payment_plan_installments_portal_select on public.payment_plan_installments for select to authenticated
using(exists(select 1 from public.payment_plans p join public.customers c on c.id=p.customer_id where p.id=payment_plan_installments.plan_id and c.user_id=(select auth.uid())));
