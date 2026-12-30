-- Payment plans and installment collection.
create table if not exists public.payment_plans (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete restrict,
 invoice_id uuid not null references public.invoices(id) on delete restrict,
 plan_number text not null,
 principal_amount numeric(14,2) not null check(principal_amount>0),
 installment_count integer not null check(installment_count between 2 and 24),
 frequency text not null check(frequency in ('weekly','fortnightly','monthly')),
 status text not null default 'active' check(status in ('active','completed','cancelled')),
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 unique(org_id,plan_number)
);
create table if not exists public.payment_plan_installments (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 plan_id uuid not null references public.payment_plans(id) on delete cascade,
 installment_number integer not null,
 due_date date not null,
 amount numeric(14,2) not null check(amount>0),
 paid_amount numeric(14,2) not null default 0 check(paid_amount>=0),
 status text not null default 'pending' check(status in ('pending','partially_paid','paid','late','cancelled')),
 paid_at timestamptz,
 created_at timestamptz not null default now(),
 unique(plan_id,installment_number),
 check(paid_amount<=amount)
);
create index if not exists idx_payment_plans_org_customer on public.payment_plans(org_id,customer_id,status);
create index if not exists idx_plan_installments_org_due on public.payment_plan_installments(org_id,due_date,status);
alter table public.payment_plans enable row level security;
alter table public.payment_plan_installments enable row level security;
drop policy if exists payment_plans_org_select on public.payment_plans;
create policy payment_plans_org_select on public.payment_plans for select to authenticated using(private.has_org_role(org_id,null));
drop policy if exists payment_plans_org_insert on public.payment_plans;
create policy payment_plans_org_insert on public.payment_plans for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists payment_plans_org_update on public.payment_plans;
create policy payment_plans_org_update on public.payment_plans for update to authenticated using(private.has_org_role(org_id,array['owner','admin','manager','finance'])) with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists payment_plans_portal_select on public.payment_plans;
create policy payment_plans_portal_select on public.payment_plans for select to authenticated using(exists(select 1 from public.customers c where c.id=payment_plans.customer_id and c.user_id=auth.uid()));
drop policy if exists payment_plan_installments_org_select on public.payment_plan_installments;
create policy payment_plan_installments_org_select on public.payment_plan_installments for select to authenticated using(private.has_org_role(org_id,null));
drop policy if exists payment_plan_installments_org_insert on public.payment_plan_installments;
create policy payment_plan_installments_org_insert on public.payment_plan_installments for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists payment_plan_installments_org_update on public.payment_plan_installments;
create policy payment_plan_installments_org_update on public.payment_plan_installments for update to authenticated using(private.has_org_role(org_id,array['owner','admin','manager','finance','cashier'])) with check(private.has_org_role(org_id,array['owner','admin','manager','finance','cashier']));
drop policy if exists payment_plan_installments_portal_select on public.payment_plan_installments;
create policy payment_plan_installments_portal_select on public.payment_plan_installments for select to authenticated using(exists(select 1 from public.payment_plans p join public.customers c on c.id=p.customer_id where p.id=payment_plan_installments.plan_id and c.user_id=auth.uid()));
grant select,insert,update on public.payment_plans,public.payment_plan_installments to authenticated;

create or replace function public.create_payment_plan(
 p_invoice_id uuid,p_installment_count integer,p_frequency text,p_first_due_date date
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_invoice public.invoices%rowtype; v_plan uuid; v_amount numeric(14,2); v_due date; v_i integer; v_code text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_invoice from public.invoices where id=p_invoice_id for update;
 if not found then raise exception 'Factura não encontrada.'; end if;
 if not private.has_org_role(v_invoice.org_id,array['owner','admin','manager','finance']) then raise exception 'Sem permissão para criar planos de pagamento.'; end if;
 if v_invoice.balance_due<=0 then raise exception 'A factura não tem saldo em dívida.'; end if;
 if p_installment_count<2 or p_installment_count>24 then raise exception 'O plano deve ter entre 2 e 24 prestações.'; end if;
 if p_frequency not in ('weekly','fortnightly','monthly') then raise exception 'Periodicidade inválida.'; end if;
 if p_first_due_date<current_date then raise exception 'A primeira prestação não pode vencer no passado.'; end if;
 if exists(select 1 from public.payment_plans where invoice_id=p_invoice_id and status='active') then raise exception 'Esta factura já tem um plano activo.'; end if;
 v_code:='PLN-'||to_char(now(),'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
 insert into public.payment_plans(org_id,customer_id,invoice_id,plan_number,principal_amount,installment_count,frequency,created_by)
 values(v_invoice.org_id,v_invoice.customer_id,v_invoice.id,v_code,v_invoice.balance_due,p_installment_count,p_frequency,auth.uid()) returning id into v_plan;
 v_amount:=round(v_invoice.balance_due/p_installment_count,2);
 for v_i in 1..p_installment_count loop
  v_due:=case p_frequency when 'weekly' then p_first_due_date+(7*(v_i-1)) when 'fortnightly' then p_first_due_date+(14*(v_i-1)) else (p_first_due_date+((v_i-1)||' months')::interval)::date end;
  insert into public.payment_plan_installments(org_id,plan_id,installment_number,due_date,amount)
  values(v_invoice.org_id,v_plan,v_i,v_due,case when v_i=p_installment_count then v_invoice.balance_due-v_amount*(p_installment_count-1) else v_amount end);
 end loop;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_invoice.org_id,auth.uid(),'payment_plan.created','payment_plans',v_plan,jsonb_build_object('invoice_id',p_invoice_id,'installments',p_installment_count,'frequency',p_frequency,'principal',v_invoice.balance_due));
 return v_plan;
end;
$$;
revoke all on function public.create_payment_plan(uuid,integer,text,date) from public;
grant execute on function public.create_payment_plan(uuid,integer,text,date) to authenticated;

create or replace function public.record_payment_plan_installment(
 p_installment_id uuid,p_amount numeric,p_payment_method text,p_reference text default null
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_inst public.payment_plan_installments%rowtype; v_plan public.payment_plans%rowtype; v_payment uuid; v_remaining numeric(14,2);
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_inst from public.payment_plan_installments where id=p_installment_id for update;
 if not found then raise exception 'Prestação não encontrada.'; end if;
 select * into v_plan from public.payment_plans where id=v_inst.plan_id for update;
 if v_plan.status<>'active' then raise exception 'O plano não está activo.'; end if;
 if not private.has_org_role(v_plan.org_id,array['owner','admin','manager','finance','cashier']) then raise exception 'Sem permissão para receber prestações.'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'O valor deve ser superior a zero.'; end if;
 if p_payment_method not in ('cash','bank_transfer','card','mpesa','emola','mkesh','other') then raise exception 'Método de pagamento inválido.'; end if;
 v_remaining:=v_inst.amount-v_inst.paid_amount;
 if p_amount>v_remaining then raise exception 'O valor ultrapassa o saldo da prestação.'; end if;
 insert into public.payments(org_id,customer_id,invoice_id,amount,payment_method,reference,received_by)
 values(v_plan.org_id,v_plan.customer_id,v_plan.invoice_id,p_amount,p_payment_method,coalesce(p_reference,v_plan.plan_number),auth.uid()) returning id into v_payment;
 update public.invoices set balance_due=greatest(0,balance_due-p_amount),
 status=case when greatest(0,balance_due-p_amount)=0 then 'paid' when due_date<current_date then 'overdue' else 'partially_paid' end
 where id=v_plan.invoice_id;
 update public.payment_plan_installments set paid_amount=paid_amount+p_amount,
 status=case when paid_amount+p_amount>=amount then 'paid' else 'partially_paid' end,
 paid_at=case when paid_amount+p_amount>=amount then now() else paid_at end
 where id=p_installment_id;
 if not exists(select 1 from public.payment_plan_installments where plan_id=v_plan.id and status<>'paid') then
  update public.payment_plans set status='completed' where id=v_plan.id;
 end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_plan.org_id,auth.uid(),'payment_plan.installment_paid','payment_plan_installments',p_installment_id,jsonb_build_object('payment_id',v_payment,'amount',p_amount,'plan_id',v_plan.id));
 return v_payment;
end;
$$;
revoke all on function public.record_payment_plan_installment(uuid,numeric,text,text) from public;
grant execute on function public.record_payment_plan_installment(uuid,numeric,text,text) to authenticated;

drop policy if exists payment_plans_portal_select on public.payment_plans;
drop policy if exists payment_plan_installments_portal_select on public.payment_plan_installments;
create policy payment_plans_portal_select on public.payment_plans for select to authenticated
using(exists(select 1 from public.customers c where c.id=payment_plans.customer_id and c.user_id=auth.uid()));
create policy payment_plan_installments_portal_select on public.payment_plan_installments for select to authenticated
using(exists(select 1 from public.payment_plans p join public.customers c on c.id=p.customer_id where p.id=payment_plan_installments.plan_id and c.user_id=auth.uid()));


-- Explicit review RPC: a rejected reading cannot leave an unpaid invoice active.
create or replace function public.review_meter_reading(p_reading_id uuid,p_status text,p_notes text default null)
returns void language plpgsql security definer set search_path=''
as $$
declare v_reading public.meter_readings%rowtype; v_invoice public.invoices%rowtype;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if p_status not in ('approved','rejected') then raise exception 'Estado de revisão inválido.'; end if;
 select * into v_reading from public.meter_readings where id=p_reading_id for update;
 if not found then raise exception 'Leitura não encontrada.'; end if;
 if not private.has_org_role(v_reading.org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para rever leituras.'; end if;
 if v_reading.status<>'submitted' then raise exception 'Apenas leituras submetidas podem ser revistas.'; end if;
 if p_status='rejected' then
  select * into v_invoice from public.invoices where reading_id=p_reading_id for update;
  if found then
   if exists(select 1 from public.payments where invoice_id=v_invoice.id and status='confirmed') then
    raise exception 'A factura já tem pagamentos confirmados. Regularize a factura antes de rejeitar a leitura.';
   end if;
   update public.invoices set status='void',balance_due=0 where id=v_invoice.id;
  end if;
 end if;
 update public.meter_readings set status=p_status,review_notes=coalesce(p_notes,''),reviewed_by=auth.uid(),reviewed_at=now() where id=p_reading_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_reading.org_id,auth.uid(),'meter_reading.reviewed','meter_readings',p_reading_id,jsonb_build_object('status',p_status,'notes',coalesce(p_notes,''),'invoice_voided',p_status='rejected' and v_invoice.id is not null));
end;
$$;
revoke all on function public.review_meter_reading(uuid,text,text) from public;
grant execute on function public.review_meter_reading(uuid,text,text) to authenticated;
