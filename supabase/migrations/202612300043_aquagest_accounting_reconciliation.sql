-- AquaGest accounting posting UX and bank reconciliation finalisation.
create or replace function private.complete_bank_reconciliation_impl(p_reconciliation_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_rec public.bank_reconciliations%rowtype;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_rec from public.bank_reconciliations where id=p_reconciliation_id for update;
 if not found or not private.has_org_role(v_rec.org_id,array['owner','admin','manager','finance']) then raise exception 'Reconciliação inexistente ou sem permissão.'; end if;
 if v_rec.status='completed' then raise exception 'Esta reconciliação já foi concluída.'; end if;
 if abs(v_rec.difference)>0.01 then raise exception 'A reconciliação não pode ser concluída: o saldo do extracto e o saldo contabilístico não coincidem.'; end if;
 if exists(
  select 1 from public.bank_transactions t
  where t.org_id=v_rec.org_id and t.bank_account_id=v_rec.bank_account_id
    and t.transaction_date between v_rec.period_start and v_rec.period_end
    and t.status='unmatched'
 ) then raise exception 'Ainda existem movimentos bancários por conciliar neste período.'; end if;
 update public.bank_reconciliations set status='completed',completed_at=now()
 where id=p_reconciliation_id and org_id=v_rec.org_id;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_rec.org_id,auth.uid(),'bank_reconciliation.completed','bank_reconciliations',p_reconciliation_id,
 jsonb_build_object('period_start',v_rec.period_start,'period_end',v_rec.period_end,'difference',v_rec.difference));
end $$;
create or replace function public.complete_bank_reconciliation(p_reconciliation_id uuid)
returns void language sql security invoker set search_path=''
as $$ select private.complete_bank_reconciliation_impl(p_reconciliation_id); $$;
revoke all on function private.complete_bank_reconciliation_impl(uuid) from public,anon;
grant execute on function private.complete_bank_reconciliation_impl(uuid) to authenticated;
revoke all on function public.complete_bank_reconciliation(uuid) from public,anon;
grant execute on function public.complete_bank_reconciliation(uuid) to authenticated;

drop policy if exists bank_reconciliations_staff_update on public.bank_reconciliations;
create policy bank_reconciliations_finance_update on public.bank_reconciliations
for update to authenticated using(private.has_org_role(org_id,array['owner','admin','manager','finance']))
with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
drop policy if exists bank_reconciliations_staff_insert on public.bank_reconciliations;
create policy bank_reconciliations_finance_insert on public.bank_reconciliations
for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin','manager','finance']));
revoke update on public.bank_reconciliations from authenticated;
