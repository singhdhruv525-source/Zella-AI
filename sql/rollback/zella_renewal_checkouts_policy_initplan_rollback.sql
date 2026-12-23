-- Zella Voice: undo sql/zella_renewal_checkouts_policy_initplan.sql exactly: the renewal checkout read rule gets its
-- archived condition back (the business's active owner, auth.uid() read per row). Nobody's access changes either way.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT   the rule is neither this file's version nor the one it replaced, or it changed after the archive
--   ROLLBACK_ARCHIVE the rule is this file's version but the archived original is missing or doesn't bring it back
-- Any other rule on the table (the two step rule zella_mfa_required) is neither read nor changed, so this works with it
-- or without it, whichever was added or removed first.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/renewal_checkouts_policy_initplan/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
set local search_path = public;

do $$
declare
  v record; a record;
  old_qual constant text := '0ad2c66130a96f681d7a54a44b9cb7c2';
  new_qual constant text := '45816580d36875841794a8c287b39a03';
begin
  if to_regclass('public.renewal_checkouts') is null then raise exception 'ROLLBACK_DRIFT: renewal_checkouts is missing'; end if;
  lock table public.renewal_checkouts in access exclusive mode;
  select p.*, md5(coalesce(p.qual, '')) as qual_md5 into v from pg_catalog.pg_policies p
   where p.schemaname = 'public' and p.tablename = 'renewal_checkouts' and p.policyname = 'renewal_checkouts_owner_read';
  if not found then raise exception 'ROLLBACK_DRIFT: the policy renewal_checkouts_owner_read is missing'; end if;
  if v.permissive <> 'PERMISSIVE' or v.cmd <> 'SELECT' or v.roles <> array['authenticated'::name] or v.with_check is not null
     or v.qual_md5 not in (old_qual, new_qual) then
    raise exception 'ROLLBACK_DRIFT: renewal_checkouts_owner_read is not this file''s version (condition md5 %)', v.qual_md5;
  end if;
  select * into a from public.zella_function_archive z where z.migration = 'zella_renewal_checkouts_policy_initplan'
     and z.signature = 'policy public.renewal_checkouts.renewal_checkouts_owner_read';
  if v.qual_md5 = old_qual then
    if found then raise exception 'ROLLBACK_DRIFT: the rule already has its old condition, but the archive says this file is applied'; end if;
    return;   -- never applied, or already rolled back
  end if;
  if not found or a.definition_md5 <> old_qual then raise exception 'ROLLBACK_ARCHIVE: the archived original is missing'; end if;
  execute a.definition;
  if (select md5(p.qual) from pg_catalog.pg_policies p where p.schemaname = 'public' and p.tablename = 'renewal_checkouts'
        and p.policyname = 'renewal_checkouts_owner_read') is distinct from old_qual then
    raise exception 'ROLLBACK_ARCHIVE: the rule did not come back as archived';
  end if;
  delete from public.zella_function_archive where migration = 'zella_renewal_checkouts_policy_initplan';
end $$;
commit;
