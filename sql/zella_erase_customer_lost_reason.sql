-- Zella Voice: erasing a customer also clears customers.lost_reason (owner decision D-135, 5 Dec 2026; PRV-5).
--
-- PURPOSE: lost_reason is free text staff write when a lead is marked lost (zella_set_lead_stage), so it can hold
-- personal details (PRV-2). zella_erase_customer cleared the customer's name, numbers, notes and qualification answers
-- but left lost_reason. The owner decided (D-135) that erasure clears it too.
-- WHAT: in zella_erase_customer only, the customers update also sets lost_reason = null (the column is nullable and has
-- no default). lost_at, lead_stage and every other column stay as they are. No table, grant, owner or row changes when
-- applied; customers erased before this file keep their lost_reason (a separate, owner approved clean up if wanted).
-- VERSION GUARD (DB-3): the function must be one of PR #680's versions (sql/zella_erase_customer_qualification.sql),
-- found by md5, or this file's matching version (already applied, nothing changes); otherwise VERSION_MISMATCH and
-- nothing changes:
--   #680 on production's version                    ba909e6c5fb325f92c7e943739f322c8 -> 10a0c8c72a742121f30d39cdeede5c35
--   #680 with #215 (resolution note)                358e371d1c5114fc5d0817ef43749387 -> 2970037ddd43de9697b76db73e8f5d44
--   #680 with #223 (legal hold)                     5bdfe8bea4e0ab27d041e022aa145540 -> 580c04d202388b9e9f4e1b01f8e0730c
--   #680 with #215 and #223                         3d9807c5e2bfdf797159b1d2a67ec0e9 -> 6448460379d947aa784efe481b965caa
-- ORDER: right after sql/zella_erase_customer_qualification.sql (PR #680), which goes after #215, #231 and #223.
-- DEPENDENCIES: zella_erase_customer(uuid,uuid) at PR #680's version. Runs at read committed only and takes the schema
-- change lock first.
-- SAFE TO RUN TWICE (DB-2): a second run finds this file's version and stops.
-- WHO CAN DO WHAT AFTER: unchanged. Business owners and admins erase a customer of their own business (with a second
-- person's approval where the business has two); managers, staff, viewers and other businesses are refused.
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
--         -- 10a0c8c72a742121f30d39cdeede5c35 on production's version with #680
-- TESTS: tests/erase_customer_lost_reason/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_lost_reason_rollback.sql restores PR #680's version exactly;
-- run it before #680's rollback. Customers erased in between keep lost_reason cleared.
-- DEPLOY: database only, with the owner's approval (NN-4).
-- Rules: PRV-2, PRV-5, TEN-3, DB-1 to DB-4, DB-7, QA-3. Owner decision: D-135.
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
  old_text constant text := $o$qualification = '{}'::jsonb, do_not_contact = true$o$;
  new_text constant text := $n$qualification = '{}'::jsonb, lost_reason = null, do_not_contact = true$n$;
  known constant jsonb := jsonb_build_object(
    'ba909e6c5fb325f92c7e943739f322c8', '10a0c8c72a742121f30d39cdeede5c35',
    '358e371d1c5114fc5d0817ef43749387', '2970037ddd43de9697b76db73e8f5d44',
    '5bdfe8bea4e0ab27d041e022aa145540', '580c04d202388b9e9f4e1b01f8e0730c',
    '3d9807c5e2bfdf797159b1d2a67ec0e9', '6448460379d947aa784efe481b965caa');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f);
  v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if not known ? v then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is not a version this file was written for (apply sql/zella_erase_customer_qualification.sql first)';
  end if;
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the customers update was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_erase_customer definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored definition differs after the change'; end if;
end $$;
commit;
