-- Zella Voice: a customer erasure completes and clears the customer's qualification answers (PRV-5).
--
-- PURPOSE: on production, customers.qualification is jsonb NOT NULL DEFAULT '{}' (sql/baseline/01_tables.sql, captured
-- read only from production), but zella_erase_customer sets it to null. The update fails with a not-null violation and
-- rolls the whole erasure back, so no customer erasure can complete, directly or through
-- zella_fulfil_data_rights_request (a data subject request, PRV-5). Reproduced on the isolated build of production's
-- schema (tests/lib/build_live.sh). The column holds the customer's answers to the business's lead questions (personal
-- data, PRV-2), so it must be cleared, not kept.
-- WHAT: in zella_erase_customer only, "qualification = null" becomes "qualification = '{}'::jsonb", the column's own
-- default (no answers). Nothing else in the function, and no table, grant, owner or row, changes when applied.
-- VERSION GUARD (DB-3): the function must be one of these versions, each found by md5, or this file's matching version
-- (already applied, nothing changes); otherwise VERSION_MISMATCH and nothing changes:
--   production's (sql/zella_privacy_retention.sql)                   cb3dea72734a983fefb44551d09f95fe -> ba909e6c5fb325f92c7e943739f322c8
--   with sql/zella_erase_customer_resolution_note.sql (PR #215)      389b0421fde19766c8f8223e27aeec5b -> 358e371d1c5114fc5d0817ef43749387
--   with sql/zella_customer_erasure_hold.sql (PR #223)               20720c3001195bfe73048d05f74b2252 -> 5bdfe8bea4e0ab27d041e022aa145540
--   with both #215 and #223                                          7c5d2561f8db45f9f7adcee5d1d054c6 -> 3d9807c5e2bfdf797159b1d2a67ec0e9
-- ORDER: after production (sql/MANIFEST). When #215, #223 or sql/zella_erased_notes_cleanup.sql (PR #231) are applied in
-- the same deploy, apply them first and this file last: their guards accept only the versions without this fix.
-- DEPENDENCIES: zella_erase_customer(uuid,uuid). Runs at read committed only and takes the schema change lock first.
-- SAFE TO RUN TWICE (DB-2): a second run finds this file's version and stops.
-- WHO CAN DO WHAT AFTER: unchanged. Business owners and admins erase a customer of their own business (with a second
-- person's approval where the business has two); managers, staff, viewers and other businesses are refused.
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
--         -- ba909e6c5fb325f92c7e943739f322c8 on production's version
-- TESTS: tests/erase_customer_qualification/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_qualification_rollback.sql restores the function exactly;
-- run it before rolling back #223, #215 or sql/zella_privacy_retention.sql. Customers erased in between stay erased.
-- DEPLOY: database only, with the owner's approval (NN-4).
-- Rules: PRV-2, PRV-5, TEN-3, DB-1 to DB-4, DB-7, QA-3.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  old_text constant text := $o$metadata = '{}'::jsonb, qualification = null, do_not_contact = true$o$;
  new_text constant text := $n$metadata = '{}'::jsonb, qualification = '{}'::jsonb, do_not_contact = true$n$;
  known constant jsonb := jsonb_build_object(
    'cb3dea72734a983fefb44551d09f95fe', 'ba909e6c5fb325f92c7e943739f322c8',
    '389b0421fde19766c8f8223e27aeec5b', '358e371d1c5114fc5d0817ef43749387',
    '20720c3001195bfe73048d05f74b2252', '5bdfe8bea4e0ab27d041e022aa145540',
    '7c5d2561f8db45f9f7adcee5d1d054c6', '3d9807c5e2bfdf797159b1d2a67ec0e9');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f);
  v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if not known ? v then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is not a version this file was written for';
  end if;
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the qualification update was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_erase_customer definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored definition differs after the change'; end if;
end $$;
commit;
