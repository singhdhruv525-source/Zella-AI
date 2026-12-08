-- Zella Voice: undoes sql/zella_erase_customer_qualification.sql exactly. zella_erase_customer goes back to the version
-- that file patched (production's cb3dea72..., or the #215, #223 or #215 with #223 version), with its owner and grants
-- (CREATE OR REPLACE keeps both); no row changes, and customers erased in between stay erased. Note: the restored
-- version sets customers.qualification to null, so erasures fail again with a not-null violation on production.
-- Refuses (ROLLBACK_DRIFT) if the function changed since; safe to run twice (a restored version is left as it is).
-- Runs at read committed only and takes the schema change lock first. Run it before rolling back
-- sql/zella_customer_erasure_hold.sql, sql/zella_erase_customer_resolution_note.sql or sql/zella_privacy_retention.sql,
-- with the owner's approval (NN-4, NN-10). Rules: DB-4, NN-10.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  old_text constant text := $o$metadata = '{}'::jsonb, qualification = '{}'::jsonb, do_not_contact = true$o$;
  new_text constant text := $n$metadata = '{}'::jsonb, qualification = null, do_not_contact = true$n$;
  -- this file's version -> the version before it
  known constant jsonb := jsonb_build_object(
    'ba909e6c5fb325f92c7e943739f322c8', 'cb3dea72734a983fefb44551d09f95fe',
    '358e371d1c5114fc5d0817ef43749387', '389b0421fde19766c8f8223e27aeec5b',
    '5bdfe8bea4e0ab27d041e022aa145540', '20720c3001195bfe73048d05f74b2252',
    '3d9807c5e2bfdf797159b1d2a67ec0e9', '7c5d2561f8db45f9f7adcee5d1d054c6');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f);
  v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already rolled back
  if not known ? v then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erase_customer(uuid,uuid) definition';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_erase_customer definition'; end if;
  execute d;
end $$;
commit;
