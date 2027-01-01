-- Preserve existing free-text categories in the new managed category catalog.
insert into public.inventory_categories(org_id,name)
select distinct i.org_id,trim(i.category) from public.inventory_items i
where nullif(trim(coalesce(i.category,'')),'') is not null
and not exists(select 1 from public.inventory_categories c where c.org_id=i.org_id and lower(c.name)=lower(trim(i.category)));
notify pgrst,'reload schema';
