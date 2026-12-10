-- Zella Voice: erasing a customer also scrubs customer_requests.resolution_note (PRV-5; CodeRabbit security fix,
-- PR #215).
--
-- WHY: zella_erase_customer (production's version from sql/zella_privacy_retention.sql, md5
-- cb3dea72734a983fefb44551d09f95fe) scrubs the descriptive columns of customer_requests from a fixed list
-- ('title', ..., 'resolution', ...), but the table's free text column is resolution_note, which staff write when they
-- resolve a request and which can hold personal details. It was left after an erasure.
-- WHAT: adds 'resolution_note' to that list; nothing else in the function changes. Request status, links and other
-- customers' and businesses' rows are untouched. It changes future erasures only: notes left by erasures already done
-- need a separate, owner approved clean up.
-- VERSION GUARD (DB-3): the function must be exactly production's version (cb3dea72...) or this file's
-- (389b0421fde19766c8f8223e27aeec5b), otherwise VERSION_MISMATCH and nothing changes.
-- ORDER: apply before sql/zella_customer_erasure_hold.sql (PR #223), which accepts this file's version.
-- SAFE TO RUN TWICE (DB-2): a second run finds this file's version (or #223's on top of it) and stops.
-- WHO CAN DO WHAT AFTER: unchanged (business owners and admins, with approval where the business needs it).
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));  -- 389b0421fde19766c8f8223e27aeec5b
-- TESTS: tests/erase_customer_resolution_note/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_resolution_note_rollback.sql restores the function exactly
-- (notes already scrubbed stay scrubbed). DEPLOY: database only, with the owner's approval (NN-4).
-- Rules: PRV-5, TEN-3, DB-1 to DB-4, QA-3.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  before_fields constant text := $fields$'resolution','contact_name'$fields$;
  after_fields constant text := $fields$'resolution','resolution_note','contact_name'$fields$;
  d text := pg_get_functiondef(f);
  patched constant text := '389b0421fde19766c8f8223e27aeec5b';
begin
  -- already applied: this file's version, or with sql/zella_customer_erasure_hold.sql (#223) applied on top of it
  if md5(d) in (patched, '7c5d2561f8db45f9f7adcee5d1d054c6') then return; end if;
  if md5(d) is distinct from 'cb3dea72734a983fefb44551d09f95fe' then
    raise exception 'VERSION_MISMATCH: expected zella_erase_customer from zella_privacy_retention.sql';
  end if;
  d := replace(d, before_fields, after_fields);
  if md5(d) <> patched then
    raise exception 'VERSION_MISMATCH: unexpected patched zella_erase_customer definition';
  end if;
  execute d;
end $$;
commit;
