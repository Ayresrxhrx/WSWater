create or replace function private.validate_meter_reading()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_meter public.meters%rowtype; v_previous numeric(14,3); v_previous_at timestamptz;
begin
 if auth.uid() is null or new.created_by<>auth.uid() then raise exception 'Leitura deve ser registada pelo utilizador autenticado.'; end if;
 select * into v_meter from public.meters where id=new.meter_id for update;
 if not found or v_meter.org_id<>new.org_id or v_meter.customer_id<>new.customer_id then raise exception 'Contador, cliente e organização não correspondem.'; end if;
 if v_meter.status<>'active' then raise exception 'O contador não está activo.'; end if;
 if not private.has_org_role(new.org_id,array['owner','admin','manager','reader']) then raise exception 'Sem permissão para registar leituras.'; end if;
 select current_reading,read_at into v_previous,v_previous_at from public.meter_readings
 where meter_id=new.meter_id and status<>'rejected' order by read_at desc,created_at desc limit 1;
 if v_previous is null then v_previous:=v_meter.initial_reading; end if;
 if new.current_reading<v_previous then raise exception 'A leitura actual não pode ser inferior à leitura anterior (%).',v_previous; end if;
 if v_previous_at is not null and new.read_at<v_previous_at then raise exception 'A data da leitura não pode ser anterior à última leitura registada.'; end if;
 new.previous_reading:=v_previous;
 new.consumption_m3:=new.current_reading-v_previous;
 return new;
end;
$$;
revoke all on function private.validate_meter_reading() from public;
drop trigger if exists meter_readings_validate on public.meter_readings;
create trigger meter_readings_validate before insert on public.meter_readings
for each row execute function private.validate_meter_reading();

create or replace function private.auto_invoice_after_reading()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 perform private.create_invoice_from_reading(new.id);
 return new;
end;
$$;
revoke all on function private.auto_invoice_after_reading() from public;
drop trigger if exists meter_readings_auto_invoice on public.meter_readings;
create trigger meter_readings_auto_invoice after insert on public.meter_readings
for each row execute function private.auto_invoice_after_reading();

create or replace function public.register_meter_reading(
 p_meter_id uuid,p_current_reading numeric,p_read_at timestamptz default now(),p_photo_path text default null,
 p_latitude double precision default null,p_longitude double precision default null,p_notes text default null
) returns jsonb language plpgsql security invoker set search_path=''
as $$
declare v_meter public.meters%rowtype; v_previous numeric(14,3); v_reading uuid; v_invoice public.invoices%rowtype; v_role text;
begin
 if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
 select * into v_meter from public.meters where id=p_meter_id for update;
 if not found then raise exception 'Contador não encontrado.'; end if;
 select role into v_role from public.organization_members where org_id=v_meter.org_id and user_id=auth.uid();
 if v_role is null or v_role not in ('owner','admin','manager','reader') then raise exception 'Sem permissão para registar leituras.'; end if;
 select current_reading into v_previous from public.meter_readings where meter_id=p_meter_id and status<>'rejected' order by read_at desc,created_at desc limit 1;
 if v_previous is null then v_previous:=v_meter.initial_reading; end if;
 if p_current_reading is null or p_current_reading<v_previous then raise exception 'A leitura actual não pode ser inferior à anterior (%).',v_previous; end if;
 insert into public.meter_readings(org_id,meter_id,customer_id,previous_reading,current_reading,consumption_m3,read_at,photo_path,latitude,longitude,notes,status,created_by)
 values(v_meter.org_id,v_meter.id,v_meter.customer_id,v_previous,p_current_reading,p_current_reading-v_previous,coalesce(p_read_at,now()),p_photo_path,p_latitude,p_longitude,p_notes,'submitted',auth.uid())
 returning id into v_reading;
 select * into v_invoice from public.invoices where reading_id=v_reading;
 if not found then raise exception 'A factura não foi gerada para a leitura.'; end if;
 return jsonb_build_object('reading_id',v_reading,'invoice_id',v_invoice.id,'previous_reading',v_previous,'current_reading',p_current_reading,'consumption_m3',p_current_reading-v_previous,'subtotal',v_invoice.subtotal,'tax_amount',v_invoice.tax_amount,'invoice_total',v_invoice.total_amount);
end;
$$;
revoke all on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) from public;
grant execute on function public.register_meter_reading(uuid,numeric,timestamptz,text,double precision,double precision,text) to authenticated;
