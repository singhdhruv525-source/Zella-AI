-- a planted fault for tests/lib/plant.sh (isolated copies only): every offset from UTC reads as none
create or replace function public.zella_utc_offset(p_at timestamptz, p_tz text) returns text language sql stable set search_path = '' as $$ select '+00:00' $$;
