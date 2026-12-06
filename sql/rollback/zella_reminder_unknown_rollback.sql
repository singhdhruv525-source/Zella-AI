-- Exact rollback of sql/zella_reminder_unknown.sql: drops zella_hold_reminder and zella_reminder_reconcile, restores
-- production's zella_admin_messaging_overview from zella_function_archive and production's
-- appointment_reminders_status_check. Refuses (UNKNOWN_REMINDERS) while any reminder is 'unknown': a person resolves
-- those first (nothing recorded is deleted, DB-4). Refuses (ROLLBACK_DRIFT) if the function is not that file's version.
-- Roll back the SMS Sender workflow first. Read committed only, under the schema change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f regprocedure := to_regprocedure('public.zella_hold_reminder(uuid,uuid,text,text)');
begin
  if f is not null and md5(pg_get_functiondef(f)) <> '4e79415c5342acb84ab4b112f45b7a6d' then
    raise exception 'ROLLBACK_DRIFT: zella_hold_reminder has changed since zella_reminder_unknown.sql';
  end if;
  if to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)'))) <> 'e26c1ed3caa3cf84fb9e2338f01cb74b' then
    raise exception 'ROLLBACK_DRIFT: zella_reminder_reconcile has changed since zella_reminder_unknown.sql';
  end if;
  if exists (select 1 from public.zella_function_archive where migration = 'zella_reminder_unknown')
     and md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure)) <> 'b9f11dc598915131f450eaaa2fc7a02a' then
    raise exception 'ROLLBACK_DRIFT: zella_admin_messaging_overview has changed since zella_reminder_unknown.sql';
  end if;
  if exists (select 1 from public.appointment_reminders where status = 'unknown') then
    raise exception 'UNKNOWN_REMINDERS: % reminder(s) are unknown; resolve them (sent or cancelled) before this rollback',
      (select count(*) from public.appointment_reminders where status = 'unknown');
  end if;
end $$;
do $$
declare a record;
begin
  for a in select definition from public.zella_function_archive where migration = 'zella_reminder_unknown' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_reminder_unknown';
end $$;
drop function if exists public.zella_reminder_reconcile(uuid, boolean, text);
drop function if exists public.zella_hold_reminder(uuid, uuid, text, text);
alter table public.appointment_reminders drop constraint if exists appointment_reminders_status_check;
alter table public.appointment_reminders add constraint appointment_reminders_status_check
  check (status = any (array['pending', 'sending', 'sent', 'failed', 'cancelled', 'skipped']));
commit;
