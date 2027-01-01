-- Save the organisation's late-fee policy through a validated RPC.
-- This avoids browser-side INSERT/UPSERT RLS edge cases while retaining role checks.
create or replace function public.save_late_fee_policy(
 p_org_id uuid,
 p_grace_days integer,
 p_fee_type text,
 p_fee_value numeric,
 p_maximum_fee numeric default null
)
returns jsonb
language plpgsql
security definer
set search_path=''
as $function$
declare
 v_user uuid:=auth.uid();
begin
 if v_user is null then raise exception 'Sessão inválida.'; end if;
 if not private.has_org_role(p_org_id,array['owner','admin','manager','finance']) then
  raise exception 'Sem permissão para configurar multas desta organização.';
 end if;
 if p_grace_days is null or p_grace_days<0 or p_grace_days>365 then
  raise exception 'A tolerância deve estar entre 0 e 365 dias.';
 end if;
 if p_fee_type not in ('percentage','fixed') then
  raise exception 'Tipo de multa inválido.';
 end if;
 if p_fee_value is null or p_fee_value<0 or (p_fee_type='percentage' and p_fee_value>100) then
  raise exception 'O valor da multa não é válido.';
 end if;
 if p_maximum_fee is not null and p_maximum_fee<0 then
  raise exception 'O tecto da multa não pode ser negativo.';
 end if;
 insert into public.late_fee_policies(org_id,grace_days,fee_type,fee_value,maximum_fee,updated_by,updated_at)
 values(p_org_id,p_grace_days,p_fee_type,p_fee_value,p_maximum_fee,v_user,now())
 on conflict(org_id) do update set
  grace_days=excluded.grace_days,
  fee_type=excluded.fee_type,
  fee_value=excluded.fee_value,
  maximum_fee=excluded.maximum_fee,
  updated_by=excluded.updated_by,
  updated_at=excluded.updated_at;
 return jsonb_build_object('success',true,'org_id',p_org_id,'grace_days',p_grace_days,'fee_type',p_fee_type,'fee_value',p_fee_value,'maximum_fee',p_maximum_fee);
end;
$function$;
revoke all on function public.save_late_fee_policy(uuid,integer,text,numeric,numeric) from public,anon;
grant execute on function public.save_late_fee_policy(uuid,integer,text,numeric,numeric) to authenticated;
notify pgrst,'reload schema';
