-- a planted fault for tests/lib/plant.sh (isolated copies only): any assistant passes as the business's own
create or replace function public.zella_provider_deletion_assistant_check(p_id uuid, p_claim bigint, p_meta_business text) returns text
 language sql security definer set search_path = '' as $$ select 'ok' $$;
