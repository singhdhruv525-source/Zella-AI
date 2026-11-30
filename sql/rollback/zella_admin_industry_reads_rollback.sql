-- Undoes sql/zella_admin_industry_reads.sql: drops its three read only functions, only if each is exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). Nothing else is touched. Safe to run twice.
begin;
do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_attention_by_business()": "a11dc6259471f65cd1d67e3969ebc4f5",
  "public.zella_admin_industry_summary()": "da8f737b356f02271ff8df3f79747c2e",
  "public.zella_admin_happening_now(integer)": "9d0a3ef6b13fba79a12ea9ad91ef4a8a"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_industry_summary();
  drop function if exists public.zella_admin_happening_now(integer);
  drop function if exists public.zella_admin_attention_by_business();
  drop index if exists public.audit_logs_business_status_idx;
end $$;
commit;
