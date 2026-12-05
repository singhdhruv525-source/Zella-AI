-- Zella Voice: a reminder email or text refused for a rate limit (429) waits 30 minutes before its next try (owner
-- decision D-129, 5 Dec 2026, extended to texts the same day: reminders match follow ups; ARC-4, AUT-5, VEN-4).
--
-- WHY: the Email Sender and SMS Sender workers can only finish a failed reminder with zella_complete_reminder(uuid,
-- boolean, text), which always waits 10 minutes before the next try. Follow-up emails and texts already tell the
-- database how long to wait (zella_complete_followup_task's p_retry_in_minutes: 30 after a 429). Reminders had no way to.
--
-- WHAT:
--   - new zella_complete_reminder(uuid, boolean, text, integer): the same rules, with the wait before the next try
--     given in minutes (null means the usual 10; kept between 1 and 60). Server only.
--   - zella_complete_reminder(uuid, boolean, text) keeps its signature and grants and now calls the new one with 10,
--     so every existing caller (prepare failures, mailbox failures, any other refusal) behaves exactly as before.
--   The rule lives once, in the four argument version (ARC-7). The Email Sender and SMS Sender workers
--   (n8n/src/email-after-send.js, n8n/src/sms-after-send.js) send p_retry_in_minutes: 30 only after a 429; every other
--   request is unchanged.
--
-- VERSION GUARD (DB-3): zella_complete_reminder(uuid, boolean, text) must be production's version,
-- md5(pg_get_functiondef) = d94c4eaa8b17c5d9320d98a8711efd98 (sql/zella_workflows.sql, read from the isolated copy of
-- production built by tests/lib/build_live.sh; confirm production's md5 read only before applying), or this file's
-- (already applied); the four argument version must be absent or this file's. Otherwise VERSION_MISMATCH and nothing
-- changes. Runs at read committed under the zella_schema_change lock (docs/admin/DEPLOY_ORDER.md).
-- SAFE TO RUN TWICE (DB-2): a second run replaces both functions with the same bodies.
-- WHO CAN DO WHAT AFTER: unchanged. Both versions are server only (service_role); public, anon and authenticated can't
-- execute them.
-- VERIFY: select oid::regprocedure, md5(pg_get_functiondef(oid)) from pg_proc where proname = 'zella_complete_reminder';
--         two rows: (uuid,boolean,text) 6aeaa464d1351c74f6cf00435a55c37c and (uuid,boolean,text,integer) dda141c1d4bfb40999cd76f2c818f100.
-- TESTS: tests/reminder_retry_wait/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_reminder_retry_wait_rollback.sql restores the three argument version
-- exactly and drops the new one. No rows change either way.
-- DEPLOY ORDER: apply this file before the Email Sender and SMS Sender workflows that send p_retry_in_minutes; until then a 429
-- would ask for a function that doesn't exist yet. Needs the owner's approval before it is applied (NN-4).
-- Rules: ARC-4, ARC-7, AUT-5, VEN-4, SEC-5, SEC-7, SEC-13, DB-1, DB-2, DB-3, DB-4, DB-7, NN-4, NN-10, QA-1.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s3 constant text := 'public.zella_complete_reminder(uuid,boolean,text)'; s4 constant text := 'public.zella_complete_reminder(uuid,boolean,text,integer)'; h text;
begin
  if to_regprocedure(s3) is null or to_regclass('public.appointment_reminders') is null or to_regprocedure('public.zella_notify(uuid,text,text,text,text,text,uuid,uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  h := md5(pg_get_functiondef(s3::regprocedure));
  if h not in ('d94c4eaa8b17c5d9320d98a8711efd98', '6aeaa464d1351c74f6cf00435a55c37c') then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s3, h;
  end if;
  if to_regprocedure(s4) is not null and md5(pg_get_functiondef(s4::regprocedure)) <> 'dda141c1d4bfb40999cd76f2c818f100' then
    raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', s4;
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text, p_retry_in_minutes integer)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; v_wait integer := greatest(1, least(coalesce(p_retry_in_minutes, 10), 60));
begin
  select * into r from public.appointment_reminders where id = p_reminder_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if r.status <> 'sending' then return r.status; end if;
  if p_ok then update public.appointment_reminders set status = 'sent', sent_at = now(), error = null where id = p_reminder_id; return 'sent'; end if;
  if r.attempts < 2 then
    update public.appointment_reminders set status = 'pending', due_at = now() + make_interval(mins => v_wait), error = left(p_error, 300) where id = p_reminder_id; return 'retry';
  end if;
  update public.appointment_reminders set status = 'failed', error = left(p_error, 300) where id = p_reminder_id;
  perform public.zella_notify(r.business_id, 'reminder_failed', 'A customer message was not delivered', 'A ' || r.kind || ' could not be sent. Contact them another way.', 'warning', 'calendar', r.appointment_id);
  return 'failed';
end $function$;

CREATE OR REPLACE FUNCTION public.zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- the usual 10 minute wait (sql/zella_reminder_retry_wait.sql)
  return public.zella_complete_reminder(p_reminder_id, p_ok, p_error, 10);
end $function$;

revoke all on function public.zella_complete_reminder(uuid, boolean, text, integer) from public, anon, authenticated;
grant execute on function public.zella_complete_reminder(uuid, boolean, text, integer) to service_role;
revoke all on function public.zella_complete_reminder(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.zella_complete_reminder(uuid, boolean, text) to service_role;
commit;
