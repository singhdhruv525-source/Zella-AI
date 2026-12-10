-- Zella Voice: team members can't set an appointment's calendar event, or change its id or business once it exists
-- (owner decision, 4 Dec 2026;
-- replaces CodeRabbit PR #210; TEN-3, TEN-5, NN-6).
--
-- WHY: business members write appointments straight to the table (Calendar, booking panel, Today). Row security lets
-- them write every column, so a member could set appointments.external_event_id to another event in the business's
-- connected Google or Outlook calendar; calendar sync then updates or deletes that unrelated event. A member could
-- also change an appointment's id or move it to another business they belong to. CodeRabbit's #210 closed this with
-- column-by-column grants, which every later column (the pending Locations work's appointments.location_id) would
-- have broken. The owner decided on a check in the database that doesn't depend on the column list.
-- WHAT: trigger zella_appointment_link_guard (before insert or update on appointments), only when the writer is a
-- signed in user or anon (current_user authenticated or anon; the server's functions and service role are not):
--   - a new appointment can't carry an external_event_id;
--   - an update can't change external_event_id, id or business_id.
-- Refused with CALENDAR_LINK_SERVER_ONLY (SQLSTATE 42501). Every other column is untouched, new columns included.
-- Calendar sync (zella_finish_calendar_sync, server only) keeps saving the event id. No rows change. The live n8n
-- calendar workflow is not changed.
-- SCOPE: it covers member writes from the moment it is applied. Event ids already stored are not reviewed or changed;
-- before applying, run the read only check tests/calendar_link_guard/pre_apply_check.sql on production (counts only) and
-- have a person look at any appointment it counts (docs/admin/DEPLOY_ORDER.md).
-- NOT COVERED: an id chosen by the client for a brand new appointment (the column default fills it before any trigger
-- runs). It can only be a new, globally unique id, never another business's appointment.
-- VERSION GUARD (DB-3): the function and trigger absent or exactly this file's; otherwise VERSION_MISMATCH.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: members book and edit appointments as before, except these fields.
-- VERIFY: select tgname from pg_trigger where tgname = 'zella_appointment_link_guard';
-- TESTS: tests/calendar_link_guard/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_calendar_link_guard_rollback.sql drops the trigger and function exactly.
-- DEPLOY: database only, with the owner's approval (NN-4).
-- Rules: TEN-3, TEN-4, TEN-5, NN-6, ARC-2, SEC-8, DB-1 to DB-4, DB-6, DB-12, QA-3.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- appointments carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
begin
  if to_regclass('public.appointments') is null then raise exception 'VERSION_MISMATCH: appointments is missing'; end if;
  if to_regprocedure('public.zella_appointment_link_guard_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_appointment_link_guard_trg()'))) <> '2905515ae13ff75bba6829384ff58a1f' then
    raise exception 'VERSION_MISMATCH: a different zella_appointment_link_guard_trg() already exists';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.appointments'::regclass and tgname = 'zella_appointment_link_guard'
             and md5(pg_get_triggerdef(oid)) <> 'd03f90a2717ec025bed705f00f1b3ac4') then
    raise exception 'VERSION_MISMATCH: a different zella_appointment_link_guard trigger already exists';
  end if;
end $$;

create or replace function public.zella_appointment_link_guard_trg() returns trigger
language plpgsql set search_path = '' as $$
begin
  -- runs as the writer (no security definer): current_user is the role the write came from
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if tg_op = 'INSERT' then
    if new.external_event_id is not null then
      raise exception 'CALENDAR_LINK_SERVER_ONLY' using errcode = '42501', hint = 'The calendar event of an appointment is set by calendar sync only.';
    end if;
  elsif new.external_event_id is distinct from old.external_event_id or new.id <> old.id or new.business_id <> old.business_id then
    raise exception 'CALENDAR_LINK_SERVER_ONLY' using errcode = '42501', hint = 'Once an appointment exists, its calendar event, id and business can''t be changed by team members.';
  end if;
  return new;
end $$;
revoke all on function public.zella_appointment_link_guard_trg() from public, anon, authenticated;

drop trigger if exists zella_appointment_link_guard on public.appointments;
create trigger zella_appointment_link_guard before insert or update on public.appointments
  for each row execute function public.zella_appointment_link_guard_trg();

commit;
