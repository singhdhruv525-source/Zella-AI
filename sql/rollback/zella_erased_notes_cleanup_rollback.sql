-- Rollback of sql/zella_erased_notes_cleanup.sql (DB-4): drops its four functions and nothing else. Safe to run twice.
-- It does NOT bring back resolution notes already cleared by zella_admin_erased_notes_clear: that clearing can't be
-- undone here. The only way back is the backup the owner takes before running the clean up (see the migration's header).
-- No table, column, grant on another object or data changes. Tests: tests/erased_notes_cleanup/run.sh.
begin;
drop function if exists public.zella_admin_erased_notes_clear(text);
drop function if exists public.zella_admin_erased_notes_dry_run();
drop function if exists public.zella_erased_notes_confirmation(jsonb, integer);
drop function if exists public.zella_erased_notes_candidates();
commit;
