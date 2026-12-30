-- Allow first-response SLA alerts and configurable automation action defaults.
create or replace function public.collect_aquagest_automation_events()
returns integer language plpgsql security definer set search_path=''
as $$
declare r record; e record; v_count integer:=0; v_low_pct numeric;
begin
 if coalesce(auth.role(),'postgres') not in ('postgres','service_role') then
  raise exception 'Apenas o agendador do sistema pode recolher eventos';
 end if;
 for r in select * from public.automation_rules where is_active=true order by org_id,created_at
 loop
  if r.trigger_key='quality_non_compliant' then
   for e in select id,sample_code,status,sampled_at,asset_id from public.water_quality_samples
    where org_id=r.org_id and status='non_compliant' order by sampled_at desc limit 100
   loop
    if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'water_quality_samples:'||e.id::text,
      jsonb_build_object('source_table','water_quality_samples','source_id',e.id,'title','Qualidade da água fora dos limites','description','A amostra '||e.sample_code||' foi avaliada fora dos limites configurados.','sample_code',e.sample_code,'asset_id',e.asset_id)) then v_count:=v_count+1; end if;
   end loop;
  elsif r.trigger_key='case_overdue' then
   for e in select id,case_number,subject,priority,first_response_due_at,customer_id
    from public.customer_service_cases
    where org_id=r.org_id and first_response_at is null and first_response_due_at<now()
      and status in ('open','assigned','in_progress','waiting_customer')
    order by first_response_due_at limit 100
   loop
    if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'customer_service_cases:first_response:'||e.id::text,
      jsonb_build_object('source_table','customer_service_cases','source_id',e.id,'customer_id',e.customer_id,'title','Primeira resposta fora do SLA','description','O caso '||e.case_number||' — '||e.subject||' ainda não recebeu primeira resposta dentro do prazo configurado.','priority',e.priority,'sla_stage','first_response','due_at',e.first_response_due_at)) then v_count:=v_count+1; end if;
   end loop;
   for e in select id,case_number,subject,priority,due_at,customer_id from public.customer_service_cases
    where org_id=r.org_id and due_at<now() and status in ('open','assigned','in_progress','waiting_customer')
    order by due_at limit 100
   loop
    if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'customer_service_cases:'||e.id::text,
      jsonb_build_object('source_table','customer_service_cases','source_id',e.id,'customer_id',e.customer_id,'title','Atendimento fora do SLA','description','O caso '||e.case_number||' — '||e.subject||' ultrapassou o prazo configurado.','due_at',e.due_at,'priority',e.priority,'sla_stage','resolution')) then v_count:=v_count+1; end if;
   end loop;
  elsif r.trigger_key='work_order_overdue' then
   for e in select id,code,title,priority,due_at,asset_id,assigned_to from public.work_orders
    where org_id=r.org_id and due_at<now() and status in ('open','assigned','in_progress') order by due_at limit 100
   loop
    if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'work_orders:'||e.id::text,
      jsonb_build_object('source_table','work_orders','source_id',e.id,'asset_id',e.asset_id,'assigned_to',e.assigned_to,'title','Ordem de trabalho atrasada','description','A ordem '||e.code||' — '||e.title||' ultrapassou o prazo.','due_at',e.due_at,'priority',e.priority)) then v_count:=v_count+1; end if;
   end loop;
  elsif r.trigger_key='invoice_overdue' then
   for e in select id,invoice_number,customer_id,due_date,balance_due from public.invoices
    where org_id=r.org_id and due_date<current_date and balance_due>0 and status in ('issued','partially_paid','overdue')
    order by due_date limit 100
   loop
    if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'invoices:'||e.id::text,
      jsonb_build_object('source_table','invoices','source_id',e.id,'customer_id',e.customer_id,'title','Factura em atraso','description','A factura '||e.invoice_number||' tem saldo em dívida de '||e.balance_due||' MT.','due_date',e.due_date,'balance_due',e.balance_due)) then v_count:=v_count+1; end if;
   end loop;
  elsif r.trigger_key='reservoir_low' then
   select coalesce(s.reservoir_low_pct,20) into v_low_pct from public.organizations o
    left join public.operational_alert_settings s on s.org_id=o.id where o.id=r.org_id;
   for e in select distinct on(rr.asset_id) rr.id,rr.asset_id,rr.volume_m3,rr.measured_at,a.name,a.capacity_m3
    from public.reservoir_readings rr join public.assets a on a.id=rr.asset_id and a.org_id=rr.org_id
    where rr.org_id=r.org_id and rr.volume_m3 is not null and a.capacity_m3>0
    order by rr.asset_id,rr.measured_at desc
   loop
    if (e.volume_m3/e.capacity_m3*100)<=coalesce(v_low_pct,20) then
     if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'reservoir_readings:'||e.id::text,
      jsonb_build_object('source_table','reservoir_readings','source_id',e.id,'asset_id',e.asset_id,'title','Nível baixo no reservatório','description','O reservatório '||e.name||' está a '||round(e.volume_m3/e.capacity_m3*100,1)||'% da capacidade.','level_percent',round(e.volume_m3/e.capacity_m3*100,1))) then v_count:=v_count+1; end if;
    end if;
   end loop;
  elsif r.trigger_key='stock_below_minimum' then
   for e in select id,sku,name,quantity,minimum_quantity from public.inventory_items
    where org_id=r.org_id and quantity<minimum_quantity order by name limit 100
   loop
    if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'inventory_items:'||e.id::text,
      jsonb_build_object('source_table','inventory_items','source_id',e.id,'title','Stock abaixo do mínimo','description','O artigo '||e.name||' ('||e.sku||') está abaixo do nível mínimo.','quantity',e.quantity,'minimum_quantity',e.minimum_quantity)) then v_count:=v_count+1; end if;
   end loop;
  elsif r.trigger_key='vehicle_service_due' then
   for e in select id,vehicle_code,registration_number,next_service_date,odometer_km from public.fleet_vehicles
    where org_id=r.org_id and next_service_date<=current_date+30 and status not in ('inactive','retired')
    order by next_service_date limit 100
   loop
    if private.queue_aquagest_automation_once(r.org_id,r.id,r.trigger_key,r.action_key,
      'fleet_vehicles:'||e.id::text,
      jsonb_build_object('source_table','fleet_vehicles','source_id',e.id,'title','Revisão de viatura próxima','description','A viatura '||e.registration_number||' tem revisão prevista para '||e.next_service_date||'.','vehicle_id',e.id,'next_service_date',e.next_service_date,'odometer_km',e.odometer_km)) then v_count:=v_count+1; end if;
   end loop;
  end if;
 end loop;
 return v_count;
end;
$$;
revoke execute on function public.collect_aquagest_automation_events() from public,anon,authenticated;
grant execute on function public.collect_aquagest_automation_events() to service_role;

create or replace function public.process_aquagest_automation_runs(p_org_id uuid default null)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare r record; cfg jsonb; v_recipient text; v_body text; v_title text; v_count integer:=0; v_failed integer:=0;
 v_order_id uuid; v_asset_id uuid; v_priority text; v_assigned_to uuid; v_due_at timestamptz;
begin
 if coalesce(auth.role(),'postgres') not in ('postgres','service_role') then
  raise exception 'Apenas o processador do sistema pode executar automações';
 end if;
 for r in select ar.* from public.automation_runs ar
  where ar.status='queued' and (p_org_id is null or ar.org_id=p_org_id)
  order by ar.created_at for update skip locked limit 100
 loop
  update public.automation_runs set status='running' where id=r.id;
  select coalesce(config,'{}'::jsonb) into cfg from public.automation_rules where id=r.rule_id;
  v_title:=coalesce(nullif(r.payload->>'title',''),nullif(cfg->>'title',''),r.trigger_key);
  v_body:=coalesce(nullif(r.payload->>'description',''),nullif(cfg->>'body',''),v_title);
  v_order_id:=null;
  begin
   if r.action_key='create_in_app_alert' then
    insert into public.notifications(org_id,channel,title,body,status)
    values(r.org_id,'in_app',v_title,v_body,'queued');
   elsif r.action_key in ('queue_email','queue_sms') then
    v_recipient:=coalesce(nullif(r.payload->>'recipient_email',''),nullif(r.payload->>'recipient_phone',''),nullif(cfg->>'recipient',''));
    if v_recipient is null then raise exception 'Regra sem destinatário definido no evento ou na configuração'; end if;
    insert into public.communication_outbox(org_id,channel,recipient,subject,body,status,scheduled_at)
    values(r.org_id,case when r.action_key='queue_email' then 'email' else 'sms' end,v_recipient,
      case when r.action_key='queue_email' then coalesce(cfg->>'subject',v_title) else null end,
      v_body,'queued',now());
   elsif r.action_key='create_work_order' then
    v_asset_id:=coalesce(nullif(r.payload->>'asset_id','')::uuid,nullif(cfg->>'asset_id','')::uuid);
    v_priority:=coalesce(nullif(r.payload->>'priority',''),nullif(cfg->>'priority',''),'normal');
    v_assigned_to:=coalesce(nullif(r.payload->>'assigned_to','')::uuid,nullif(cfg->>'assigned_to','')::uuid);
    v_due_at:=coalesce(nullif(r.payload->>'due_at','')::timestamptz,nullif(cfg->>'due_at','')::timestamptz);
    if v_asset_id is null then raise exception 'A regra precisa indicar um activo associado'; end if;
    if not exists(select 1 from public.assets a where a.id=v_asset_id and a.org_id=r.org_id) then
     raise exception 'Activo não pertence à organização do evento';
    end if;
    insert into public.work_orders(org_id,title,description,priority,asset_id,assigned_to,due_at,status)
    values(r.org_id,v_title,v_body,v_priority,v_asset_id,v_assigned_to,v_due_at,'open') returning id into v_order_id;
   else
    raise exception 'Acção de automação não suportada';
   end if;
   update public.automation_runs set status='completed',result=jsonb_build_object('processed_at',now(),'work_order_id',v_order_id),completed_at=now() where id=r.id;
   v_count:=v_count+1;
  exception when others then
   update public.automation_runs set status='failed',error_message=left(sqlerrm,1000),completed_at=now() where id=r.id;
   v_failed:=v_failed+1;
  end;
 end loop;
 return jsonb_build_object('completed',v_count,'failed',v_failed);
end;
$$;
revoke execute on function public.process_aquagest_automation_runs(uuid) from public,anon,authenticated;
grant execute on function public.process_aquagest_automation_runs(uuid) to service_role;
