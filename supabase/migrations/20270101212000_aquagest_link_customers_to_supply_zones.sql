alter table public.customers add column if not exists zone_id uuid;
do $$ begin
 if not exists(select 1 from pg_constraint where conname='customers_zone_id_fkey') then
  alter table public.customers add constraint customers_zone_id_fkey foreign key(zone_id) references public.supply_zones(id) on delete set null;
 end if;
end $$;
create index if not exists customers_org_zone_idx on public.customers(org_id,zone_id);
create or replace function private.validate_customer_supply_zone()
returns trigger language plpgsql set search_path='' as $$
begin
 if new.zone_id is not null and not exists(select 1 from public.supply_zones z where z.id=new.zone_id and z.org_id=new.org_id) then
  raise exception 'A zona seleccionada não pertence à organização deste cliente.';
 end if;
 return new;
end $$;
drop trigger if exists customers_validate_supply_zone on public.customers;
create trigger customers_validate_supply_zone before insert or update of zone_id,org_id on public.customers for each row execute function private.validate_customer_supply_zone();
notify pgrst,'reload schema';
