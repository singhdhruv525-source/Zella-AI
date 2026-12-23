-- Exact rollback of sql/zella_google_profile_token_kept.sql: drops its two functions (nothing else was changed; the tokens kept
-- meanwhile stay). ROLLBACK_DRIFT, changing nothing, when one is not that file's version. Roll the Review Replies workflow
-- back first, and this before sql/rollback/zella_google_profile_sign_in_rollback.sql. Read committed only, under the
-- zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
begin
  for f in select * from (values ('public.zella_google_profile_token_rotated(uuid,uuid,text,text)', 'ed67e5eae34ccdd5c7557736fdc4e4b3'),
      ('public.zella_google_profile_token_refused(uuid,uuid,text)', 'a02c961db550c997dcfd1cdbca27bda5')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', f.sig;
    end if;
  end loop;
end $$;
drop function if exists public.zella_google_profile_token_rotated(uuid, uuid, text, text);
drop function if exists public.zella_google_profile_token_refused(uuid, uuid, text);
commit;
