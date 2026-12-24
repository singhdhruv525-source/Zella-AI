-- Zella Voice: the business export's two lists name staff_invitation_admin_reasons (D-185, TEN-6, PRV-5). Found by
--   tests/tenant_isolation_fixes on production now, 23 Dec 2026.
-- WHY: every table with a business's rows is named in one of the export's two lists: exported (zella_export_tables), or left out with
--   the reason (zella_export_left_out). sql/zella_admin_staff_invite.sql made this table later and named it in neither, so it was
--   already not exported (the export is closed by default), but nobody had said why, and the check that catches a new table could
--   no longer tell a new one from this one.
-- WHAT: left out as 'internal', beside the other tables only Zella Voice's own people read. It holds the reason a Zella Voice admin gave
--   for inviting someone to a business's team; members can't read it (TEN-9), so an export must not hand it out. Nothing that was
--   exported stops being exported.
-- VERSION GUARD (DB-3): the list holds the text this file adds its line after exactly once, and the name not at all, or exactly as this
--   file writes it; otherwise VERSION_MISMATCH and nothing changes. By text and not by fingerprint, because other pending files add a
--   name to the same list: they may go in any order, except sql/zella_google_profile_sign_in.sql, which checks the list's exact
--   version and so goes first. No table, row or permission changes. Read committed, zella_schema_change
--   lock, safe to run twice (DB-2).
-- TESTS: tests/export_admin_reasons/run.sh, tests/tenant_isolation_fixes/run.sh. Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_export_admin_reasons_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare
  sig constant text := 'public.zella_export_left_out()';
  v_after constant text := $t$'signup_provision_jobs',$t$; v_mine constant text := $t$'signup_provision_jobs', 'staff_invitation_admin_reasons',$t$;
  d text; n_after integer; n_name integer;
begin
  if to_regprocedure(sig) is null or to_regprocedure('public.zella_export_tables()') is null or to_regclass('public.staff_invitation_admin_reasons') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(to_regprocedure(sig));
  n_after := (length(d) - length(replace(d, v_after, ''))) / length(v_after);
  n_name := (length(d) - length(replace(d, 'staff_invitation_admin_reasons', ''))) / length('staff_invitation_admin_reasons');
  if n_after = 1 and n_name = 1 and position(v_mine in d) > 0 then return; end if;   -- applied already
  if n_after <> 1 or n_name <> 0 or 'staff_invitation_admin_reasons' = any (public.zella_export_tables()) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', sig;
  end if;
  execute replace(d, v_after, v_mine);
  if (select count(*) from public.zella_export_left_out() where table_name = 'staff_invitation_admin_reasons' and why = 'internal') <> 1
     or replace(pg_get_functiondef(to_regprocedure(sig)), v_mine, v_after) <> d then
    raise exception 'VERSION_MISMATCH: the edit of % gave another version', sig;
  end if;
end $do$;
commit;
