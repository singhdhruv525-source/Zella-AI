-- Zella Voice: the renewal checkout read rule asks who is signed in once per query, not once per row (audit SB2, 22 Dec
-- 2026). Rules TEN-2 and SEC-8 (who may read what is unchanged), DB-3 (version guards).
-- Purpose: public.renewal_checkouts, policy renewal_checkouts_owner_read (SELECT, to authenticated: the business's active
-- owner). auth.uid() becomes (select auth.uid()), as every other rule in public, storage and realtime already has it
-- (production, read only, 22 Dec 2026: 50 of 544 rules use auth.uid(), this was the only bare one). Nobody gains or
-- loses anything: same role, same command, same test, no write rule before or after.
-- Replaces: that rule's condition, archived in zella_function_archive (signature 'policy public.renewal_checkouts.
-- renewal_checkouts_owner_read') as the exact ALTER POLICY statement that brings it back.
-- Version guard (DB-3): the rule is exactly production's (condition md5 0ad2c66130a96f681d7a54a44b9cb7c2) or already this
-- file's (with its archive); permissive, SELECT, to authenticated only, no check, row security on, and the only rule on
-- the table. Otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock.
-- Safe to run twice.
-- Needs, applied first: sql/zella_renewal_checkout.sql (it is).
-- Verify: tests/renewal_checkouts_policy_initplan/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_renewal_checkouts_policy_initplan_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
set local search_path = public;   -- the condition's text is read with these names

do $$
declare
  v record;
  sig constant text := 'policy public.renewal_checkouts.renewal_checkouts_owner_read';
  old_qual constant text := '0ad2c66130a96f681d7a54a44b9cb7c2';
  new_qual constant text := '45816580d36875841794a8c287b39a03';
  back text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regclass('public.renewal_checkouts') is null then
    raise exception 'VERSION_MISMATCH: renewal_checkouts is missing (apply sql/zella_renewal_checkout.sql first)';
  end if;
  lock table public.renewal_checkouts in access exclusive mode;   -- the rule can't change between the check and the change
  select p.*, md5(coalesce(p.qual, '')) as qual_md5,
         (select count(*) from pg_catalog.pg_policies o where o.schemaname = 'public' and o.tablename = 'renewal_checkouts') as rules,
         (select c.relrowsecurity from pg_catalog.pg_class c where c.oid = 'public.renewal_checkouts'::regclass) as rls
    into v from pg_catalog.pg_policies p
   where p.schemaname = 'public' and p.tablename = 'renewal_checkouts' and p.policyname = 'renewal_checkouts_owner_read';
  if not found then raise exception 'VERSION_MISMATCH: the policy renewal_checkouts_owner_read is missing'; end if;
  if v.permissive <> 'PERMISSIVE' or v.cmd <> 'SELECT' or v.roles <> array['authenticated'::name] or v.with_check is not null
     or v.rules <> 1 or not v.rls or v.qual_md5 not in (old_qual, new_qual) then
    raise exception 'VERSION_MISMATCH: renewal_checkouts_owner_read is not the version this file replaces (condition md5 %, % rules)', v.qual_md5, v.rules;
  end if;
  if v.qual_md5 = new_qual then
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_renewal_checkouts_policy_initplan'
                      and a.signature = sig and a.definition_md5 = old_qual) then
      raise exception 'VERSION_MISMATCH: the policy is this file''s version, but its archived original is missing';
    end if;
    return;   -- already applied
  end if;
  -- 0. the rule kept as it was: the statement that brings it back, and its condition's md5
  back := format('alter policy renewal_checkouts_owner_read on public.renewal_checkouts using %s', v.qual);
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_renewal_checkouts_policy_initplan', sig, back, old_qual);
  -- 1. the same rule, with the person read once per query
  alter policy renewal_checkouts_owner_read on public.renewal_checkouts using (
    exists (select 1 from public.business_members m where m.business_id = renewal_checkouts.business_id and m.user_id = (select auth.uid())
             and m.role = 'owner' and m.status = 'active'));
  if (select md5(p.qual) from pg_catalog.pg_policies p where p.schemaname = 'public' and p.tablename = 'renewal_checkouts'
        and p.policyname = 'renewal_checkouts_owner_read') is distinct from new_qual then
    raise exception 'VERSION_MISMATCH: the new condition did not come out as written';
  end if;
end $$;
commit;
