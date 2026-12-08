-- Undoes sql/zella_admin_setup_state.sql: drops zella_admin_setup_state(uuid) and zella_admin_setup_resume(uuid[]), only if each is exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). The function only reads, so no data is touched. Safe to run
-- twice. The Setup builder then reads through the edge action setup_load again.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_setup_state(uuid)": "79b7543c6844aa81db97abb6d56bad5e",
  "public.zella_admin_setup_resume(uuid[])": "2ef612d341bd6ceca97c4c1e2e63fa17"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_setup_state(uuid);
  drop function if exists public.zella_admin_setup_resume(uuid[]);
end $$;
commit;
