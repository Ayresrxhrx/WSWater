insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('meter-reading-photos','meter-reading-photos',false,10485760,array['image/jpeg','image/png','image/webp','image/heic'])
on conflict(id) do update set public=false,file_size_limit=10485760,allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists aquagest_reading_photos_select on storage.objects;
create policy aquagest_reading_photos_select on storage.objects for select to authenticated
using(bucket_id='meter-reading-photos' and private.has_org_role((storage.foldername(name))[1]::uuid,null));
drop policy if exists aquagest_reading_photos_insert on storage.objects;
create policy aquagest_reading_photos_insert on storage.objects for insert to authenticated
with check(bucket_id='meter-reading-photos' and private.has_org_role((storage.foldername(name))[1]::uuid,array['owner','admin','manager','reader']));
drop policy if exists aquagest_reading_photos_delete on storage.objects;
create policy aquagest_reading_photos_delete on storage.objects for delete to authenticated
using(bucket_id='meter-reading-photos' and private.has_org_role((storage.foldername(name))[1]::uuid,array['owner','admin','manager']));
