-- A business never receives the technical reason its AI receptionist couldn't be served or synced (owner decision
-- 5 Dec 2026, D-107; UX-3, D-96, PRV-7). The reason can quote AI model settings, so only Zella Voice admins see it.
-- WHY: members could read agent_config_versions.sync_error straight from the table (a table-wide SELECT grant) and get
-- it, with assistant_deliveries.problems, from zella_assistant_delivery_status. The Receptionist page showed it.
-- WHAT CHANGES:
--   1. agent_config_versions: the role authenticated keeps SELECT on every column except sync_error (a column grant
--      replaces the table grant). Row security is unchanged (members of the business only). sync_status, the status
--      flag, stays readable. Server code and security definer functions are not affected.
--   2. zella_assistant_delivery_status(uuid) (owners, admins and managers; staff and viewers are refused, unchanged): for
--      a signed-in caller, 'version'.'sync_error' and 'last_problem'.'problems'
--      are null; server code (auth.uid() is null, which zella_has_role only lets through for server roles) still gets
--      both. The admin pages read them through owner-provision-business with the server key, so they are unchanged.
-- DEPENDS ON: zella_delivery_evidence.sql (the function's live version) and zella_model_defaults.sql (the archive table).
-- WHO CAN DO WHAT AFTER: owners, admins and managers read the status flag and when the last problem happened, never the
-- reason; staff and viewers read version rows without sync_error and are still refused the status; other businesses
-- see nothing (row security, NOT_ALLOWED); anonymous nothing; server code everything, as before.
-- VERSION GUARD (DB-3): production's md5 ce9f2dd63654effb69ef7eb8f1a31621 (zella_delivery_evidence), new md5
-- 2964a23d5e746469b376dcd29cf3f73f; the table's 13 columns are checked by name and order, so a column added later
-- is never silently left unreadable (COLUMNS_CHANGED: update this file's list first). The table's grants must be the
-- table wide SELECT (before) or this file's column grants (after), each granted by the table's owner without the
-- grant option, and no other privilege on the table or any column for any role but the table's owner and
-- service_role (authenticated, anon, PUBLIC and every other role: a single write grant is enough to stop it); anything
-- else stops it. service_role's
-- grants (Supabase's server role) are never checked, changed or narrowed. After the grants, authenticated must read
-- every column but sync_error, or the transaction is undone.
-- LOCK: the project's schema change lock hashtextextended('zella_schema_change', 0), taken before any check, at read
-- committed only; the rollback takes the same lock. The old definition is kept in zella_function_archive. A re-run
-- accepts only that exact pair (this file's md5 installed, the archive row whole: its stored md5 and the md5 of its
-- text both production's); anything else stops it.
-- NOTE FOR LATER MIGRATIONS: a new column on agent_config_versions needs its own "grant select (col) ... to
-- authenticated" when members should read it.
-- VERIFY: select md5(pg_get_functiondef('public.zella_assistant_delivery_status(uuid)'::regprocedure));  -- 2964a23d...
--         select has_column_privilege('authenticated', 'public.agent_config_versions', 'sync_error', 'select');  -- false
--         select has_column_privilege('authenticated', 'public.agent_config_versions', 'sync_status', 'select'); -- true
-- TESTS: tests/security_fixes/receptionist_problem_privacy.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_receptionist_problem_privacy_rollback.sql (restores the function and the table grant
-- exactly; changes no rows).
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
  cols constant text[] := array['id', 'business_id', 'agent_id', 'version', 'config', 'status', 'validation_errors',
                                'sync_status', 'sync_error', 'created_by', 'published_by', 'published_at', 'created_at'];
  readable constant text := 'id, business_id, agent_id, version, config, status, validation_errors, sync_status, created_by, published_by, published_at, created_at';
  current_def text;
  current_md5 text;
  archived_md5 text;
  archived_stored_md5 text;
  new_def text;
  table_select boolean;
  column_selects text[];
  owner_oid oid;
  col text;
begin
  if to_regprocedure(sig) is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: % or zella_function_archive is missing', sig;
  end if;
  if (select array_agg(attname::text order by attnum) from pg_attribute
       where attrelid = 'public.agent_config_versions'::regclass and attnum > 0 and not attisdropped) is distinct from cols then
    raise exception 'COLUMNS_CHANGED: agent_config_versions does not have the 13 columns this file was written for; add the new column to its list (readable or not) first';
  end if;
  -- the table's grants to authenticated: the table wide SELECT only (before), or this file's column grants (after)
  select exists (select 1 from aclexplode((select relacl from pg_class where oid = 'public.agent_config_versions'::regclass)) a
                  where a.grantee = 'authenticated'::regrole and a.privilege_type = 'SELECT')
    into table_select;
  select coalesce(array_agg(a.attname::text order by a.attnum), '{}') into column_selects
    from pg_attribute a, aclexplode(a.attacl) x
   where a.attrelid = 'public.agent_config_versions'::regclass and a.attnum > 0 and not a.attisdropped
     and x.grantee = 'authenticated'::regrole and x.privilege_type = 'SELECT';
  if not ((table_select and column_selects = '{}') or (not table_select and column_selects = array_remove(cols, 'sync_error'))) then
    raise exception 'VERSION_MISMATCH: agent_config_versions grants to authenticated are not the ones this file was written for';
  end if;
  -- any other privilege at all refuses, for every role but the table's owner and service_role (CodeAnt nitpicks on
  -- #291: has_table_privilege doesn't see column grants, and the check looked only at authenticated, anon and PUBLIC):
  -- one write privilege is enough (INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES or TRIGGER), on the table or on any one
  -- column; anon, PUBLIC (grantee 0) and any other role may not even read a column; and authenticated's SELECT must be
  -- granted by the table's owner, since the revoke below, run as the owner, would leave another grantor's SELECT (and
  -- with it sync_error) in place, and without the grant option, which the revoke would take away and the rollback
  -- could not give back exactly (backend review on #291). service_role's grants are Supabase's server role's: never
  -- checked or narrowed here.
  select c.relowner into owner_oid from pg_class c where c.oid = 'public.agent_config_versions'::regclass;
  if exists (select 1 from aclexplode((select relacl from pg_class where oid = 'public.agent_config_versions'::regclass)) a
              where a.grantee not in (owner_oid, 'service_role'::regrole::oid)
                and not (a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'SELECT' and a.grantor = owner_oid and not a.is_grantable))
     or exists (select 1 from pg_attribute t, aclexplode(t.attacl) x
                 where t.attrelid = 'public.agent_config_versions'::regclass and t.attnum > 0 and not t.attisdropped
                   and x.grantee not in (owner_oid, 'service_role'::regrole::oid)
                   and not (x.grantee = 'authenticated'::regrole::oid and x.privilege_type = 'SELECT' and x.grantor = owner_oid and not x.is_grantable)) then
    raise exception 'VERSION_MISMATCH: agent_config_versions grants a role other than its owner and service_role a privilege this file was not written for (authenticated, anon, PUBLIC or another role), or a SELECT for authenticated not granted by its owner or granted with the grant option';
  end if;

  current_def := pg_get_functiondef(to_regprocedure(sig));
  current_md5 := md5(current_def);
  select md5(definition), definition_md5 into archived_md5, archived_stored_md5 from public.zella_function_archive
   where migration = 'zella_receptionist_problem_privacy' and signature = sig;
  -- a re-run accepts only the exact pair: this file's version installed over production's, whose archive row is whole
  -- (its stored md5 and the md5 of its text both production's), so the rollback can still put it back
  if archived_md5 = old_md5 and archived_stored_md5 = old_md5 and current_md5 = new_md5 then
    null;   -- already applied: the grants below are set again, which changes nothing
  elsif archived_md5 is null and current_md5 = old_md5 then
    new_def := replace(replace(current_def,
      $a$'sync_status', v.sync_status, 'sync_error', v.sync_error)$a$,
      $b$'sync_status', v.sync_status, 'sync_error', case when auth.uid() is null then v.sync_error end /* zella_receptionist_problem_privacy (D-107): server code only */)$b$),
      $a$jsonb_build_object('at', d.created_at, 'problems', d.problems)$a$,
      $b$jsonb_build_object('at', d.created_at, 'problems', case when auth.uid() is null then d.problems end /* D-107: server code only */)$b$);
    if md5(new_def) is distinct from new_md5 then
      raise exception 'VERSION_MISMATCH: % did not patch to the expected version', sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_receptionist_problem_privacy', sig, current_def, current_md5);
    execute new_def;
  elsif archived_md5 is not null and current_md5 = new_md5 then
    raise exception 'VERSION_MISMATCH: the archived % is not production''s version (stored md5 %, text md5 %), so the rollback could not put it back. Ask the owner before changing the archive row (migration zella_receptionist_problem_privacy)', sig, archived_stored_md5, archived_md5;
  elsif archived_md5 is not null then
    raise exception 'VERSION_MISMATCH: % was replaced after this file archived it (md5 %), so the check is not installed. Ask the owner before clearing the archive row (migration zella_receptionist_problem_privacy)', sig, current_md5;
  else
    raise exception 'VERSION_MISMATCH: % is not a supported version (md5 %)', sig, current_md5;
  end if;

  revoke select on public.agent_config_versions from authenticated;
  execute format('grant select (%s) on public.agent_config_versions to authenticated', readable);
  -- what members can read now, checked rather than assumed: every column but sync_error
  foreach col in array cols loop
    if has_column_privilege('authenticated', 'public.agent_config_versions', col, 'SELECT') <> (col <> 'sync_error') then
      raise exception 'VERSION_MISMATCH: after the grants authenticated % read agent_config_versions.%; nothing changed',
        case when col = 'sync_error' then 'can still' else 'cannot' end, col;
    end if;
  end loop;
end $$;
commit;
