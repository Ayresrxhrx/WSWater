-- Financial maker/checker approvals and organization session history.
create table if not exists public.financial_approval_requests (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 invoice_id uuid not null references public.invoices(id) on delete restrict,
 adjustment_type text not null check(adjustment_type in ('credit','debit','discount','late_fee','writeoff')),
 amount numeric(14,2) not null check(amount>0),
 reason text not null,
 requested_by uuid not null references auth.users(id),
 reviewed_by uuid references auth.users(id),
 status text not null default 'pending' check(status in ('pending','approved','rejected','cancelled')),
 reviewer_notes text,
 adjustment_id uuid references public.invoice_adjustments(id) on delete set null,
 created_at timestamptz not null default now(),
 reviewed_at timestamptz
);
create table if not exists public.user_session_events (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 event_type text not null check(event_type in ('app_open','logout')),
 device_label text,
 user_agent text,
 metadata jsonb not null default '{}'::jsonb,
 occurred_at timestamptz not null default now()
);
alter table public.financial_approval_requests enable row level security;
alter table public.user_session_events enable row level security;

drop policy if exists financial_approval_select on public.financial_approval_requests;
create policy financial_approval_select on public.financial_approval_requests for select to authenticated
using(requested_by=(select auth.uid()) or private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists financial_approval_insert on public.financial_approval_requests;
create policy financial_approval_insert on public.financial_approval_requests for insert to authenticated
with check(private.has_org_role(org_id,array['owner','admin','manager','finance','cashier']));
drop policy if exists financial_approval_update on public.financial_approval_requests;
create policy financial_approval_update on public.financial_approval_requests for update to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager','finance']))
with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));

drop policy if exists user_session_events_select on public.user_session_events;
create policy user_session_events_select on public.user_session_events for select to authenticated
using(private.has_org_role(org_id,array['owner','admin','manager']));
drop policy if exists user_session_events_insert on public.user_session_events;
create policy user_session_events_insert on public.user_session_events for insert to authenticated
with check(user_id=(select auth.uid()) and private.has_org_role(org_id,null));
grant select,insert,update on public.financial_approval_requests to authenticated;
grant select,insert on public.user_session_events to authenticated;

create index if not exists idx_financial_approvals_org_status_date on public.financial_approval_requests(org_id,status,created_at desc);
create index if not exists idx_financial_approvals_invoice_id on public.financial_approval_requests(invoice_id);
create index if not exists idx_financial_approvals_requested_by on public.financial_approval_requests(requested_by);
create index if not exists idx_financial_approvals_reviewed_by on public.financial_approval_requests(reviewed_by);
create index if not exists idx_user_session_events_org_time on public.user_session_events(org_id,occurred_at desc);
create index if not exists idx_user_session_events_user_id on public.user_session_events(user_id);

create or replace function private.request_financial_approval(
 p_org_id uuid,p_invoice_id uuid,p_adjustment_type text,p_amount numeric,p_reason text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_invoice public.invoices%rowtype; v_id uuid;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager','finance','cashier']) then raise exception 'Sem permissão para pedir aprovação.'; end if;
 select * into v_invoice from public.invoices where id=p_invoice_id and org_id=p_org_id for update;
 if not found then raise exception 'Factura não pertence à organização.'; end if;
 if p_adjustment_type not in ('credit','debit','discount','late_fee','writeoff') or p_amount is null or p_amount<=0 then raise exception 'Ajuste inválido.'; end if;
 if length(trim(coalesce(p_reason,'')))<4 then raise exception 'Indique um motivo válido.'; end if;
 insert into public.financial_approval_requests(org_id,invoice_id,adjustment_type,amount,reason,requested_by)
 values(p_org_id,p_invoice_id,p_adjustment_type,p_amount,trim(p_reason),auth.uid()) returning id into v_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(p_org_id,auth.uid(),'financial_approval.requested','financial_approval_requests',v_id,jsonb_build_object('invoice_id',p_invoice_id,'type',p_adjustment_type,'amount',p_amount));
 return v_id;
end;
$$;
revoke all on function private.request_financial_approval(uuid,uuid,text,numeric,text) from public,anon;
grant execute on function private.request_financial_approval(uuid,uuid,text,numeric,text) to authenticated;
create or replace function public.request_financial_approval(p_org_id uuid,p_invoice_id uuid,p_adjustment_type text,p_amount numeric,p_reason text)
returns uuid language sql security invoker set search_path=''
as $$ select private.request_financial_approval(p_org_id,p_invoice_id,p_adjustment_type,p_amount,p_reason); $$;
revoke all on function public.request_financial_approval(uuid,uuid,text,numeric,text) from public,anon;
grant execute on function public.request_financial_approval(uuid,uuid,text,numeric,text) to authenticated;

create or replace function private.review_financial_approval(
 p_request_id uuid,p_decision text,p_reviewer_notes text default null
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_req public.financial_approval_requests%rowtype; v_adjustment uuid;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_req from public.financial_approval_requests where id=p_request_id for update;
 if not found then raise exception 'Pedido não encontrado.'; end if;
 if not private.has_org_role(v_req.org_id,array['owner','admin','manager','finance']) then raise exception 'Sem permissão para rever este pedido.'; end if;
 if v_req.status<>'pending' then raise exception 'Este pedido já foi revisto.'; end if;
 if v_req.requested_by=auth.uid() then raise exception 'A aprovação deve ser feita por outra pessoa.'; end if;
 if p_decision not in ('approved','rejected') then raise exception 'Decisão inválida.'; end if;
 if p_decision='approved' then
  v_adjustment:=private.apply_invoice_adjustment(v_req.invoice_id,v_req.adjustment_type,v_req.amount,v_req.reason);
 end if;
 update public.financial_approval_requests set status=p_decision,reviewed_by=auth.uid(),reviewer_notes=coalesce(p_reviewer_notes,''),adjustment_id=v_adjustment,reviewed_at=now() where id=p_request_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_req.org_id,auth.uid(),'financial_approval.'||p_decision,'financial_approval_requests',p_request_id,jsonb_build_object('adjustment_id',v_adjustment,'requester_id',v_req.requested_by,'amount',v_req.amount));
 return v_adjustment;
end;
$$;
revoke all on function private.review_financial_approval(uuid,text,text) from public,anon;
grant execute on function private.review_financial_approval(uuid,text,text) to authenticated;
create or replace function public.review_financial_approval(p_request_id uuid,p_decision text,p_reviewer_notes text default null)
returns uuid language sql security invoker set search_path=''
as $$ select private.review_financial_approval(p_request_id,p_decision,p_reviewer_notes); $$;
revoke all on function public.review_financial_approval(uuid,text,text) from public,anon;
grant execute on function public.review_financial_approval(uuid,text,text) to authenticated;

create or replace function private.record_user_session_event(
 p_org_id uuid,p_event_type text,p_device_label text default null,p_user_agent text default null,p_metadata jsonb default '{}'::jsonb
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid;
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,null) then raise exception 'Sessão ou organização inválida.'; end if;
 if p_event_type not in ('app_open','logout') then raise exception 'Tipo de evento inválido.'; end if;
 insert into public.user_session_events(org_id,user_id,event_type,device_label,user_agent,metadata)
 values(p_org_id,auth.uid(),p_event_type,left(p_device_label,160),left(p_user_agent,500),coalesce(p_metadata,'{}'::jsonb))
 returning id into v_id;
 return v_id;
end;
$$;
revoke all on function private.record_user_session_event(uuid,text,text,text,jsonb) from public,anon;
grant execute on function private.record_user_session_event(uuid,text,text,text,jsonb) to authenticated;
create or replace function public.record_user_session_event(p_org_id uuid,p_event_type text,p_device_label text default null,p_user_agent text default null,p_metadata jsonb default '{}'::jsonb)
returns uuid language sql security invoker set search_path=''
as $$ select private.record_user_session_event(p_org_id,p_event_type,p_device_label,p_user_agent,p_metadata); $$;
revoke all on function public.record_user_session_event(uuid,text,text,text,jsonb) from public,anon;
grant execute on function public.record_user_session_event(uuid,text,text,text,jsonb) to authenticated;
