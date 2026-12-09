-- Exact rollback of sql/zella_workspace_identity.sql (DB-4, NN-10): zella_my_workspaces() goes back to the version
-- archived by that file (sql/zella_business_app.sql's, as production has it: 9e59bccd03d0b2fb2898022dff298152), and
-- the file's archive row is removed. The archived text runs only when it is exactly that version (its stored md5 and
-- the md5 of its text both equal it); a missing archive row stops it with ROLLBACK_ARCHIVE_MISSING, any other archived
-- text with ROLLBACK_DRIFT. The owner and grants are checked unchanged (ROLLBACK_DRIFT otherwise). Safe to run twice:
-- with 9e59bccd in place it changes nothing but the leftover archive row. Refuses any other version (ROLLBACK_DRIFT).
-- No table or row is changed. The CRM then shows the neutral identity again (it reads the key only when present).
-- Run it before sql/zella_industry_identity.sql's rollback (newest first): the function reads industries.identity.
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare s constant text := 'public.zella_my_workspaces()'; h text; a record; v_acl text;
  v_from constant text := '9e59bccd03d0b2fb2898022dff298152';
  v_to constant text := '2b914dcbd1d2380e396c09d68cf771dd';
begin
  if to_regprocedure(s) is null then
    raise exception 'ROLLBACK_DRIFT: zella_my_workspaces() is missing';
  end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if h = v_to then
    select * into a from public.zella_function_archive where migration = 'zella_workspace_identity' and signature = s;
    if not found then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_my_workspaces() of zella_workspace_identity is missing';
    end if;
    if a.definition_md5 is distinct from v_from or md5(a.definition) is distinct from v_from then
      raise exception 'ROLLBACK_DRIFT: the archived zella_my_workspaces() is not % (stored %, text %)', v_from, a.definition_md5, md5(a.definition);
    end if;
    select p.proowner::regrole::text || ' ' || coalesce(p.proacl::text, '') into v_acl from pg_proc p where p.oid = s::regprocedure;
    execute a.definition;
    if md5(pg_get_functiondef(s::regprocedure)) is distinct from v_from then
      raise exception 'ROLLBACK_DRIFT: zella_my_workspaces() was not restored exactly';
    end if;
    if (select p.proowner::regrole::text || ' ' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = s::regprocedure) is distinct from v_acl then
      raise exception 'ROLLBACK_DRIFT: the owner or grants of zella_my_workspaces() changed';
    end if;
  elsif h <> v_from then
    raise exception 'ROLLBACK_DRIFT: zella_my_workspaces() has changed since the migration (%)', h;
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    delete from public.zella_function_archive where migration = 'zella_workspace_identity';
  end if;
end $$;
commit;
