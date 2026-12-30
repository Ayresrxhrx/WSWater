create policy organizations_insert_authenticated on public.organizations for insert to authenticated with check(auth.uid() is not null);
create or replace function private.add_org_owner() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 insert into public.organization_members(org_id,user_id,role) values(new.id,auth.uid(),'owner');
 insert into public.profiles(id,full_name) values(auth.uid(),coalesce(auth.jwt()->'user_metadata'->>'full_name','')) on conflict(id) do update set full_name=excluded.full_name;
 return new;
end; $$;
revoke all on function private.add_org_owner() from public;
drop trigger if exists organizations_add_owner on public.organizations;
create trigger organizations_add_owner after insert on public.organizations for each row execute function private.add_org_owner();

create or replace function public.create_organization_for_current_user(p_name text) returns uuid language plpgsql security invoker set search_path='' as $$
declare v_id uuid; v_slug text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 if length(trim(coalesce(p_name,'')))<2 then raise exception 'Indica o nome da organização.'; end if;
 v_slug:=lower(regexp_replace(trim(p_name),'[^a-zA-Z0-9]+','-','g'))||'-'||substr(replace(gen_random_uuid()::text,'-',''),1,6);
 insert into public.organizations(name,slug) values(trim(p_name),v_slug) returning id into v_id;
 return v_id;
end; $$;
revoke all on function public.create_organization_for_current_user(text) from public;
grant execute on function public.create_organization_for_current_user(text) to authenticated;

create or replace function public.register_meter_reading(p_meter_id uuid,p_current_reading numeric,p_read_at timestamptz default now(),p_photo_path text default null,p_latitude double precision default null,p_longitude double precision default null,p_notes text default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v_meter public.meters%rowtype; v_customer public.customers%rowtype; v_tariff public.tariffs%rowtype; v_prev numeric(14,3); v_usage numeric(14,3); v_sub numeric(14,2); v_tax numeric(14,2); v_total numeric(14,2); v_reading uuid; v_invoice uuid; v_role text;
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
 select * into v_customer from public.customers where id=v_meter.customer_id;
 if v_customer.tariff_id is null then raise exception 'Associe um tarifário ao cliente antes de registar a leitura.'; end if;
 select * into v_tariff from public.tariffs where id=v_customer.tariff_id and org_id=v_meter.org_id and active and valid_from<=coalesce(p_read_at::date,current_date) and (valid_to is null or valid_to>=coalesce(p_read_at::date,current_date));
 if not found then raise exception 'Não existe tarifário activo e válido para este cliente.'; end if;
 if exists(select 1 from public.tariff_tiers where tariff_id=v_tariff.id) then
  select coalesce(sum(greatest(0,least(v_usage,coalesce(range_to,v_usage))-range_from)*price_per_m3),0) into v_sub from public.tariff_tiers where tariff_id=v_tariff.id and v_usage>range_from;
 else v_sub:=v_usage*v_tariff.price_per_m3; end if;
 v_sub:=round(v_sub+v_tariff.fixed_fee,2); v_tax:=round(v_sub*v_tariff.tax_rate/100,2); v_total:=v_sub+v_tax;
 insert into public.meter_readings(org_id,meter_id,customer_id,previous_reading,current_reading,consumption_m3,read_at,photo_path,latitude,longitude,notes,status,created_by)
 values(v_meter.org_id,v_meter.id,v_customer.id,v_prev,p_current_reading,v_usage,coalesce(p_read_at,now()),p_photo_path,p_latitude,p_longitude,p_notes,'submitted',auth.uid()) returning id into v_reading;
 insert into public.invoices(org_id,customer_id,reading_id,issue_date,due_date,consumption_m3,subtotal,tax_amount,total_amount,balance_due,currency_code,status,tariff_snapshot)
 values(v_meter.org_id,v_customer.id,v_reading,coalesce(p_read_at::date,current_date),coalesce(p_read_at::date,current_date)+15,v_usage,v_sub,v_tax,v_total,v_total,'MZN','issued',jsonb_build_object('tariff_id',v_tariff.id,'tariff_name',v_tariff.name,'price_per_m3',v_tariff.price_per_m3,'fixed_fee',v_tariff.fixed_fee,'tax_rate',v_tariff.tax_rate,'calculated_at',now())) returning id into v_invoice;
 insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total) values(v_meter.org_id,v_invoice,'Consumo de água',v_usage,v_tariff.price_per_m3,round(v_usage*v_tariff.price_per_m3,2));
 if v_tariff.fixed_fee>0 then insert into public.invoice_items(org_id,invoice_id,description,quantity,unit_price,line_total) values(v_meter.org_id,v_invoice,'Taxa fixa',1,v_tariff.fixed_fee,v_tariff.fixed_fee); end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details) values(v_meter.org_id,auth.uid(),'meter_reading.registered','meter_readings',v_reading,jsonb_build_object('meter_id',p_meter_id,'consumption_m3',v_usage,'invoice_id',v_invoice,'invoice_total',v_total));
 if v_customer.user_id is not null then insert into public.notifications(org_id,customer_id,user_id,channel,title,body) values(v_meter.org_id,v_customer.id,v_customer.user_id,'in_app','Leitura registada','Consumo registado: '||v_usage||' m³. Valor calculado: '||v_total||' MT.'); end if;
 if v_customer.phone is not null and length(trim(v_customer.phone))>0 then insert into public.notifications(org_id,customer_id,channel,title,body,phone_number) values(v_meter.org_id,v_customer.id,'sms','Leitura e consumo','Consumo: '||v_usage||' m³. Valor calculado: '||v_total||' MT.',v_customer.phone); end if;
 return jsonb_build_object('reading_id',v_reading,'invoice_id',v_invoice,'previous_reading',v_prev,'current_reading',p_current_reading,'consumption_m3',v_usage,'subtotal',v_sub,'tax_amount',v_tax,'invoice_total',v_total);
end; $$;
revoke all on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) from public;
grant execute on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) to authenticated;

create or replace function public.record_payment(p_customer_id uuid,p_invoice_id uuid,p_amount numeric,p_payment_method text,p_reference text default null)
returns uuid language plpgsql security invoker set search_path='' as $$
declare v_org uuid; v_invoice public.invoices%rowtype; v_id uuid; v_role text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select org_id into v_org from public.customers where id=p_customer_id;
 if v_org is null then raise exception 'Cliente não encontrado.'; end if;
 select role into v_role from public.organization_members where org_id=v_org and user_id=auth.uid();
 if v_role is null or v_role not in ('owner','admin','manager','finance','cashier') then raise exception 'Sem permissão para registar pagamentos.'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'O valor deve ser positivo.'; end if;
 if p_invoice_id is not null then select * into v_invoice from public.invoices where id=p_invoice_id and customer_id=p_customer_id and org_id=v_org for update; if not found then raise exception 'Factura não encontrada.'; end if; if p_amount>v_invoice.balance_due then raise exception 'O pagamento excede o saldo da factura.'; end if; end if;
 insert into public.payments(org_id,customer_id,invoice_id,amount,payment_method,reference,received_by) values(v_org,p_customer_id,p_invoice_id,p_amount,p_payment_method,p_reference,auth.uid()) returning id into v_id;
 if p_invoice_id is not null then update public.invoices set balance_due=balance_due-p_amount,status=case when balance_due-p_amount<=0 then 'paid' else 'partially_paid' end where id=p_invoice_id; end if;
 insert into public.audit_log(org_id,actor_id,action,entity_table,entity_id,details) values(v_org,auth.uid(),'payment.recorded','payments',v_id,jsonb_build_object('amount',p_amount,'invoice_id',p_invoice_id));
 return v_id;
end; $$;
revoke all on function public.record_payment(uuid,uuid,numeric,text,text) from public;
grant execute on function public.record_payment(uuid,uuid,numeric,text,text) to authenticated;

drop policy if exists payments_insert_org on public.payments;
create policy payments_insert_finance on public.payments for insert to authenticated with check(private.has_org_role(org_id,array['owner','admin','manager','finance','cashier']));
drop policy if exists payments_update_org on public.payments;
create policy payments_update_finance on public.payments for update to authenticated using(private.has_org_role(org_id,array['owner','admin','manager','finance','cashier'])) with check(private.has_org_role(org_id,array['owner','admin','manager','finance','cashier']));
