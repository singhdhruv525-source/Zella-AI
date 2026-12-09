-- Undo sql/zella_receptionist_problem_privacy.sql exactly: put back zella_assistant_delivery_status as archived (md5
-- ce9f2dd63654effb69ef7eb8f1a31621) and the table wide SELECT on agent_config_versions for authenticated. Changes no rows.
-- This gives the technical reason back to members (the table) and to owners, admins and managers (the status) (D-107
-- undone). Safe to run twice: with nothing archived and the old state in place it does nothing. Each state's grants are
-- required exactly, every grantee, privilege, grantor and grant option on the table and on every column besides the
-- table owner's own and service_role's (Supabase's server role, never checked or narrowed): the old state is
-- production's function with only the table wide SELECT for authenticated, granted by the table's owner; the applied
-- state is this file's version with only the migration's column grants (every column but sync_error, SELECT for
-- authenticated, granted by the owner). CodeAnt on #291: a SELECT on sync_error alone, and then a table wide SELECT with
-- an UPDATE beside it, used to pass for the old state. Refuses, changing nothing: ROLLBACK_DRIFT when the function is
-- gone or is no longer this file's version, when the archived text is not production's version exactly (its stored md5
-- and the md5 of its text must both be ce9f2dd6), or when the grants are not exactly the state's;
-- ROLLBACK_ARCHIVE_MISSING when the function is this file's version but no archive row is there to put back.
-- Run through sql/rollback/run.sh, at read committed.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  sig constant text := 'public.zella_assistant_delivery_status(uuid)';
  old_md5 constant text := 'ce9f2dd63654effb69ef7eb8f1a31621';
  new_md5 constant text := '2964a23d5e746469b376dcd29cf3f73f';
  readable constant text[] := array['id', 'business_id', 'agent_id', 'version', 'config', 'status', 'validation_errors',
                                     'sync_status', 'created_by', 'published_by', 'published_at', 'created_at'];
  current_md5 text := md5(pg_get_functiondef(to_regprocedure(sig)));   -- null when the function is gone
  prior_def text;
  prior_md5 text;
  owner_name text;
  grants text;         -- every grant on the table and its columns but the owner's own and service_role's, as text
  before_grants text;  -- production's: the table wide SELECT for authenticated, from the owner, nothing else
  after_grants text;   -- this file's: SELECT on every column but sync_error for authenticated, from the owner, nothing else
begin
  select c.relowner::regrole::text into owner_name from pg_class c where c.oid = 'public.agent_config_versions'::regclass;
  -- each grant as "<table or column> <grantee> <privilege> <grantor> <grant option>"; PUBLIC is grantee 0, shown as -
  select coalesce(string_agg(e, ',' order by e), '') into grants from (
    select format('table %s %s %s %s', a.grantee::regrole, a.privilege_type, a.grantor::regrole, a.is_grantable) e
      from pg_class c, aclexplode(c.relacl) a
     where c.oid = 'public.agent_config_versions'::regclass and a.grantee not in (c.relowner, 'service_role'::regrole::oid)
    union all
    select format('%s %s %s %s %s', t.attname, x.grantee::regrole, x.privilege_type, x.grantor::regrole, x.is_grantable)
      from pg_class c, pg_attribute t, aclexplode(t.attacl) x
     where c.oid = 'public.agent_config_versions'::regclass and t.attrelid = c.oid and t.attnum > 0 and not t.attisdropped
       and x.grantee not in (c.relowner, 'service_role'::regrole::oid)) s;
  before_grants := format('table authenticated SELECT %s %s', owner_name, false);
  select string_agg(e, ',' order by e) into after_grants
    from (select format('%s authenticated SELECT %s %s', c, owner_name, false) e from unnest(readable) c) s;
  select definition, definition_md5 into prior_def, prior_md5 from public.zella_function_archive
   where migration = 'zella_receptionist_problem_privacy' and signature = sig;
  if not found then
    if current_md5 = old_md5 and grants = before_grants then
      return;   -- not applied, or already rolled back: production's function and exactly production's grants
    end if;
    if current_md5 = new_md5 then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: % is this file''s version but no archived version of it from zella_receptionist_problem_privacy is there; nothing changed', sig;
    end if;
    raise exception 'ROLLBACK_DRIFT: nothing archived by zella_receptionist_problem_privacy, but % (md5 %) or the table grants (%) are not the earlier version', sig, coalesce(current_md5, 'none: the function is gone'), grants;
  end if;
  -- a missing function is drift too (CodeAnt on #291): executing the archive would recreate it with the default PUBLIC
  -- EXECUTE grant, so it is refused, as any version other than this file's
  if current_md5 is distinct from new_md5 then
    raise exception 'ROLLBACK_DRIFT: % is not the version installed by zella_receptionist_problem_privacy (md5 %)', sig, coalesce(current_md5, 'none: the function is gone');
  end if;
  -- the archived text runs only if it is production's version exactly, by its stored md5 and by its own text (as #687's
  -- and #722's rollbacks): a changed text, or one with anything after the definition, is refused before any of it runs
  if prior_md5 is distinct from old_md5 or md5(prior_def) is distinct from old_md5 then
    raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version (md5 %); nothing changed', sig, old_md5;
  end if;
  -- the grants must be exactly the file's: anything else (a write grant beside them, another grantor, another role) is
  -- not what the file made, and the revoke below would leave it in place (CodeAnt nitpick on #291)
  if grants is distinct from after_grants then
    raise exception 'ROLLBACK_DRIFT: agent_config_versions grants are not exactly the ones zella_receptionist_problem_privacy made (%); nothing changed', grants;
  end if;

  execute prior_def;
  if md5(pg_get_functiondef(to_regprocedure(sig))) is distinct from old_md5 then
    raise exception 'ROLLBACK_DRIFT: % did not come back exactly', sig;
  end if;
  revoke select on public.agent_config_versions from authenticated;   -- clears this file's column grants too
  grant select on public.agent_config_versions to authenticated;
  delete from public.zella_function_archive where migration = 'zella_receptionist_problem_privacy' and signature = sig;
end $$;
commit;
