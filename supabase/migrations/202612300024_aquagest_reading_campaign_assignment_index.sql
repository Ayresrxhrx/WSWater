-- Complete FK indexing for reader campaign assignments.
create index if not exists idx_reading_campaign_meters_org_id on public.reading_campaign_meters(org_id);
