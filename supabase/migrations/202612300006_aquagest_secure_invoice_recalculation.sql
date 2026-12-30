drop function if exists private.create_invoice_from_reading(uuid,uuid,uuid,numeric,numeric,numeric,numeric,jsonb,numeric);
create or replace function private.create_invoice_from_reading(p_reading_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare
 v_reading public.meter_readings%rowtype; v_customer public.customers%rowtype; v_tariff public.tariffs%rowtype;
 v_sub numeric(14,2); v_tax numeric(14,2); v_total numeric(14,2); v_variable numeric(14,2); v_invoice uuid; v_role text;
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
 v_sub:=round(v_variable+v_tariff.fixed_fee,2); v_tax:=round(v_sub*v_tariff.tax_rate/100,2); v_total:=v_sub+v_tax;
 insert into public.invoices(org_id,customer_id,reading_id,issue_date,due_date,consumption_m3,subtotal,tax_amount,total_amount,balance_due,currency_code,status,tariff_snapshot)
 values(v_reading.org_id,v_customer.id,v_reading.id,v_reading.read_at::date,v_reading.read_at::date+15,v_reading.consumption_m3,v_sub,v_tax,v_total,v_total,'MZN','issued',
 jsonb_build_object('tariff_id',v_tariff.id,'tariff_name',v_tariff.name,'price_per_m3',v_tariff.price_per_m3,'fixed_fee',v_tariff.fixed_fee,'tax_rate',v_tariff.tax_rate,'calculated_at',now()))
 returning id into v_invoice;
 insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total)
 values(v_reading.org_id,v_invoice,'Consumo de água',v_reading.consumption_m3,
 case when v_reading.consumption_m3=0 then 0 else round(v_variable/v_reading.consumption_m3,4) end,round(v_variable,2));
 if v_tariff.fixed_fee>0 then
  insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total)
  values(v_reading.org_id,v_invoice,'Taxa fixa',1,v_tariff.fixed_fee,v_tariff.fixed_fee);
 end if;
 if v_customer.user_id is not null then
  insert into public.notifications(org_id,customer_id,user_id,channel,title,body)
  values(v_reading.org_id,v_customer.id,v_customer.user_id,'in_app','Leitura e factura disponíveis','Consumo: '||v_reading.consumption_m3||' m³. Total a pagar: '||v_total||' MT.');
 end if;
 if v_customer.phone is not null and length(trim(v_customer.phone))>0 then
  insert into public.notifications(org_id,customer_id,channel,title,body,phone_number)
  values(v_reading.org_id,v_customer.id,'sms','Leitura e factura','Consumo: '||v_reading.consumption_m3||' m³. Total a pagar: '||v_total||' MT.',v_customer.phone);
 end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details)
 values(v_reading.org_id,auth.uid(),'invoice.issued_from_reading','invoices',v_invoice,jsonb_build_object('reading_id',p_reading_id,'consumption_m3',v_reading.consumption_m3,'total',v_total));
 return jsonb_build_object('invoice_id',v_invoice,'subtotal',v_sub,'tax_amount',v_tax,'invoice_total',v_total);
end;
$$;
revoke all on function private.create_invoice_from_reading(uuid) from public;
grant execute on function private.create_invoice_from_reading(uuid) to authenticated;

create or replace function public.register_meter_reading(
 p_meter_id uuid,p_current_reading numeric,p_read_at timestamptz default now(),p_photo_path text default null,
 p_latitude double precision default null,p_longitude double precision default null,p_notes text default null
) returns jsonb language plpgsql security invoker set search_path=''
as $$
declare v_meter public.meters%rowtype; v_prev numeric(14,3); v_usage numeric(14,3); v_reading uuid; v_result jsonb; v_role text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_meter from public.meters where id=p_meter_id for update;
 if not found then raise exception 'Contador não encontrado.'; end if;
 select role into v_role from public.organization_members where org_id=v_meter.org_id and user_id=auth.uid();
 if v_role is null or v_role not in ('owner','admin','manager','reader') then raise exception 'Sem permissão para registar leituras.'; end if;
 if v_meter.status<>'active' then raise exception 'O contador não está activo.'; end if;
 select current_reading into v_prev from public.meter_readings where meter_id=p_meter_id and status<>'rejected' order by read_at desc,created_at desc limit 1;
 if v_prev is null then v_prev:=v_meter.initial_reading; end if;
 if p_current_reading is null or p_current_reading<v_prev then raise exception 'A leitura actual não pode ser inferior à anterior (%).',v_prev; end if;
 v_usage:=p_current_reading-v_prev;
 insert into public.meter_readings(org_id,meter_id,customer_id,previous_reading,current_reading,consumption_m3,read_at,photo_path,latitude,longitude,notes,status,created_by)
 values(v_meter.org_id,v_meter.id,v_meter.customer_id,v_prev,p_current_reading,v_usage,coalesce(p_read_at,now()),p_photo_path,p_latitude,p_longitude,p_notes,'submitted',auth.uid())
 returning id into v_reading;
 v_result:=private.create_invoice_from_reading(v_reading);
 return jsonb_build_object('reading_id',v_reading,'invoice_id',v_result->'invoice_id','previous_reading',v_prev,'current_reading',p_current_reading,'consumption_m3',v_usage,'subtotal',v_result->'subtotal','tax_amount',v_result->'tax_amount','invoice_total',v_result->'invoice_total');
end;
$$;
revoke all on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) from public;
grant execute on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) to authenticated;
