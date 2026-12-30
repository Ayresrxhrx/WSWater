-- AquaGest enterprise hardening and operational completion.
-- Secure RPC wrappers, stock opening balances, purchase-line protection and payment setup.

-- Move privileged implementations out of the exposed public API.
alter function public.transfer_stock(uuid,uuid,uuid,uuid,numeric,text) set schema private;
alter function private.transfer_stock(uuid,uuid,uuid,uuid,numeric,text) rename to transfer_stock_impl;
alter function public.close_stock_count(uuid) set schema private;
alter function private.close_stock_count(uuid) rename to close_stock_count_impl;
alter function public.match_bank_transaction(uuid,uuid) set schema private;
alter function private.match_bank_transaction(uuid,uuid) rename to match_bank_transaction_impl;
alter function public.post_journal_entry(uuid,text,date,jsonb) set schema private;
alter function private.post_journal_entry(uuid,text,date,jsonb) rename to post_journal_entry_impl;
alter function public.auto_assign_work_order(uuid) set schema private;
alter function private.auto_assign_work_order(uuid) rename to auto_assign_work_order_impl;
alter function public.submit_purchase_order(uuid) set schema private;
alter function private.submit_purchase_order(uuid) rename to submit_purchase_order_impl;

grant usage on schema private to authenticated,service_role;
revoke all on function private.transfer_stock_impl(uuid,uuid,uuid,uuid,numeric,text) from public,anon;
revoke all on function private.close_stock_count_impl(uuid) from public,anon;
revoke all on function private.match_bank_transaction_impl(uuid,uuid) from public,anon;
revoke all on function private.post_journal_entry_impl(uuid,text,date,jsonb) from public,anon;
revoke all on function private.auto_assign_work_order_impl(uuid) from public,anon;
revoke all on function private.submit_purchase_order_impl(uuid) from public,anon;
grant execute on function private.transfer_stock_impl(uuid,uuid,uuid,uuid,numeric,text) to authenticated;
grant execute on function private.close_stock_count_impl(uuid) to authenticated;
grant execute on function private.match_bank_transaction_impl(uuid,uuid) to authenticated;
grant execute on function private.post_journal_entry_impl(uuid,text,date,jsonb) to authenticated;
grant execute on function private.auto_assign_work_order_impl(uuid) to authenticated;
grant execute on function private.submit_purchase_order_impl(uuid) to authenticated;

create or replace function public.transfer_stock(p_org_id uuid,p_from_location_id uuid,p_to_location_id uuid,p_item_id uuid,p_quantity numeric,p_notes text default null)
returns uuid language sql security invoker set search_path=''
as $$ select private.transfer_stock_impl(p_org_id,p_from_location_id,p_to_location_id,p_item_id,p_quantity,p_notes); $$;
create or replace function public.close_stock_count(p_count_id uuid)
returns void language sql security invoker set search_path=''
as $$ select private.close_stock_count_impl(p_count_id); $$;
create or replace function public.match_bank_transaction(p_transaction_id uuid,p_payment_id uuid)
returns void language sql security invoker set search_path=''
as $$ select private.match_bank_transaction_impl(p_transaction_id,p_payment_id); $$;
create or replace function public.post_journal_entry(p_org_id uuid,p_description text,p_entry_date date,p_lines jsonb)
returns uuid language sql security invoker set search_path=''
as $$ select private.post_journal_entry_impl(p_org_id,p_description,p_entry_date,p_lines); $$;
create or replace function public.auto_assign_work_order(p_work_order_id uuid)
returns uuid language sql security invoker set search_path=''
as $$ select private.auto_assign_work_order_impl(p_work_order_id); $$;
create or replace function public.submit_purchase_order(p_order_id uuid)
returns void language sql security invoker set search_path=''
as $$ select private.submit_purchase_order_impl(p_order_id); $$;

revoke all on function public.transfer_stock(uuid,uuid,uuid,uuid,numeric,text) from public,anon;
revoke all on function public.close_stock_count(uuid) from public,anon;
revoke all on function public.match_bank_transaction(uuid,uuid) from public,anon;
revoke all on function public.post_journal_entry(uuid,text,date,jsonb) from public,anon;
revoke all on function public.auto_assign_work_order(uuid) from public,anon;
revoke all on function public.submit_purchase_order(uuid) from public,anon;
grant execute on function public.transfer_stock(uuid,uuid,uuid,uuid,numeric,text) to authenticated;
grant execute on function public.close_stock_count(uuid) to authenticated;
grant execute on function public.match_bank_transaction(uuid,uuid) to authenticated;
grant execute on function public.post_journal_entry(uuid,text,date,jsonb) to authenticated;
grant execute on function public.auto_assign_work_order(uuid) to authenticated;
grant execute on function public.submit_purchase_order(uuid) to authenticated;

-- Service role can call these API wrappers; private implementations stay outside Data API.
create or replace function public.claim_communication_outbox(p_batch_size integer default 20)
returns setof public.communication_outbox language sql security invoker set search_path=''
as $$ select * from private.claim_communication_outbox(p_batch_size); $$;
create or replace function public.complete_communication_outbox(p_message_id uuid,p_success boolean,p_provider_reference text default null,p_error text default null)
returns void language sql security invoker set search_path=''
as $$ select private.complete_communication_outbox(p_message_id,p_success,p_provider_reference,p_error); $$;
revoke all on function public.claim_communication_outbox(integer) from public,anon,authenticated;
revoke all on function public.complete_communication_outbox(uuid,boolean,text,text) from public,anon,authenticated;
grant execute on function public.claim_communication_outbox(integer) to service_role;
grant execute on function public.complete_communication_outbox(uuid,boolean,text,text) to service_role;

-- A purchase order cannot be changed after submission, except transactional receipt quantities.
create or replace function private.guard_purchase_order_line_changes()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_order_id uuid; v_status text;
begin
 v_order_id:=case when tg_op='DELETE' then old.purchase_order_id else new.purchase_order_id end;
 if tg_op='UPDATE' and old.purchase_order_id<>new.purchase_order_id then raise exception 'Não é permitido mover linhas entre encomendas.'; end if;
 select status into v_status from public.purchase_orders where id=v_order_id for update;
 if not found then raise exception 'Encomenda não encontrada.'; end if;
 if coalesce(current_setting('aquagest.purchase_workflow',true),'')='on' and tg_op='UPDATE'
    and (to_jsonb(new)-'received_quantity')=(to_jsonb(old)-'received_quantity')
    and new.received_quantity>=old.received_quantity then
  return new;
 end if;
 if v_status<>'draft' then raise exception 'A encomenda deixa de aceitar alterações após submissão.'; end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
drop trigger if exists trg_guard_purchase_order_line_changes on public.purchase_order_lines;
create trigger trg_guard_purchase_order_line_changes before insert or update or delete on public.purchase_order_lines for each row execute function private.guard_purchase_order_line_changes();

-- An inventory close requires at least one counted item.
create or replace function private.close_stock_count_impl(p_count_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_count public.stock_counts%rowtype; v_line record; v_current numeric(14,3); v_delta numeric(14,3);
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_count from public.stock_counts where id=p_count_id for update;
 if not found or not private.has_org_role(v_count.org_id,array['owner','admin','manager']) then raise exception 'Inventário inexistente ou sem permissão.'; end if;
 if v_count.status='closed' then raise exception 'Este inventário já foi fechado.'; end if;
 if not exists(select 1 from public.stock_count_lines where count_id=p_count_id and org_id=v_count.org_id) then raise exception 'Adiciona pelo menos um artigo contado antes de fechar o inventário.'; end if;
 for v_line in select * from public.stock_count_lines where count_id=p_count_id and org_id=v_count.org_id for update loop
  select coalesce(quantity,0) into v_current from public.stock_balances where org_id=v_count.org_id and location_id=v_count.location_id and item_id=v_line.item_id for update;
  v_delta:=v_line.counted_quantity-coalesce(v_current,0);
  insert into public.stock_balances(org_id,location_id,item_id,quantity) values(v_count.org_id,v_count.location_id,v_line.item_id,v_line.counted_quantity)
  on conflict(org_id,location_id,item_id) do update set quantity=excluded.quantity,updated_at=now();
  if v_delta<>0 then
   update public.inventory_items set quantity=greatest(0,quantity+v_delta) where id=v_line.item_id and org_id=v_count.org_id;
   insert into public.inventory_movements(org_id,item_id,movement_type,quantity,reference,notes,created_by)
   values(v_count.org_id,v_line.item_id,'adjustment',abs(v_delta),v_count.count_number,'Ajuste de inventário físico',auth.uid());
  end if;
 end loop;
 update public.stock_counts set status='closed',closed_by=auth.uid(),closed_at=now() where id=p_count_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_count.org_id,auth.uid(),'inventory.count_closed','stock_counts',p_count_id,'{}'::jsonb);
end $$;
revoke all on function private.close_stock_count_impl(uuid) from public,anon;
grant execute on function private.close_stock_count_impl(uuid) to authenticated;

-- Pre-fill expected quantities from the selected location at inventory-count entry time.
create or replace function private.set_stock_count_expected_quantity()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_expected numeric(14,3);
begin
 select coalesce(quantity,0) into v_expected from public.stock_balances
 where org_id=new.org_id and location_id=(select location_id from public.stock_counts where id=new.count_id and org_id=new.org_id) and item_id=new.item_id;
 if new.expected_quantity=0 and coalesce(v_expected,0)>0 then new.expected_quantity:=v_expected; end if;
 return new;
end $$;
drop trigger if exists trg_stock_count_expected_quantity on public.stock_count_lines;
create trigger trg_stock_count_expected_quantity before insert on public.stock_count_lines for each row execute function private.set_stock_count_expected_quantity();

-- Create a default warehouse for every organisation and seed any legacy global stock there.
insert into public.stock_locations(org_id,location_code,name,location_type,is_default,is_active)
select o.id,'MAIN','Armazém principal','warehouse',true,true
from public.organizations o
where not exists(select 1 from public.stock_locations l where l.org_id=o.id)
on conflict(org_id,location_code) do nothing;

insert into public.stock_balances(org_id,location_id,item_id,quantity)
select i.org_id,l.id,i.id,i.quantity
from public.inventory_items i
join public.stock_locations l on l.org_id=i.org_id and l.is_default and l.is_active
where i.quantity>0
and not exists(select 1 from public.stock_balances b where b.org_id=i.org_id and b.item_id=i.id);

create or replace function public.initialize_stock_location_balance(p_org_id uuid,p_location_id uuid,p_item_id uuid)
returns numeric language plpgsql security definer set search_path=''
as $$
declare v_quantity numeric(14,3); v_balance numeric(14,3);
begin
 if auth.uid() is null or not private.has_org_role(p_org_id,array['owner','admin','manager']) then raise exception 'Sem permissão para inicializar stock.'; end if;
 if not exists(select 1 from public.stock_locations where id=p_location_id and org_id=p_org_id and is_active) then raise exception 'Localização inválida.'; end if;
 select quantity into v_quantity from public.inventory_items where id=p_item_id and org_id=p_org_id for update;
 if not found then raise exception 'Artigo inválido.'; end if;
 if exists(select 1 from public.stock_balances where org_id=p_org_id and item_id=p_item_id) then raise exception 'O artigo já tem saldos distribuídos. Usa uma transferência ou inventário físico.'; end if;
 insert into public.stock_balances(org_id,location_id,item_id,quantity)
 values(p_org_id,p_location_id,p_item_id,v_quantity)
 returning quantity into v_balance;
 return v_balance;
end $$;
revoke all on function public.initialize_stock_location_balance(uuid,uuid,uuid) from public,anon;
grant execute on function public.initialize_stock_location_balance(uuid,uuid,uuid) to authenticated;

-- Payment provider configuration stores identifiers only. Secrets belong in Edge Function secrets.
create table if not exists public.payment_gateway_connections (
 id uuid primary key default gen_random_uuid(),
 org_id uuid not null references public.organizations(id) on delete cascade,
 provider text not null check(provider in ('mpesa','emola','mkesh','bank','card','other')),
 mode text not null default 'live' check(mode in ('test','live')),
 merchant_reference text,
 callback_url text,
 is_enabled boolean not null default false,
 status text not null default 'not_configured' check(status in ('not_configured','pending_review','active','suspended','error')),
 last_checked_at timestamptz,
 created_by uuid references auth.users(id),
 updated_at timestamptz not null default now(),
 unique(org_id,provider)
);
alter table public.payment_gateway_connections enable row level security;
drop policy if exists payment_gateway_connections_select on public.payment_gateway_connections;
create policy payment_gateway_connections_select on public.payment_gateway_connections for select to authenticated using(private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists payment_gateway_connections_insert on public.payment_gateway_connections;
create policy payment_gateway_connections_insert on public.payment_gateway_connections for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin']));
drop policy if exists payment_gateway_connections_update on public.payment_gateway_connections;
create policy payment_gateway_connections_update on public.payment_gateway_connections for update to authenticated using(private.has_org_role(org_id,array['owner','admin'])) with check(private.has_org_role(org_id,array['owner','admin']));
grant select,insert,update on public.payment_gateway_connections to authenticated;

create index if not exists idx_gateway_connections_org_provider on public.payment_gateway_connections(org_id,provider);
