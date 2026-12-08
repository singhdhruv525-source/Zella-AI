-- Zella Voice: the work envelope for follow-up texts (tenant isolation audit F-06, queue 2 of the move; owner decision
-- of 5 Dec 2026: option B, one queue at a time, expand then contract; a queue that has moved refuses a completion
-- without a token at once). Queue 1 was appointment reminders (sql/zella_envelope_reminders.sql).
-- WHY: zella_complete_followup_task and zella_skip_followup_task act on a task ID alone. Anyone holding the service
-- credential, or a worker replaying an old message, could finish another business's follow-up text, and a late worker
-- could overwrite the result of a newer claim (TEN-13, ARC-4, AUT-2).
-- THE TABLE IS SHARED: followup_tasks also feeds the Follow-up Emails and Follow-up Calls workers, and the two old
-- completions are also run inside the database for call tasks (zella_sweep_stuck_calls, the call result path). Those
-- move in their own steps, and sql/zella_contact_window.sql (not applied) replaces both old completions under its own
-- version guard. So this file changes no existing function body. It wraps them instead (ARC-7: every outcome rule stays
-- in the old function), and a trigger refuses a token-less finish only on a task claimed with an envelope.
-- WHAT IT ADDS:
--   1. followup_tasks: claim_token_hash (sha256 hex of the claim token, never the token) and claim_expires_at
--      (15 minutes after the claim). claimed_at already exists and the claim already sets it.
--   2. zella_claim_followup_texts_enveloped(p_limit, p_kinds): runs zella_claim_followup_texts, then gives each claimed
--      text task a new token (32 random bytes, stored only as its sha256) and adds an "envelope" to its row:
--      business_id, work_item_id, kind 'followup_text', subject_id (the customer), idempotency_key ('task:' || id, the
--      key the message log already uses), claim_token, claim_expires_at. The old text claim, its inner base
--      (zella_claim_followup_texts_base) and the generic claim of every channel (zella_claim_followup_tasks, which no
--      worker calls) are closed to the service role, so no text task is claimed without an envelope (the enveloped claim
--      still runs the old claim as its owner).
--   3. New completion signatures, which take the envelope:
--        zella_complete_followup_task(p_task_id, p_business_id, p_claim_token, p_outcome, p_notes, p_retry_in_minutes)
--        zella_skip_followup_task(p_task_id, p_business_id, p_claim_token, p_reason)
--      Checks, in this order, on the locked row:
--        - the task's business is not p_business_id: raises 'TENANT_MISMATCH: ...' (errcode 23514), nothing changes;
--        - the task is not 'in_progress', or the presented token does not hash to the stored hash (a stale, replayed or
--          replaced claim): returns 'CLAIM_LOST', nothing changes, the current claim keeps the item;
--        - otherwise the stored hash is cleared and the old function runs, in the same transaction: its answer is
--          returned, and if it raises (BAD_OUTCOME), everything rolls back and the claim stays.
--      A completion with the CURRENT token is accepted after claim_expires_at while no newer claim or reclaim replaced
--      it, so a real send is never lost (BIZ-5, NN-11).
--   4. Trigger zella_followup_envelope_guard (BEFORE UPDATE OF status, claim_token_hash, claim_expires_at, claimed_at,
--      only for a row that holds a claim hash):
--        - the claim fields (hash, expiry, claim time) change without a status change only through the claim's own
--          functions, which run as the table's owner; a direct write by the service role is refused, so the hash can't
--          be cleared, nor the claim backdated, ahead of a finish by ID alone;
--        - a move to 'cancelled' is always allowed (an opt-out, an erasure or a booking change wins at once, NN-8, COM-6);
--        - a reaper's takeover is allowed, and nothing else: the claim is older than the reapers' own threshold
--          (claimed_at more than 30 minutes ago, the test both zella_check_engine_health and zella_recover_orphaned_work
--          use), attempts, call_id and provider_call_id are unchanged, and the move is either back to 'pending' with
--          outcome and outcome_notes unchanged, or to 'failed' with outcome 'stuck' or 'failed' once the attempts are
--          used up. claim_expires_at (15 minutes) alone never opens the row: between 15 and 30 minutes only the token
--          or a cancellation moves it. A token-less write after 30 minutes can do only what the reaper itself would do;
--        - a texting pause's hold at the dispatch boundary (zella_texting_pause_guard, sql/zella_texting_pause.sql:
--          back to 'pending', its attempt given back, outcome 'held: texting_paused', claim time cleared) is allowed only
--          while that business's pause is open;
--        - all of these clear the hash, so the worker's later finish answers CLAIM_LOST;
--        - any other status change without the envelope raises CLAIM_TOKEN_REQUIRED (the old completions and skip, by
--          ID alone, at any age of the claim; a call path such as zella_release_call used on a text task).
--      A later change to either reaper must keep these moves, or the guard refuses that reaper's update.
--      Tasks claimed without an envelope (follow-up emails and calls) hold no hash and are not affected. Deleting a row
--      is not affected either (erasure, business purge).
-- KNOWN GAPS (named, not fixed here):
--   - a TENANT_MISMATCH refusal is raised but not yet recorded in the shared refusal log (zella_record_tenant_mismatch,
--     group REC, not merged). A follow-up adds the record call.
--   - the reapers put an expired text task back to pending without asking the provider first (ARC-4 says reconcile
--     before any retry); the message log's dedupe key 'task:' || id stops a second text for the same task.
--   - a text task that holds no claim (still pending, or after a reaper's takeover) can still be finished by the old
--     completions by ID alone: they stay granted for follow-up emails and calls until those queues move, and the
--     contract step revokes them.
-- DEPENDS ON: zella_claim_followup_texts(integer,text[]) returning a jsonb array of rows with "task_id";
--   zella_complete_followup_task(uuid,text,text,text,uuid,integer) and zella_skip_followup_task(uuid,text) (the live
--   versions, or sql/zella_contact_window.sql's); extension pgcrypto in schema extensions.
-- DEPLOY ORDER: docs/admin/DEPLOY_ORDER.md, "Work envelope: follow-up texts". The Follow-up Texts workflow is switched
--   off first, and the rebuilt workflow is imported right after this file. Needs sql/zella_envelope_reminders.sql first
--   only for the shared n8n check box (the database files are independent).
-- VERSION GUARD (DB-3): the new functions absent or this file's version; otherwise VERSION_MISMATCH.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- WHO CAN DO WHAT AFTER: only the service role claims and completes follow-up texts, and only with the envelope; signed
--   in people and anon can do none of it. Members still read their own business's tasks (unchanged policy).
-- VERIFY: select to_regprocedure('public.zella_claim_followup_texts_enveloped(integer,text[])') is not null,
--   has_function_privilege('service_role', 'public.zella_claim_followup_texts(integer,text[])', 'execute'),
--   has_function_privilege('service_role', 'public.zella_claim_followup_texts_base(integer,text[])', 'execute'),
--   has_function_privilege('service_role', 'public.zella_claim_followup_tasks(integer,text[])', 'execute');  -- t, f, f, f
-- TESTS: tests/envelope_followup_texts/run.sh and tests/tenant_isolation/suite/work_envelope_followup_texts_test.sql
--   (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_envelope_followup_texts_rollback.sql (refuses ROWS_CLAIMED while a task holds a claim).
-- Rules: TEN-3, TEN-4, TEN-13, ARC-4, ARC-7, AUT-2, AUT-3, BIZ-5, NN-8, NN-11, SEC-5 to SEC-9, DB-1 to DB-4, DB-6, DB-12.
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
  if to_regprocedure('public.zella_claim_followup_texts(integer,text[])') is null
     or (select prorettype from pg_proc where oid = to_regprocedure('public.zella_claim_followup_texts(integer,text[])')) <> 'jsonb'::regtype
     or to_regprocedure('public.zella_complete_followup_task(uuid,text,text,text,uuid,integer)') is null
     or to_regprocedure('public.zella_skip_followup_task(uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: a follow-up function this file wraps is missing';
  end if;
  if to_regprocedure('extensions.gen_random_bytes(integer)') is null then
    raise exception 'VERSION_MISMATCH: extensions.gen_random_bytes (pgcrypto) is missing';
  end if;
  for f in select * from (values
      ('public.zella_claim_followup_texts_enveloped(integer,text[])', '3227385def10607255ccc8a2a83595fd'),
      ('public.zella_complete_followup_task(uuid,uuid,text,text,text,integer)', '2ca4ed3a95f8c300a05778e5a9fadfdd'),
      ('public.zella_skip_followup_task(uuid,uuid,text,text)', '61bca7c575f0d209e932fabb94d6f034'),
      ('public.zella_followup_envelope_guard()', 'd84173174a385b16ec578cab707d1043')) v(sig, mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', f.sig;
    end if;
  end loop;
  if exists (select 1 from pg_trigger where tgname = 'zella_followup_envelope_guard' and tgrelid = 'public.followup_tasks'::regclass
               and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_followup_envelope_guard BEFORE UPDATE OF status, claim_token_hash, claim_expires_at, claimed_at ON public.followup_tasks FOR EACH ROW WHEN (((old.claim_token_hash IS NOT NULL) AND ((new.status IS DISTINCT FROM old.status) OR (new.claim_token_hash IS DISTINCT FROM old.claim_token_hash) OR (new.claim_expires_at IS DISTINCT FROM old.claim_expires_at) OR (new.claimed_at IS DISTINCT FROM old.claimed_at)))) EXECUTE FUNCTION zella_followup_envelope_guard()') then
    raise exception 'VERSION_MISMATCH: trigger zella_followup_envelope_guard is not the version this file was written against';
  end if;
end $$;

-- 1. the claim on the task
alter table public.followup_tasks add column if not exists claim_token_hash text;
alter table public.followup_tasks add column if not exists claim_expires_at timestamptz;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'followup_tasks_claim_token_hash_check'
                   and conrelid = 'public.followup_tasks'::regclass) then
    alter table public.followup_tasks add constraint followup_tasks_claim_token_hash_check
      check (claim_token_hash is null or claim_token_hash ~ '^[0-9a-f]{64}$');
  end if;
end $$;
comment on column public.followup_tasks.claim_token_hash is
  'sha256 hex of the current claim token (work envelope, TEN-13; follow-up texts). Never the token itself. Cleared when the claim finishes, is cancelled or is taken over.';

-- 2. the enveloped claim
create or replace function public.zella_claim_followup_texts_enveloped(p_limit integer default 10, p_kinds text[] default null)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare v_out jsonb := '[]'::jsonb; x jsonb; v_token text; v_biz uuid; v_cust uuid; v_exp timestamptz;
begin
  for x in select value from jsonb_array_elements(coalesce(public.zella_claim_followup_texts(p_limit, p_kinds), '[]'::jsonb)) loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    update public.followup_tasks
       set claim_token_hash = encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), claim_expires_at = now() + interval '15 minutes'
     where id = (x ->> 'task_id')::uuid and status = 'in_progress'
    returning business_id, customer_id, claim_expires_at into v_biz, v_cust, v_exp;
    if not found then continue; end if;   -- not claimed after all: nothing handed out
    v_out := v_out || jsonb_build_array(x || jsonb_build_object('envelope', jsonb_build_object(
      'business_id', v_biz, 'work_item_id', x ->> 'task_id', 'kind', 'followup_text', 'subject_id', v_cust,
      'idempotency_key', 'task:' || (x ->> 'task_id'), 'claim_token', v_token, 'claim_expires_at', v_exp)));
  end loop;
  return v_out;
end $function$;

-- 3. the new completions: check the envelope, clear the claim, then the old function decides the outcome
create or replace function public.zella_complete_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_outcome text,
                                                               p_notes text default null, p_retry_in_minutes integer default 120)
returns text language plpgsql security definer set search_path = public as $function$
declare t record;
begin
  select * into t from public.followup_tasks where id = p_task_id for update;
  if not found then raise exception 'TASK_NOT_FOUND'; end if;
  if p_business_id is null or t.business_id <> p_business_id then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the follow-up task does not belong to the business in the envelope';
  end if;
  if t.status <> 'in_progress' or t.claim_token_hash is null or p_claim_token is null
     or t.claim_token_hash <> encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') then
    return 'CLAIM_LOST';
  end if;
  update public.followup_tasks set claim_token_hash = null, claim_expires_at = null where id = p_task_id;
  return public.zella_complete_followup_task(p_task_id, p_outcome, p_notes, null::text, null::uuid, p_retry_in_minutes);
end $function$;

create or replace function public.zella_skip_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare t record;
begin
  select * into t from public.followup_tasks where id = p_task_id for update;
  if not found then raise exception 'TASK_NOT_FOUND'; end if;
  if p_business_id is null or t.business_id <> p_business_id then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the follow-up task does not belong to the business in the envelope';
  end if;
  if t.status <> 'in_progress' or t.claim_token_hash is null or p_claim_token is null
     or t.claim_token_hash <> encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') then
    return 'CLAIM_LOST';
  end if;
  update public.followup_tasks set claim_token_hash = null, claim_expires_at = null where id = p_task_id;
  return public.zella_skip_followup_task(p_task_id, p_reason);
end $function$;

-- 4. a task claimed with an envelope is finished only with it
create or replace function public.zella_followup_envelope_guard()
returns trigger language plpgsql set search_path = '' as $function$
declare v_paused boolean := false;
begin
  -- the claim fields of a held claim (hash, expiry, claim time) change only through the claim's own functions, which run
  -- as the table's owner; a direct write by the service role or anyone else can't clear or move them (CodeAnt, PR #716)
  if new.status is not distinct from old.status then
    if current_user = (select pg_catalog.pg_get_userbyid(c.relowner) from pg_catalog.pg_class c where c.oid = tg_relid) then
      return new;
    end if;
    raise exception 'CLAIM_TOKEN_REQUIRED: the claim of this follow-up text changes only with its work envelope';
  end if;
  if new.status = 'cancelled'
     -- a reaper's takeover: only once the claim is past the reapers' own 30 minute threshold, and only their own moves,
     -- so a write without the token can never do more than the reaper would do at that moment
     or (old.claimed_at < now() - interval '30 minutes'
         and new.attempts is not distinct from old.attempts
         and new.call_id is not distinct from old.call_id
         and new.provider_call_id is not distinct from old.provider_call_id
         and ((new.status = 'pending' and new.outcome is not distinct from old.outcome
               and new.outcome_notes is not distinct from old.outcome_notes)
              or (new.status = 'failed' and new.outcome in ('stuck', 'failed') and old.attempts >= old.max_attempts))) then
    new.claim_token_hash := null;   -- cancelled, or taken over by a reaper: the worker's later finish is CLAIM_LOST
    new.claim_expires_at := null;
    return new;
  end if;
  -- held at the dispatch boundary because the business's texting is paused (zella_texting_pause_guard,
  -- sql/zella_texting_pause.sql): exactly that move, and only while the pause is open (CodeAnt, PR #716)
  if new.status = 'pending' and new.outcome = 'held: texting_paused' and new.claimed_at is null
     and new.attempts = greatest(old.attempts - 1, 0)
     and new.call_id is not distinct from old.call_id and new.provider_call_id is not distinct from old.provider_call_id
     and pg_catalog.to_regclass('public.business_texting_pauses') is not null then
    execute 'select exists (select 1 from public.business_texting_pauses where business_id = $1 and status = ''paused'')'
      into v_paused using old.business_id;
    if v_paused then
      new.claim_token_hash := null;   -- the worker's later finish is CLAIM_LOST; the text goes again after the pause
      new.claim_expires_at := null;
      return new;
    end if;
  end if;
  raise exception 'CLAIM_TOKEN_REQUIRED: this follow-up text is finished with its work envelope (business and claim token)';
end $function$;
do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'zella_followup_envelope_guard' and tgrelid = 'public.followup_tasks'::regclass) then
    create trigger zella_followup_envelope_guard before update of status, claim_token_hash, claim_expires_at, claimed_at on public.followup_tasks
      for each row when (old.claim_token_hash is not null and (new.status is distinct from old.status
        or new.claim_token_hash is distinct from old.claim_token_hash or new.claim_expires_at is distinct from old.claim_expires_at
        or new.claimed_at is distinct from old.claimed_at))
      execute function public.zella_followup_envelope_guard();
  end if;
end $$;

revoke all on function public.zella_claim_followup_texts(integer,text[]) from public, anon, authenticated, service_role;
-- the other two ways to claim a text task without an envelope (a task they claimed holds no claim hash, so the guard
-- below never sees it): the text claim's inner base, and the generic claim of every channel, which no worker calls.
-- The text claim still runs its base as the function owner.
revoke all on function public.zella_claim_followup_texts_base(integer,text[]) from public, anon, authenticated, service_role;
revoke all on function public.zella_claim_followup_tasks(integer,text[]) from public, anon, authenticated, service_role;
revoke all on function public.zella_followup_envelope_guard() from public, anon, authenticated, service_role;
revoke all on function public.zella_claim_followup_texts_enveloped(integer,text[]) from public, anon, authenticated;
revoke all on function public.zella_complete_followup_task(uuid,uuid,text,text,text,integer) from public, anon, authenticated;
revoke all on function public.zella_skip_followup_task(uuid,uuid,text,text) from public, anon, authenticated;
grant execute on function public.zella_claim_followup_texts_enveloped(integer,text[]) to service_role;
grant execute on function public.zella_complete_followup_task(uuid,uuid,text,text,text,integer) to service_role;
grant execute on function public.zella_skip_followup_task(uuid,uuid,text,text) to service_role;

commit;
