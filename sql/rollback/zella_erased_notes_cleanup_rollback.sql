-- Rollback of sql/zella_erased_notes_cleanup.sql (DB-4): drops its four functions and nothing else. Safe to run twice.
-- It does NOT bring back resolution notes already cleared by zella_admin_erased_notes_clear: that clearing can't be
-- undone here. The only way back is the backup the owner takes before running the clean up (see the migration's header).
-- No table, column, grant on another object or data changes. Tests: tests/erased_notes_cleanup/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zella_admin_erased_notes_clear(text);
drop function if exists public.zella_admin_erased_notes_dry_run();
drop function if exists public.zella_erased_notes_confirmation(uuid[]);
drop function if exists public.zella_erased_notes_candidates();
commit;
