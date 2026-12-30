-- Keep the exposed RPC invoker-safe; the implementation lives in the non-API private schema.
create or replace function private.record_customer_payment(
 p_customer_id uuid,
 p_amount numeric,
 p_payment_method text,
 p_request_id uuid,
 p_reference text default null,
 p_scope_invoice_id uuid default null,
 p_cash_received numeric default null
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
 v_org_id uuid;
 v_role text;
 v_amount numeric(14,2);
 v_available numeric(14,2);
 v_remaining numeric(14,2);
 v_allocation numeric(14,2);
 v_new_balance numeric(14,2);
 v_invoice public.invoices%rowtype;
 v_receipt public.payment_receipts%rowtype;
 v_payment_id uuid;
 v_allocations jsonb;
 v_reference text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if p_customer_id is null then raise exception 'Selecciona um consumidor.'; end if;
 if p_request_id is null then raise exception 'Identificador de operação inválido.'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'O valor a receber deve ser superior a zero.'; end if;
 v_amount:=round(p_amount,2);
 if v_amount<=0 then raise exception 'O valor a receber deve ser superior a zero.'; end if;
 if p_payment_method not in ('cash','bank_transfer','card','mpesa','emola','mkesh','other') then
  raise exception 'Método de pagamento inválido.';
 end if;
 v_reference:=nullif(trim(coalesce(p_reference,'')),'');
 if p_payment_method in ('bank_transfer','card','mpesa','emola','mkesh') and v_reference is null then
  raise exception 'Indica a referência da transacção para este método de pagamento.';
 end if;
 if p_payment_method='cash' then
  if p_cash_received is null or p_cash_received< v_amount then
   raise exception 'O valor entregue em numerário deve ser igual ou superior ao valor a pagar.';
  end if;
 elsif p_cash_received is not null then
  raise exception 'O valor entregue em numerário só se aplica a pagamentos em dinheiro.';
 end if;

 select c.org_id into v_org_id
 from public.customers c where c.id=p_customer_id;
 if v_org_id is null then raise exception 'Consumidor não encontrado.'; end if;

 if not private.has_org_role(v_org_id,array['owner','admin','manager','finance','cashier']) then
  raise exception 'Sem permissão para registar pagamentos.';
 end if;

 -- A request key is locked so a retry after a network timeout cannot post twice.
 perform pg_advisory_xact_lock(hashtextextended(v_org_id::text||':'||p_request_id::text,0));
 select * into v_receipt from public.payment_receipts
 where org_id=v_org_id and request_id=p_request_id for update;
 if found then
  if v_receipt.customer_id<>p_customer_id
   or v_receipt.total_amount<>v_amount
   or v_receipt.payment_method<>p_payment_method
   or v_receipt.scope_invoice_id is distinct from p_scope_invoice_id
   or v_receipt.reference is distinct from v_reference
   or v_receipt.cash_received is distinct from (case when p_payment_method='cash' then round(p_cash_received,2) else null end) then
   raise exception 'Este identificador de operação já foi utilizado com dados diferentes.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'payment_id',p.id,'invoice_id',p.invoice_id,'invoice_number',i.invoice_number,
    'amount',p.amount,'consumption_m3',i.consumption_m3,'period_start',i.period_start,'period_end',i.period_end
   ) order by i.due_date,i.invoice_number),'[]'::jsonb)
   into v_allocations
  from public.payments p join public.invoices i on i.id=p.invoice_id
  where p.receipt_id=v_receipt.id;
  return jsonb_build_object(
   'receipt_id',v_receipt.id,'receipt_number',v_receipt.receipt_number,
   'customer_id',v_receipt.customer_id,'total_amount',v_receipt.total_amount,
   'payment_method',v_receipt.payment_method,'reference',v_receipt.reference,
   'cash_received',v_receipt.cash_received,'change_due',v_receipt.change_due,
   'paid_at',v_receipt.created_at,'allocations',v_allocations,'idempotent_replay',true
  );
 end if;

 if p_scope_invoice_id is not null then
  perform i.id from public.invoices i
  where i.id=p_scope_invoice_id and i.org_id=v_org_id and i.customer_id=p_customer_id
    and i.balance_due>0 and i.status in ('issued','partially_paid','overdue')
  for update;
  if not found then raise exception 'A factura seleccionada não tem saldo em dívida ou não pertence a este consumidor.'; end if;
 else
  perform i.id from public.invoices i
  where i.org_id=v_org_id and i.customer_id=p_customer_id
    and i.balance_due>0 and i.status in ('issued','partially_paid','overdue')
  order by i.due_date,i.issue_date,i.id
  for update;
 end if;

 select coalesce(sum(i.balance_due),0)::numeric(14,2) into v_available
 from public.invoices i
 where i.org_id=v_org_id and i.customer_id=p_customer_id
   and i.balance_due>0 and i.status in ('issued','partially_paid','overdue')
   and (p_scope_invoice_id is null or i.id=p_scope_invoice_id);
 if v_available<=0 then raise exception 'Este consumidor não tem facturas em dívida.'; end if;
 if v_amount>v_available then
  raise exception 'O valor excede o saldo disponível (%).',to_char(v_available,'FM999G999G990D00');
 end if;

 insert into public.payment_receipts(
  org_id,customer_id,receipt_number,request_id,scope_invoice_id,total_amount,
  payment_method,reference,cash_received,change_due,received_by
 ) values(
  v_org_id,p_customer_id,
  'REC-'||to_char(now() at time zone 'Africa/Maputo','YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),
  p_request_id,p_scope_invoice_id,v_amount,p_payment_method,v_reference,
  case when p_payment_method='cash' then round(p_cash_received,2) else null end,
  case when p_payment_method='cash' then round(p_cash_received,2)-v_amount else 0 end,
  auth.uid()
 ) returning * into v_receipt;

 v_remaining:=v_amount;
 for v_invoice in
  select i.* from public.invoices i
  where i.org_id=v_org_id and i.customer_id=p_customer_id
   and i.balance_due>0 and i.status in ('issued','partially_paid','overdue')
   and (p_scope_invoice_id is null or i.id=p_scope_invoice_id)
  order by i.due_date,i.issue_date,i.id
  for update
 loop
  exit when v_remaining<=0;
  v_allocation:=least(v_remaining,v_invoice.balance_due);
  if v_allocation<=0 then continue; end if;

  insert into public.payments(
   org_id,customer_id,invoice_id,receipt_id,amount,payment_method,reference,status,received_by
  ) values(
   v_org_id,p_customer_id,v_invoice.id,v_receipt.id,v_allocation,
   p_payment_method,v_reference,'confirmed',auth.uid()
  ) returning id into v_payment_id;

  v_new_balance:=round(v_invoice.balance_due-v_allocation,2);
  update public.invoices set
   balance_due=v_new_balance,
   status=case
    when v_new_balance<=0 then 'paid'
    when due_date<current_date then 'overdue'
    else 'partially_paid'
   end
  where id=v_invoice.id and org_id=v_org_id;

  v_remaining:=round(v_remaining-v_allocation,2);
 end loop;

 if v_remaining<>0 then raise exception 'Não foi possível distribuir integralmente o pagamento. A operação foi cancelada.'; end if;

 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_org_id,auth.uid(),'payment.receipt_recorded','payment_receipts',v_receipt.id,
  jsonb_build_object(
   'customer_id',p_customer_id,'amount',v_amount,'payment_method',p_payment_method,
   'reference',v_reference,'scope_invoice_id',p_scope_invoice_id,
   'cash_received',v_receipt.cash_received,'change_due',v_receipt.change_due,
   'request_id',p_request_id
  ));

 select coalesce(jsonb_agg(jsonb_build_object(
  'payment_id',p.id,'invoice_id',p.invoice_id,'invoice_number',i.invoice_number,
  'amount',p.amount,'consumption_m3',i.consumption_m3,'period_start',i.period_start,'period_end',i.period_end
 ) order by i.due_date,i.invoice_number),'[]'::jsonb)
 into v_allocations
 from public.payments p join public.invoices i on i.id=p.invoice_id
 where p.receipt_id=v_receipt.id;

 return jsonb_build_object(
  'receipt_id',v_receipt.id,'receipt_number',v_receipt.receipt_number,
  'customer_id',v_receipt.customer_id,'total_amount',v_receipt.total_amount,
  'payment_method',v_receipt.payment_method,'reference',v_receipt.reference,
  'cash_received',v_receipt.cash_received,'change_due',v_receipt.change_due,
  'paid_at',v_receipt.created_at,'allocations',v_allocations,'idempotent_replay',false
 );
end;
$$;

revoke all on function private.record_customer_payment(uuid,numeric,text,uuid,text,uuid,numeric) from public,anon,authenticated;
grant execute on function private.record_customer_payment(uuid,numeric,text,uuid,text,uuid,numeric) to authenticated;

create or replace function public.record_customer_payment(
 p_customer_id uuid,p_amount numeric,p_payment_method text,p_request_id uuid,
 p_reference text default null,p_scope_invoice_id uuid default null,p_cash_received numeric default null
) returns jsonb
language sql
security invoker
set search_path=''
as $$
 select private.record_customer_payment(
  p_customer_id,p_amount,p_payment_method,p_request_id,p_reference,p_scope_invoice_id,p_cash_received
 );
$$;
revoke all on function public.record_customer_payment(uuid,numeric,text,uuid,text,uuid,numeric) from public,anon;
grant execute on function public.record_customer_payment(uuid,numeric,text,uuid,text,uuid,numeric) to authenticated;

drop policy if exists payment_receipts_read on public.payment_receipts;
create policy payment_receipts_read on public.payment_receipts
for select to authenticated
using (
 private.has_org_role(payment_receipts.org_id,array['owner','admin','manager','finance','cashier'])
 or exists(
  select 1 from public.customers c
  where c.id=payment_receipts.customer_id
    and c.org_id=payment_receipts.org_id
    and c.user_id=(select auth.uid())
 )
);
