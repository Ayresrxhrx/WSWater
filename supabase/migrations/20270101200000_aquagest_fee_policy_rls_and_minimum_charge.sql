-- RLS repair for finance policy editor and correct fixed-fee minimum billing.
drop policy if exists late_fee_policies_admin_insert on public.late_fee_policies;
drop policy if exists late_fee_policies_admin_update on public.late_fee_policies;
create policy late_fee_policies_admin_insert on public.late_fee_policies
 for insert to authenticated
 with check (private.has_org_role(org_id,array['owner','admin','manager','finance']));
create policy late_fee_policies_admin_update on public.late_fee_policies
 for update to authenticated
 using (private.has_org_role(org_id,array['owner','admin','manager','finance']))
 with check (private.has_org_role(org_id,array['owner','admin','manager','finance']));
create or replace function private.create_invoice_from_reading(p_reading_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare
 v_reading public.meter_readings%rowtype; v_customer public.customers%rowtype; v_tariff public.tariffs%rowtype;
 v_sub numeric(14,2); v_tax numeric(14,2); v_total numeric(14,2); v_variable numeric(14,2);
 v_minimum numeric(14,2); v_minimum_adjustment numeric(14,2); v_invoice uuid; v_role text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_reading from public.meter_readings where id=p_reading_id and created_by=auth.uid();
 if not found then raise exception 'Leitura não encontrada ou não pertence ao utilizador autenticado.'; end if;
 select role into v_role from public.organization_members where org_id=v_reading.org_id and user_id=auth.uid();
 if v_role is null or v_role not in ('owner','admin','manager','reader') then raise exception 'Sem permissão para facturar esta leitura.'; end if;
 if exists(select 1 from public.invoices where reading_id=p_reading_id) then raise exception 'Esta leitura já possui uma factura.'; end if;
 select * into v_customer from public.customers where id=v_reading.customer_id and org_id=v_reading.org_id;
 if not found or v_customer.tariff_id is null then raise exception 'Cliente sem tarifário associado.'; end if;
 select * into v_tariff from public.tariffs where id=v_customer.tariff_id and org_id=v_reading.org_id and active
 and valid_from<=v_reading.read_at::date and (valid_to is null or valid_to>=v_reading.read_at::date);
 if not found then raise exception 'Não existe tarifário activo e válido para esta leitura.'; end if;
 if exists(select 1 from public.tariff_tiers where tariff_id=v_tariff.id) then
  select coalesce(sum(greatest(0,least(v_reading.consumption_m3,coalesce(range_to,v_reading.consumption_m3))-range_from)*price_per_m3),0)
  into v_variable from public.tariff_tiers where tariff_id=v_tariff.id and v_reading.consumption_m3>range_from;
 else v_variable:=v_reading.consumption_m3*v_tariff.price_per_m3; end if;
 v_variable:=round(v_variable,2);
 v_minimum:=round(greatest(coalesce(v_tariff.fixed_fee,0),0),2);
 v_sub:=greatest(v_variable,v_minimum);
 v_minimum_adjustment:=greatest(v_sub-v_variable,0);
 v_tax:=round(v_sub*v_tariff.tax_rate/100,2);
 v_total:=v_sub+v_tax;
 insert into public.invoices(org_id,customer_id,reading_id,issue_date,due_date,consumption_m3,subtotal,tax_amount,total_amount,balance_due,currency_code,status,tariff_snapshot)
 values(v_reading.org_id,v_customer.id,v_reading.id,v_reading.read_at::date,v_reading.read_at::date+15,v_reading.consumption_m3,v_sub,v_tax,v_total,v_total,'MZN','issued',
 jsonb_build_object('tariff_id',v_tariff.id,'tariff_name',v_tariff.name,'price_per_m3',v_tariff.price_per_m3,'fixed_fee',v_minimum,'fixed_fee_mode','minimum_charge','variable_consumption_amount',v_variable,'minimum_adjustment',v_minimum_adjustment,'tax_rate',v_tariff.tax_rate,'calculated_at',now()))
 returning id into v_invoice;
 insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total)
 values(v_reading.org_id,v_invoice,'Consumo de água',v_reading.consumption_m3,
 case when v_reading.consumption_m3=0 then 0 else round(v_variable/v_reading.consumption_m3,4) end,v_variable);
 if v_minimum_adjustment>0 then
  insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total)
  values(v_reading.org_id,v_invoice,'Complemento até à taxa fixa mínima',1,v_minimum_adjustment,v_minimum_adjustment);
 end if;
 if v_customer.user_id is not null then
  insert into public.notifications(org_id,customer_id,user_id,channel,title,body)
  values(v_reading.org_id,v_customer.id,v_customer.user_id,'in_app','Leitura e factura disponíveis','Consumo: '||v_reading.consumption_m3||' m³. Valor de consumo: '||v_variable||' MT. Mínimo aplicável: '||v_minimum||' MT. Total a pagar: '||v_total||' MT.');
 end if;
 if v_customer.phone is not null and length(trim(v_customer.phone))>0 then
  insert into public.notifications(org_id,customer_id,channel,title,body,phone_number)
  values(v_reading.org_id,v_customer.id,'sms','Leitura e factura','Consumo: '||v_reading.consumption_m3||' m³. Total a pagar: '||v_total||' MT.',v_customer.phone);
 end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_reading.org_id,auth.uid(),'invoice.issued_from_reading','invoices',v_invoice,jsonb_build_object('reading_id',p_reading_id,'consumption_m3',v_reading.consumption_m3,'variable_amount',v_variable,'minimum_charge',v_minimum,'minimum_adjustment',v_minimum_adjustment,'subtotal',v_sub,'tax_amount',v_tax,'total',v_total));
 return jsonb_build_object('invoice_id',v_invoice,'subtotal',v_sub,'tax_amount',v_tax,'invoice_total',v_total,'variable_amount',v_variable,'minimum_charge',v_minimum,'minimum_adjustment',v_minimum_adjustment);
end;
$function$;
notify pgrst,'reload schema';
