create or replace function public.enqueue_debt_collection_notices(p_org_id uuid)
returns integer language plpgsql security definer set search_path='' as $$
declare v_count integer:=0;v_rows integer:=0;v_policy public.debt_collection_policies%rowtype;
begin
 if auth.role()<>'service_role' then raise exception 'Apenas o serviço de automação pode enfileirar avisos de dívida.'; end if;
 select * into v_policy from public.debt_collection_policies where org_id=p_org_id;
 if not found then return 0; end if;
 if v_policy.email_notice_enabled then
  insert into public.communication_outbox(org_id,customer_id,channel,recipient,subject,body,status,scheduled_at)
  select i.org_id,c.id,'email',c.email,'Aviso de pagamento em atraso — AquaGest',
   'Prezado(a) '||coalesce(c.full_name,'cliente')||', informamos que a factura '||i.invoice_number||' tem um saldo em dívida de '||to_char(i.balance_due,'FM999G999G990D00')||' MZN e está vencida há '||(current_date-i.due_date)::text||' dia(s). Para evitar a suspensão do abastecimento, regularize o pagamento ou contacte os nossos serviços.',
   'queued',now()
  from public.invoices i join public.customers c on c.id=i.customer_id and c.org_id=i.org_id
  where i.org_id=p_org_id and i.status in ('issued','overdue','partially_paid') and i.balance_due>0 and c.email is not null and trim(c.email)<>''
   and i.due_date<=current_date-greatest(v_policy.overdue_days_before_cut-v_policy.notice_days_before_cut,0)
   and not exists(select 1 from public.communication_outbox o where o.org_id=i.org_id and o.customer_id=c.id and o.channel='email' and o.subject='Aviso de pagamento em atraso — AquaGest' and o.body like '%'||i.invoice_number||'%' and o.created_at::date=current_date);
  get diagnostics v_rows=row_count;v_count:=v_count+v_rows;
 end if;
 if v_policy.sms_notice_enabled then
  insert into public.communication_outbox(org_id,customer_id,channel,recipient,subject,body,status,scheduled_at)
  select i.org_id,c.id,'sms',c.phone,null,
   'AquaGest: factura '||i.invoice_number||' em atraso. Saldo: '||to_char(i.balance_due,'FM999G999G990D00')||' MZN. Regularize o pagamento para evitar suspensão do abastecimento.',
   'queued',now()
  from public.invoices i join public.customers c on c.id=i.customer_id and c.org_id=i.org_id
  where i.org_id=p_org_id and i.status in ('issued','overdue','partially_paid') and i.balance_due>0 and c.phone is not null and trim(c.phone)<>''
   and i.due_date<=current_date-greatest(v_policy.overdue_days_before_cut-v_policy.notice_days_before_cut,0)
   and not exists(select 1 from public.communication_outbox o where o.org_id=i.org_id and o.customer_id=c.id and o.channel='sms' and o.body like '%'||i.invoice_number||'%' and o.created_at::date=current_date);
  get diagnostics v_rows=row_count;v_count:=v_count+v_rows;
 end if;
 return v_count;
end $$;
revoke all on function public.enqueue_debt_collection_notices(uuid) from public,anon,authenticated;
grant execute on function public.enqueue_debt_collection_notices(uuid) to service_role;
notify pgrst,'reload schema';