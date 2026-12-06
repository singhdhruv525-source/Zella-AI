-- Zella Voice: a reminder email or text refused for a rate limit (429) waits 30 minutes before its next try (owner
-- decision D-129, 5 Dec 2026, extended to texts the same day: reminders match follow ups; ARC-4, AUT-5, VEN-4).
--
-- WHY: the Email Sender and SMS Sender workers finish a failed reminder with the work envelope completion
-- zella_complete_reminder(p_reminder_id, p_business_id, p_claim_token, p_ok, p_error) (sql/zella_envelope_reminders.sql),
-- which always waits 10 minutes before the next try. Follow-up emails already tell the database how long to wait
-- (zella_complete_followup_task's p_retry_in_minutes: 30 after a 429). Reminders had no way to.
--
-- WHAT (built on the envelope completion, so its business and claim checks stay exactly as they are; CodeAnt on #672):
--   - new zella_complete_reminder(p_reminder_id, p_business_id, p_claim_token, p_ok, p_error, p_retry_in_minutes):
--     the envelope completion's rules (TENANT_MISMATCH, CLAIM_LOST, sent, retry, failed with the business told), with
--     the wait before the next try given in minutes (null means the usual 10; kept between 1 and 60). Server only.
--   - the five argument envelope completion keeps its signature and grants and now calls the new one with 10, so every
--     other caller behaves exactly as before. The rule lives once, in the six argument version (ARC-7).
--   The Email Sender and SMS Sender workers (n8n/src/email-after-send.js, n8n/src/sms-after-send.js) send
--   p_retry_in_minutes: 30 only after a 429, together with the envelope the Finish step adds; every other request is
--   unchanged.
--
-- DEPENDS ON: sql/zella_envelope_reminders.sql applied first (its five argument completion, md5 2e2ebb809de474f6d3a08eb94311081d).
-- VERSION GUARD (DB-3): the five argument completion must be that version or this file's, and the six argument one
-- absent or this file's. Otherwise VERSION_MISMATCH and nothing changes. The envelope's version is archived
-- (zella_function_archive) for the exact rollback. Runs at read committed under the zella_schema_change lock.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; both versions are server only (service_role).
-- VERIFY: select oid::regprocedure, md5(pg_get_functiondef(oid)) from pg_proc where proname = 'zella_complete_reminder';
-- TESTS: tests/reminder_retry_wait/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_reminder_retry_wait_rollback.sql restores the envelope's five argument
-- version exactly and drops the new one. No rows change either way.
-- DEPLOY ORDER: after sql/zella_envelope_reminders.sql, and before the Email Sender and SMS Sender workflows that send
-- p_retry_in_minutes. Needs the owner's approval before it is applied (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s5 constant text := 'public.zella_complete_reminder(uuid,uuid,text,boolean,text)';
        s6 constant text := 'public.zella_complete_reminder(uuid,uuid,text,boolean,text,integer)'; h text;
begin
  if to_regprocedure(s5) is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: the work envelope completion is missing: apply sql/zella_envelope_reminders.sql first';
  end if;
  h := md5(pg_get_functiondef(s5::regprocedure));
  if h not in ('2e2ebb809de474f6d3a08eb94311081d', '7025088afd7ce58a262d91bd63a69960') then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s5, h;
  end if;
  if to_regprocedure(s6) is not null and md5(pg_get_functiondef(s6::regprocedure)) <> '25b476c429805101d0a146629cbc4e73' then
    raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', s6;
  end if;
  if h = '2e2ebb809de474f6d3a08eb94311081d' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_reminder_retry_wait', s5, pg_get_functiondef(s5::regprocedure), h) on conflict (migration, signature) do nothing;
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_complete_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_ok boolean, p_error text, p_retry_in_minutes integer)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; v_wait integer := greatest(1, least(coalesce(p_retry_in_minutes, 10), 60));
begin
  select * into r from public.appointment_reminders where id = p_reminder_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if p_business_id is null or r.business_id <> p_business_id then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the reminder does not belong to the business in the envelope';
  end if;
  if r.status <> 'sending' or r.claim_token_hash is null or p_claim_token is null
     or r.claim_token_hash <> encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') then
    return 'CLAIM_LOST';
  end if;
  if p_ok then
    update public.appointment_reminders set status = 'sent', sent_at = now(), error = null, claim_token_hash = null where id = p_reminder_id;
    return 'sent';
  end if;
  if r.attempts < 2 then
    update public.appointment_reminders set status = 'pending', due_at = now() + make_interval(mins => v_wait), error = left(p_error, 300), claim_token_hash = null where id = p_reminder_id;
    return 'retry';
  end if;
  update public.appointment_reminders set status = 'failed', error = left(p_error, 300), claim_token_hash = null where id = p_reminder_id;
  perform public.zella_notify(r.business_id, 'reminder_failed', 'A customer message was not delivered', 'A ' || r.kind || ' could not be sent. Contact them another way.', 'warning', 'calendar', r.appointment_id);
  return 'failed';
end $function$;

CREATE OR REPLACE FUNCTION public.zella_complete_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_ok boolean, p_error text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- the usual 10 minute wait (sql/zella_reminder_retry_wait.sql)
  return public.zella_complete_reminder(p_reminder_id, p_business_id, p_claim_token, p_ok, p_error, 10);
end $function$;

revoke all on function public.zella_complete_reminder(uuid, uuid, text, boolean, text, integer) from public, anon, authenticated;
grant execute on function public.zella_complete_reminder(uuid, uuid, text, boolean, text, integer) to service_role;
revoke all on function public.zella_complete_reminder(uuid, uuid, text, boolean, text) from public, anon, authenticated;
grant execute on function public.zella_complete_reminder(uuid, uuid, text, boolean, text) to service_role;
commit;
