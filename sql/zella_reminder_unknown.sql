-- Zella Voice: a reminder whose provider gave no answer is held as 'unknown', never retried blindly (ARC-4; CodeAnt on
-- #677, the coordinator's ruling of 6 Dec 2026).
-- WHY: when Telnyx gives no answer the text may have gone out. The SMS Sender held the reminder by not finishing it,
-- but zella_check_engine_health frees reminders stuck in 'sending' for over an hour back to 'pending', so a held reminder
-- was claimed again and finished as skipped (or, without the message log's dedupe, sent twice).
-- WHAT IT ADDS (expand only; nothing existing changes):
--   1. appointment_reminders.status accepts 'unknown' (appointment_reminders_status_check, production's list plus
--      'unknown'). The claim takes only 'pending' and the stuck-work sweep frees only 'sending', so an unknown reminder
--      stays as it is until a person resolves it (checks Telnyx, then marks it sent or cancelled). No screen for that yet
--      (it needs an approved mock-up, D-227).
--   2. zella_hold_reminder(reminder, business, claim token, reason): server only, with the work envelope's checks
--      (sql/zella_envelope_reminders.sql): another business's envelope is TENANT_MISMATCH (errcode 23514), a claim
--      that isn't the current one (or a reminder not in 'sending') is CLAIM_LOST and changes nothing. Otherwise the
--      reminder becomes 'unknown' with the reason, its claim is cleared (the token can never act on it again), and one
--      urgent platform alert (reminder_unknown, deduplicated per reminder) names the reminder, its booking and its
--      business, so staff find it. Answers 'unknown'.
-- DEPENDS ON: sql/zella_envelope_reminders.sql (claim_token_hash); zella_platform_alert (production).
-- VERSION GUARD (DB-3): the status constraint must be production's or this file's; the function absent or this file's
--   (md5). Otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the schema change lock. Safe to run
--   twice (DB-2).
-- WHO CAN DO WHAT AFTER: only the service role (the SMS Sender) holds a reminder; signed in people and anon can't.
-- TESTS: tests/reminder_unknown/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_reminder_unknown_rollback.sql: refuses (UNKNOWN_REMINDERS) while any reminder is unknown
--   (a person resolves them first; nothing recorded is deleted, DB-4); otherwise drops the function and restores
--   production's constraint exactly.
-- DEPLOY: database only, with the owner's approval (NN-4), before the SMS Sender workflow that calls it.
-- Rules: ARC-4, TEN-13, AUT-4, NN-11, DB-1 to DB-4, SEC-7.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  v_con text := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.appointment_reminders'::regclass and conname = 'appointment_reminders_status_check');
  f regprocedure := to_regprocedure('public.zella_hold_reminder(uuid,uuid,text,text)');
begin
  if to_regclass('public.appointment_reminders') is null or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or not exists (select 1 from pg_attribute where attrelid = 'public.appointment_reminders'::regclass and attname = 'claim_token_hash' and not attisdropped) then
    raise exception 'VERSION_MISMATCH: apply sql/zella_envelope_reminders.sql first (appointment_reminders.claim_token_hash, zella_platform_alert)';
  end if;
  if v_con is distinct from 'CHECK ((status = ANY (ARRAY[''pending''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text])))'
     and v_con is distinct from 'CHECK ((status = ANY (ARRAY[''pending''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text, ''unknown''::text])))' then
    raise exception 'VERSION_MISMATCH: appointment_reminders_status_check is not production''s or this file''s (%)', v_con;
  end if;
  if f is not null and md5(pg_get_functiondef(f)) <> '4e79415c5342acb84ab4b112f45b7a6d' then
    raise exception 'VERSION_MISMATCH: a different zella_hold_reminder already exists';
  end if;
end $$;

-- production's statuses plus 'unknown' (the check is widened: every existing row passes it)
alter table public.appointment_reminders drop constraint if exists appointment_reminders_status_check;
alter table public.appointment_reminders add constraint appointment_reminders_status_check
  check (status = any (array['pending', 'sending', 'sent', 'failed', 'cancelled', 'skipped', 'unknown']));

create or replace function public.zella_hold_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare r record;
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
  update public.appointment_reminders set status = 'unknown', error = left(coalesce(p_reason, 'No answer from the provider.'), 300),
         claim_token_hash = null
   where id = p_reminder_id;
  perform public.zella_platform_alert('reminder_unknown', 'A reminder may or may not have been sent',
    'The provider gave no answer, so it may have gone out. It is held and will not be sent again: check the provider, then mark it sent or cancelled.',
    'urgent', r.business_id, 'reminder_unknown:' || r.id,
    jsonb_build_object('reminder_id', r.id, 'appointment_id', r.appointment_id, 'channel', r.channel, 'kind', r.kind));
  return 'unknown';
end $function$;
revoke all on function public.zella_hold_reminder(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.zella_hold_reminder(uuid, uuid, text, text) to service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_hold_reminder(uuid,uuid,text,text)'::regprocedure)) <> '4e79415c5342acb84ab4b112f45b7a6d' then
    raise exception 'PATCH_FAILED: zella_hold_reminder is not this file''s version (md5 %)', md5(pg_get_functiondef('public.zella_hold_reminder(uuid,uuid,text,text)'::regprocedure));
  end if;
end $$;
commit;
