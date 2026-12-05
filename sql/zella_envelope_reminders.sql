-- Zella Voice: the work envelope for appointment reminders (tenant isolation audit F-06, queue 1 of the move; owner
-- decision of 5 Dec 2026: option B, one queue at a time, expand then contract; a queue that has moved refuses a
-- completion without a token at once).
-- WHY: zella_complete_reminder and zella_skip_reminder acted on a reminder ID alone. Anyone holding the service
-- credential, or a worker replaying an old message, could mark another business's reminder sent, failed or skipped,
-- and a late worker could overwrite the result of a newer claim (TEN-13, ARC-4, AUT-2).
-- WHAT IT ADDS:
--   1. appointment_reminders: claim_token_hash (sha256 hex of the claim token, never the token), claimed_at,
--      claim_expires_at (claimed_at + 15 minutes). Nothing existing changes; new columns start empty.
--   2. zella_claim_reminders_enveloped(p_limit, p_channel): runs the existing claim zella_claim_reminders (every send
--      rule stays there, ARC-7, so sql/zella_contact_window.sql can still replace it), then gives each claimed
--      reminder a new token (32 random bytes, stored only as its sha256) and adds an "envelope" to its row:
--      business_id, work_item_id, kind 'appointment_reminder', subject_id (the appointment), idempotency_key
--      ('reminder:' || id, the key the message log already uses), claim_token, claim_expires_at.
--   3. New completion signatures, which take the envelope:
--        zella_complete_reminder(p_reminder_id, p_business_id, p_claim_token, p_ok, p_error)
--        zella_skip_reminder(p_reminder_id, p_business_id, p_claim_token, p_reason)
--      Checks, in this order, on the locked row:
--        - the reminder's business is not p_business_id: raises 'TENANT_MISMATCH: ...' (errcode 23514), nothing
--          changes, and the worker's error handler raises a platform alert;
--        - the reminder is not 'sending', or the presented token does not hash to the stored hash (a stale, replayed
--          or replaced claim): returns 'CLAIM_LOST', nothing changes, the current claim keeps the item;
--        - otherwise today's outcome (sent; retry in 10 minutes; failed with the business told; skipped), and the
--          stored hash is cleared so the same token can never finish the item twice.
--      Expiry never loses a real send (BIZ-5, NN-11): a completion with the CURRENT token is accepted after
--      claim_expires_at as long as no newer claim replaced the hash. claim_expires_at only marks when a later claim may
--      take the item over.
--   4. The old signatures (this queue moves now): zella_complete_reminder(uuid,boolean,text) and
--      zella_skip_reminder(uuid,text) refuse with CLAIM_TOKEN_REQUIRED and change nothing; the old claim
--      zella_claim_reminders(integer,text) is no longer callable by the service role (the enveloped claim still runs
--      it as its owner). Dropping the old signatures is the contract step, once every queue has moved (DB-6).
-- KNOWN GAPS (named, not fixed here):
--   - a TENANT_MISMATCH refusal is raised but not yet recorded in the shared refusal log: the log
--     (zella_record_tenant_mismatch, group REC) is not on main yet. A follow-up adds the record call once it merges.
--   - nothing returns a reminder stuck in 'sending' to the queue or marks it unknown (ARC-4); passed to main as its
--     own item. This file does not make it worse: a late completion with the current token is still recorded.
-- DEPENDS ON: zella_claim_reminders(integer,text) returning a jsonb array of rows with "reminder_id" (sql/zella_caller_
--   verification.sql, or sql/zella_contact_window.sql once applied); extension pgcrypto in schema extensions.
-- DEPLOY ORDER: docs/admin/DEPLOY_ORDER.md, "Work envelope: reminders". The SMS Sender and Email Sender workflows are
--   switched off first, and the rebuilt workflows are imported right after this file.
-- VERSION GUARD (DB-3): the two old completions must be the baseline version or this file's version; the new functions
--   absent or this file's version. Otherwise VERSION_MISMATCH.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- WHO CAN DO WHAT AFTER: only the service role claims and completes reminders, and only with the envelope; signed in
--   people and anon can do none of it. Members still read their own business's reminders (unchanged policy).
-- VERIFY: select to_regprocedure('public.zella_claim_reminders_enveloped(integer,text)'),
--   has_function_privilege('service_role', 'public.zella_claim_reminders(integer,text)', 'execute');  -- not null, false
-- TESTS: tests/envelope_reminders/run.sh and tests/tenant_isolation/suite/work_envelope_reminders_test.sql (isolated
--   Postgres only).
-- ROLLBACK: sql/rollback/zella_envelope_reminders_rollback.sql (refuses ROWS_CLAIMED while a reminder holds a claim).
-- Rules: TEN-3, TEN-4, TEN-13, ARC-4, ARC-7, AUT-2, AUT-3, BIZ-5, NN-11, SEC-5 to SEC-9, DB-1 to DB-4, DB-6, DB-12.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
begin
  if to_regprocedure('public.zella_claim_reminders(integer,text)') is null
     or (select prorettype from pg_proc where oid = to_regprocedure('public.zella_claim_reminders(integer,text)')) <> 'jsonb'::regtype then
    raise exception 'VERSION_MISMATCH: public.zella_claim_reminders(integer,text) returning jsonb is missing';
  end if;
  if to_regprocedure('extensions.gen_random_bytes(integer)') is null then
    raise exception 'VERSION_MISMATCH: extensions.gen_random_bytes (pgcrypto) is missing';
  end if;
  for f in select * from (values
      ('public.zella_complete_reminder(uuid,boolean,text)', 'd94c4eaa8b17c5d9320d98a8711efd98', 'aa9c84b9bac91b2aad5b67e666c5e9cb'),
      ('public.zella_skip_reminder(uuid,text)', '1145a569071c989b66c511dbd0593016', '13e6c52c2a8e62e2061db7e32a0faa7e'),
      ('public.zella_claim_reminders_enveloped(integer,text)', null, '2261fb574636ffe3333481f16bde07e9'),
      ('public.zella_complete_reminder(uuid,uuid,text,boolean,text)', null, '2e2ebb809de474f6d3a08eb94311081d'),
      ('public.zella_skip_reminder(uuid,uuid,text,text)', null, 'ef93d2c74c612839bb307a73be9225bc')) v(sig, was, mine) loop
    if to_regprocedure(f.sig) is null then
      if f.was is not null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    elsif md5(pg_get_functiondef(to_regprocedure(f.sig))) not in (coalesce(f.was, ''), f.mine) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', f.sig;
    end if;
  end loop;
end $$;

-- 1. the claim on the item
alter table public.appointment_reminders add column if not exists claim_token_hash text;
alter table public.appointment_reminders add column if not exists claimed_at timestamptz;
alter table public.appointment_reminders add column if not exists claim_expires_at timestamptz;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'appointment_reminders_claim_token_hash_check'
                   and conrelid = 'public.appointment_reminders'::regclass) then
    alter table public.appointment_reminders add constraint appointment_reminders_claim_token_hash_check
      check (claim_token_hash is null or claim_token_hash ~ '^[0-9a-f]{64}$');
  end if;
end $$;
comment on column public.appointment_reminders.claim_token_hash is
  'sha256 hex of the current claim token (work envelope, TEN-13). Never the token itself. Cleared when the claim finishes.';

-- 2. the enveloped claim
create or replace function public.zella_claim_reminders_enveloped(p_limit integer default 25, p_channel text default 'sms')
returns jsonb language plpgsql security definer set search_path = public as $function$
declare v_out jsonb := '[]'::jsonb; x jsonb; v_token text; v_biz uuid; v_appt uuid; v_exp timestamptz;
begin
  for x in select value from jsonb_array_elements(coalesce(public.zella_claim_reminders(p_limit, p_channel), '[]'::jsonb)) loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    update public.appointment_reminders
       set claim_token_hash = encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), claimed_at = now(),
           claim_expires_at = now() + interval '15 minutes'
     where id = (x ->> 'reminder_id')::uuid and status = 'sending'
    returning business_id, appointment_id, claim_expires_at into v_biz, v_appt, v_exp;
    if not found then continue; end if;   -- not claimed after all: nothing handed out
    v_out := v_out || jsonb_build_array(x || jsonb_build_object('envelope', jsonb_build_object(
      'business_id', v_biz, 'work_item_id', x ->> 'reminder_id', 'kind', 'appointment_reminder', 'subject_id', v_appt,
      'idempotency_key', 'reminder:' || (x ->> 'reminder_id'), 'claim_token', v_token, 'claim_expires_at', v_exp)));
  end loop;
  return v_out;
end $function$;

-- 3. the new completions
create or replace function public.zella_complete_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_ok boolean, p_error text default null)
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
  if p_ok then
    update public.appointment_reminders set status = 'sent', sent_at = now(), error = null, claim_token_hash = null where id = p_reminder_id;
    return 'sent';
  end if;
  if r.attempts < 2 then
    update public.appointment_reminders set status = 'pending', due_at = now() + interval '10 minutes', error = left(p_error, 300), claim_token_hash = null where id = p_reminder_id;
    return 'retry';
  end if;
  update public.appointment_reminders set status = 'failed', error = left(p_error, 300), claim_token_hash = null where id = p_reminder_id;
  perform public.zella_notify(r.business_id, 'reminder_failed', 'A customer message was not delivered', 'A ' || r.kind || ' could not be sent. Contact them another way.', 'warning', 'calendar', r.appointment_id);
  return 'failed';
end $function$;

create or replace function public.zella_skip_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_reason text)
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
  update public.appointment_reminders set status = 'skipped', error = left(coalesce(p_reason, 'skipped'), 300), claim_token_hash = null where id = p_reminder_id;
  return 'skipped';
end $function$;

-- 4. the old signatures: this queue has moved, so a completion without a token is refused at once
create or replace function public.zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text default null)
returns text language plpgsql security definer set search_path = public as $function$
begin
  raise exception 'CLAIM_TOKEN_REQUIRED: reminders are completed with their work envelope (business and claim token)';
end $function$;

create or replace function public.zella_skip_reminder(p_reminder_id uuid, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
begin
  raise exception 'CLAIM_TOKEN_REQUIRED: reminders are completed with their work envelope (business and claim token)';
end $function$;

revoke all on function public.zella_claim_reminders(integer,text) from public, anon, authenticated, service_role;
revoke all on function public.zella_claim_reminders_enveloped(integer,text) from public, anon, authenticated;
revoke all on function public.zella_complete_reminder(uuid,uuid,text,boolean,text) from public, anon, authenticated;
revoke all on function public.zella_skip_reminder(uuid,uuid,text,text) from public, anon, authenticated;
grant execute on function public.zella_claim_reminders_enveloped(integer,text) to service_role;
grant execute on function public.zella_complete_reminder(uuid,uuid,text,boolean,text) to service_role;
grant execute on function public.zella_skip_reminder(uuid,uuid,text,text) to service_role;

commit;
