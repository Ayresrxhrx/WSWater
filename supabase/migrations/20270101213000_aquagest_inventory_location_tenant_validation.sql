create or replace function private.validate_inventory_stock_location()
returns trigger language plpgsql set search_path='' as $$
begin
 if new.stock_location_id is not null and not exists(select 1 from public.stock_locations l where l.id=new.stock_location_id and l.org_id=new.org_id) then
  raise exception 'O armazém seleccionado não pertence à organização deste artigo.';
 end if;
 return new;
end $$;
drop trigger if exists inventory_items_validate_location on public.inventory_items;
create trigger inventory_items_validate_location before insert or update of stock_location_id,org_id on public.inventory_items for each row execute function private.validate_inventory_stock_location();
notify pgrst,'reload schema';
