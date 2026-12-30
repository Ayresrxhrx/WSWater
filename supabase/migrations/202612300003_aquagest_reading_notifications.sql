create or replace function private.notify_reader_after_reading()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 insert into public.notifications(org_id,user_id,channel,title,body)
 values(new.org_id,new.created_by,'in_app','Leitura registada','A leitura foi guardada. Consumo calculado: '||new.consumption_m3||' m³.');
 return new;
end;
$$;
revoke all on function private.notify_reader_after_reading() from public;
drop trigger if exists meter_readings_notify_reader on public.meter_readings;
create trigger meter_readings_notify_reader after insert on public.meter_readings
for each row execute function private.notify_reader_after_reading();
