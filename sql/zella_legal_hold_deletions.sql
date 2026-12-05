-- Zella Voice: a legal hold always wins over deleting call copies at Vapi (owner decision, 4 Dec 2026; PRV-4; replaces
-- CodeRabbit PR #220).
--
-- WHY: a legal hold keeps everything until counsel releases it (PRV-4). zella_provider_deletions_claim already skips a
-- business on hold, but its queued deletions stayed queued and went out the moment the hold was released, a deletion
-- that may already have gone to Vapi when the hold was placed was never raised to a person, and a deletion queued
-- during the hold waited to be sent afterwards. The owner decided: the hold always wins; placing it cancels the
-- business's waiting deletions at once (the three cases in 2); one that may have been sent is not blocked (it can't be
-- recalled) but a person is alerted and its result is recorded as usual; and an unclear answer from Vapi never stops
-- a hold being placed.
--
-- WHAT:
--   1. provider_deletions.status may also be 'cancelled' (last_error 'legal_hold', done_at set) or 'dead_letter' (item
--      14). A cancelled row is never claimed again, also after the hold is released; what happens to those recordings is
--      a person's decision.
--   2. zella_legal_hold_place, after the hold row is written and in the same transaction (under the same advisory lock
--      as before), by status:
--        (a) queued: cancelled;
--        (b) failed or dead_letter: cancelled (its last answer was recorded);
--        (c) sending, its current attempt never let go by the dispatch step (item 4): cancelled, also when an earlier
--            attempt was let go;
--        (d) sending, its current attempt let go: not cancelled (its request can still reach Vapi after the hold,
--            owner decision D-111); marked held (held_at, item 10) and its result still recorded.
--      "May have been sent": every row in sending with a request still out (dispatched_attempt set), in (c) or (d).
--      When there are any, it raises one urgent platform alert, provider_deletion_sent_before_hold, naming the business
--      and the count (never a recording or a person). The cancelled and may-have-been-sent counts go into the hold's
--      audit record. A deletion in sending never refuses the hold. The rest of the function is unchanged (archived
--      first in zella_function_archive for the rollback).
--   3. trigger zella_provider_deletion_hold (before insert or update of status on provider_deletions): a deletion
--      queued for a business on hold is stored as cancelled, and so is a failed answer while the business is on hold or
--      for a row the hold left in flight (held_at), also after the release; Vapi's error text is kept after
--      "legal_hold: ".
--   4. A claimed row is not a sent row (review on #232). The worker claims a batch, then sends one request at a time,
--      so the claim alone never proves a request went out. New columns provider_deletions.dispatched_at (when the
--      dispatch step last answered 'go') and dispatched_attempt (the attempt it let go whose answer is still out; null
--      when none is), and new server-only zella_provider_deletion_dispatch(id, claim): the worker calls it right before
--      each request with its claim's number (item 17). Under the hold lock (the one zella_legal_hold_place takes) it
--      answers 'go' and stamps both, 'cancelled' when the business is on hold (the row is cancelled), 'held' for a row a
--      hold left in flight (item 15), 'stale' when the row was claimed again since that claim (a worker whose claim
--      timed out never sends a second request; CodeAnt on #232), or 'not_sending'. The worker sends only on 'go'.
--   5. The trigger takes the same hold lock before it reads the hold, in its own statement, so a deletion queued while
--      a hold is being placed (or the other way round) is seen by the other one: never queued under a hold.
--   6. On apply: rows already in sending are stamped (dispatched_at, dispatched_attempt) because the earlier worker sent
--      right after its claim: they may have been sent. The file can't tell an earlier worker's claim from one the new
--      worker made and never sent, so it assumes the worst: a later hold alerts for such a row and never cancels it
--      silently (D-111). For a business already on hold, its queued and failed deletions are cancelled now (the trigger
--      only sees later writes), its rows in sending are marked held (item 10), and, since they may have been sent, the
--      same urgent provider_deletion_sent_before_hold alert as placing a hold is raised, once per business (D-111;
--      CodeAnt on #232). The earlier worker never runs with this file (DEPLOY below).
--   7. The dispatch step can't hold a lock across the request to Vapi, so a hold placed between "go" and the request
--      can't stop it (an unclear answer never blocks a hold; owner decision D-111, 5 Dec 2026). Such a row counts as
--      "may have been sent": the alert and the audit say that, never "already sent" (NN-11).
--   8. zella_provider_deletion_result takes the hold lock before it touches the row (the trigger takes it on a failed
--      result), the same order as placing a hold: the two queue instead of deadlocking.
--   9. On apply, legal_holds is locked (share mode) before the reconciliation in 6, so a release in progress is waited
--      for and a business released meanwhile keeps its deletions queued.
--   10. held_at: set on a row a hold leaves in flight (2 (d)). A failed answer for it is cancelled, also after the
--      release, so it is never retried without a person (review 6201847052); done and not_found are recorded normally.
--   11. zella_provider_deletion_result clears dispatched_attempt when it records an answer: nothing is out any more.
--   12. A late answer for a row a hold cancelled while an earlier request was still out (2 (c)) is recorded as it
--      happened: done and not_found become the row's status; a failed one leaves it cancelled.
--   13. zella_provider_deletions_claim counts an attempt only once its request was let go (it may have been sent; a
--      'go' whose answer was lost counts too): reclaiming a row whose current attempt was never let go keeps its attempt
--      number, so an outage of the dispatch step never uses up the 10 attempts. A recorded failed answer always counts,
--      also one the worker records without asking the dispatch step (an unsupported provider, kind or id, which can
--      never be sent): such a row ends as a dead letter with its alert after 10 (item 14), never retried for ever
--      (CodeAnt on #232). The live switch, the hold filter and the cap are unchanged.
--   14. Dead letter (ARC-4, AUT-4, AUT-5; reviews on #232): the tenth failed attempt no longer leaves the row stranded
--      as failed. zella_provider_deletion_result makes it 'dead_letter' (last_error "attempts_exhausted: <Vapi's
--      error>") and raises an actionable alert (provider_deletion_failed, naming the business and the retry function).
--      It is never claimed again by itself. Attempts can still pass 10 with no request reaching Vapi (a 'go' whose answer
--      was lost; a row the worker can't send; the earlier counter before this file): such a row ends as a visible dead letter, not stranded. A row the
--      trigger cancelled (a hold) never becomes a dead letter.
--   15. A row a hold left in flight (held_at) is never let go again by the worker, also after the release: the claim
--      skips it and the dispatch step answers 'held'. Its late answer is still recorded. Only a person puts it back.
--   16. zella_provider_deletion_retry(actor, id, reason), server only, only for a Zella Voice owner (owner decision
--      D-118: the owner or the partner, D-80; owner-provision-business asks for a fresh two step code first): puts a
--      dead letter, or a row a hold left in flight, back in the queue with attempts from 0.
--      Refused while the business is on hold (LEGAL_HOLD) and for any other row (NOT_RETRYABLE). Audited
--      (provider_deletion.retried, with the reason).
--   17. Each claim has its own number (claim_seq, never reset, also not by a retry): the claim hands it to the worker
--      with the row, and the worker passes it back with the result (the new four-argument
--      zella_provider_deletion_result). The current claim's answer is recorded as always. A late answer from an earlier
--      claim (for example after an owner's retry, before or after the new claim) is recorded as that claim's: done or
--      not_found finishes the row (Vapi no longer has the call); failed is 'stale' and never counts against the current
--      attempt. The three-argument function stays for the earlier worker.
--   18. On apply: a tenth failure the earlier result function left as failed (never claimed again, and not a dead letter
--      a person could retry) becomes a dead letter now, with the alert of item 14 (CodeAnt on #232). A business on hold
--      had its failed rows cancelled by item 6 first.
--   Items 8, 11, 12 and 14 change zella_provider_deletion_result and items 13, 15 and 17 zella_provider_deletions_claim by
--   exact text changes, each archived first (production's md5 aa01a2b3657bb4827a934d2f2e4a7275 and
--   e4051e6ce14eb53580f892df4b359e82, sql/zella_privacy_retention.sql).
--   ISOLATION AND LOCKS: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock, then the hold lock.
--
-- VERSION GUARD (DB-3): zella_legal_hold_place, zella_provider_deletion_result and zella_provider_deletions_claim must
-- be production's (sql/zella_data_retention.sql, sql/zella_privacy_retention.sql) or this file's; the status check
-- production's list or this file's; the trigger, dispatch and retry functions absent or this file's; the new columns
-- absent or of this file's type. Otherwise VERSION_MISMATCH and nothing changes.
-- SAFE TO RUN TWICE (DB-2): every step checks what is there first.
-- WHO CAN DO WHAT AFTER: placing a hold needs security.manage (unchanged); retrying a stopped deletion is for a Zella
-- Voice owner only (D-118); the deletion queue is server only.
-- VERIFY: select md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure));  -- see the guard
-- TESTS: tests/legal_hold_deletions/run.sh, test.sql and race.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_legal_hold_deletions_rollback.sql restores the three functions, the status
-- check and the columns exactly and drops the trigger and the dispatch and retry functions; it refuses while any deletion is
-- cancelled or a dead letter (a person decides about those first) or a deletion a hold left in flight is still
-- sending. Run it BEFORE
-- the earlier provider-deletions worker goes back; if it refuses, keep the guarded worker.
-- DEPLOY: with the owner's approval (NN-4), the provider-deletions edge function from this pull request FIRST, then at
-- least 10 minutes later this file (docs/admin/DEPLOY_ORDER.md): before this file the new worker's dispatch call fails,
-- so it sends nothing (fails closed); the wait lets any run of the earlier worker end, so the earlier worker (which
-- sends a claimed row without the dispatch step) never runs with this file (CodeAnt on #232). vapi_deletion_live stays as it is.
-- Rules: PRV-4, NN-3, NN-6, ARC-2, ARC-4, AUT-4, OBS-2, DB-1 to DB-4, DB-12, DB-13, QA-3.
begin;

do $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed (it is %)', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the hold lock: no hold is placed, and no deletion queued, while this file runs
select pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));

do $$
declare s constant text := 'public.zella_legal_hold_place(uuid,uuid,text)'; h text; c text; v_ids uuid[]; v_dead uuid[]; r record;
begin
  if to_regprocedure(s) is null or to_regclass('public.provider_deletions') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_retention_on_hold(uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if h not in ('36b7984955df89696bdd811d92048c21', 'c9e3588829277923f422ac0e2e3bde52') then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s, h;
  end if;
  select pg_get_constraintdef(oid) into c from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_status_check';
  if c is distinct from 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text])))'
     and c is distinct from 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text, ''cancelled''::text, ''dead_letter''::text])))' then
    raise exception 'VERSION_MISMATCH: provider_deletions_status_check is not the version this file was written for';
  end if;
  if to_regprocedure('public.zella_provider_deletion_hold_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_hold_trg()'))) <> '2f6c7de3e226cc020e38e50fc3555324' then
    raise exception 'VERSION_MISMATCH: a different zella_provider_deletion_hold_trg() already exists';
  end if;
  if to_regprocedure('public.zella_provider_deletion_result(uuid,text,text,bigint)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_result(uuid,text,text,bigint)'))) <> 'f7d5757a823bfc171324ab490ac236d3' then
    raise exception 'VERSION_MISMATCH: a different zella_provider_deletion_result(uuid,text,text,bigint) already exists';
  end if;
  if to_regprocedure('public.zella_provider_deletion_retry(uuid,uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_retry(uuid,uuid,text)'))) <> '556be9cbbed527505cd526270871e753' then
    raise exception 'VERSION_MISMATCH: a different zella_provider_deletion_retry(uuid,uuid,text) already exists';
  end if;
  if to_regprocedure('public.zella_provider_deletion_dispatch(uuid)') is not null then
    raise exception 'VERSION_MISMATCH: zella_provider_deletion_dispatch(uuid) exists (this file has the claim-checked one only)';
  end if;
  if to_regprocedure('public.zella_provider_deletion_dispatch(uuid,bigint)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_dispatch(uuid,bigint)'))) <> 'acf22a8df2b09da073c233716a3fc774' then
    raise exception 'VERSION_MISMATCH: a different zella_provider_deletion_dispatch(uuid,bigint) already exists';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions'
              and ((column_name in ('dispatched_at', 'held_at') and data_type <> 'timestamp with time zone')
                or (column_name = 'dispatched_attempt' and data_type <> 'integer')
                or (column_name = 'claim_seq' and data_type <> 'bigint'))) then
    raise exception 'VERSION_MISMATCH: a provider_deletions column this file adds exists with another type';
  end if;
  if h = '36b7984955df89696bdd811d92048c21' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_legal_hold_deletions', s, pg_get_functiondef(s::regprocedure), h) on conflict (migration, signature) do nothing;
  end if;
  -- 1 and 14. cancelled (by a hold) and dead_letter (the cap reached, a person decides)
  if c not like '%dead_letter%' then
    alter table public.provider_deletions drop constraint provider_deletions_status_check;
    alter table public.provider_deletions add constraint provider_deletions_status_check
      check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found', 'cancelled', 'dead_letter']));
  end if;
  -- 4. dispatched_at: when the dispatch step last answered 'go' for this row (null: it never did).
  --    dispatched_attempt: the attempt it let go whose answer is still outstanding (null: none outstanding).
  -- 10. held_at: when a hold left this row in flight (sending, let go); a failed answer is then cancelled, also after
  --    the release.
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions' and column_name = 'dispatched_at') then
    alter table public.provider_deletions add column dispatched_at timestamptz;
    -- 6. the earlier worker sent each claimed row right after its claim: rows in sending now may have been sent
    update public.provider_deletions set dispatched_at = next_attempt_at where status = 'sending';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions' and column_name = 'dispatched_attempt') then
    alter table public.provider_deletions add column dispatched_attempt integer;
    update public.provider_deletions set dispatched_attempt = attempts where status = 'sending' and dispatched_at is not null;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions' and column_name = 'held_at') then
    alter table public.provider_deletions add column held_at timestamptz;
  end if;
  -- 17. claim_seq: each claim's own number (never reset, also not by a retry), handed to the worker with the row and
  --    passed back with the result, so a late answer is matched to its own claim
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions' and column_name = 'claim_seq') then
    alter table public.provider_deletions add column claim_seq bigint not null default 0;
  end if;
  -- 6. a business already on hold: its queued and failed deletions are cancelled now (the trigger sees later writes only).
  -- 9. a release in progress is waited for first (release updates legal_holds; share mode blocks it until this commits)
  lock table public.legal_holds in share mode;
  update public.provider_deletions d set status = 'cancelled', done_at = now(),
         last_error = left('legal_hold' || coalesce(': ' || d.last_error, ''), 300)
   where d.status in ('queued', 'failed') and d.business_id is not null and public.zella_retention_on_hold(d.business_id);
  -- 10. and its rows in flight are marked held, so a failed answer is cancelled also after the release
  with k as (
    update public.provider_deletions d set held_at = now()
     where d.status = 'sending' and d.held_at is null and d.business_id is not null and public.zella_retention_on_hold(d.business_id)
    returning d.business_id)
  select coalesce(array_agg(business_id), '{}') into v_ids from k;
  -- 6. D-111 (CodeAnt on #232): they may have been sent (item 6), so the business gets the same urgent alert as when a
  --    hold is placed, once per hold (its dedupe key), naming the business and the count only
  for r in select b, count(*) as n, (select id from public.legal_holds where business_id = b and released_at is null order by placed_at desc limit 1) as hold
             from unnest(v_ids) b group by b loop
    perform public.zella_platform_alert('provider_deletion_sent_before_hold', 'A call deletion may have been sent when a legal hold was placed',
      r.n || ' call deletion(s) at Vapi may have been sent for this business, which was already on a legal hold when this change was applied. Check each result and tell counsel.',
      'urgent', r.b, 'legal_hold:' || r.hold::text, jsonb_build_object('legal_hold_id', r.hold, 'may_have_been_sent', r.n));
  end loop;
  -- 18. a tenth failure the earlier result function left as failed (never claimed again, CodeAnt on #232) is a dead
  --    letter now, with the alert a tenth failure raises from now on; a business on hold had its failed rows cancelled
  --    above
  with x as (
    update public.provider_deletions d set status = 'dead_letter', last_error = left('attempts_exhausted: ' || coalesce(d.last_error, ''), 300)
     where d.status = 'failed' and d.attempts >= 10
    returning d.id)
  select coalesce(array_agg(id), '{}') into v_dead from x;
  for r in select d.id, d.business_id, d.last_error from public.provider_deletions d where d.id = any (v_dead) loop
    perform public.zella_platform_alert('provider_deletion_failed', 'A call could not be deleted at Vapi',
      left('Stopped after 10 attempts (' || coalesce(nullif(substring(r.last_error from length('attempts_exhausted: ') + 1), ''), 'no answer')
        || '). Check the call at Vapi, then retry it with zella_provider_deletion_retry, or leave it.', 300),
      'warning', r.business_id, r.id::text);
  end loop;
end $$;

-- 8. the result path takes the hold lock before the row lock; 11. a recorded answer leaves nothing outstanding; 12. the
-- late answer of an earlier request for a row a hold cancelled is recorded as it happened (done, not_found) or leaves
-- it cancelled (failed). Exact text changes; production's version archived first.
do $$
declare s constant text := 'public.zella_provider_deletion_result(uuid,text,text)'; d text; h text;
  o constant text := E'begin\n  if p_outcome not in';
  n constant text := E'begin\n  -- zella_legal_hold_deletions: the hold lock before the row lock, as when a hold is placed (no deadlock)\n  perform pg_advisory_xact_lock(hashtextextended(''zella_legal_holds'', 0));\n  if p_outcome not in';
  o2 constant text := E'         done_at = case when p_outcome in (''done'', ''not_found'') then now() end,';
  n2 constant text := E'         dispatched_attempt = null,   -- zella_legal_hold_deletions: this answer is recorded, none outstanding\n         done_at = case when p_outcome in (''done'', ''not_found'') then now() end,';
  o3 constant text := E'  if not found then return ''not_sending''; end if;';
  o4 constant text := E'  if p_outcome = ''failed'' and (select attempts from public.provider_deletions where id = p_id) >= 10 then\n'
    || E'    perform public.zella_platform_alert(''provider_deletion_failed'', ''A call could not be deleted at Vapi'', left(p_error, 300), ''warning'', null, p_id::text);\n'
    || E'  end if;';
  n4 constant text := E'  -- zella_legal_hold_deletions: the tenth failed attempt makes a dead letter (ARC-4, AUT-5), never a row left\n'
    || E'  -- stranded as failed: a person checks it at Vapi and retries it (zella_provider_deletion_retry) or leaves it. A\n'
    || E'  -- row the trigger cancelled (a hold) stays cancelled.\n'
    || E'  if p_outcome = ''failed'' and (select attempts from public.provider_deletions where id = p_id) >= 10 then\n'
    || E'    update public.provider_deletions set status = ''dead_letter'', last_error = left(''attempts_exhausted: '' || coalesce(p_error, ''''), 300)\n'
    || E'     where id = p_id and status = ''failed'';\n'
    || E'    if found then\n'
    || E'      perform public.zella_platform_alert(''provider_deletion_failed'', ''A call could not be deleted at Vapi'',\n'
    || E'        left(''Stopped after 10 attempts ('' || coalesce(p_error, ''no answer'') || ''). Check the call at Vapi, then retry it with zella_provider_deletion_retry, or leave it.'', 300),\n'
    || E'        ''warning'', (select business_id from public.provider_deletions where id = p_id), p_id::text);\n'
    || E'    end if;\n'
    || E'  end if;';
  n3 constant text := E'  if not found then\n'
    || E'    -- zella_legal_hold_deletions: a hold cancelled this row while an earlier request was still out: its late answer\n'
    || E'    -- is recorded as it happened (done, not_found); a failed one leaves it cancelled, never retried\n'
    || E'    update public.provider_deletions set status = p_outcome, done_at = now(), dispatched_attempt = null\n'
    || E'     where id = p_id and status = ''cancelled'' and dispatched_attempt is not null and last_error like ''legal_hold%''\n'
    || E'       and p_outcome in (''done'', ''not_found'');\n'
    || E'    if found then return p_outcome; end if;\n'
    || E'    if exists (select 1 from public.provider_deletions where id = p_id and status = ''cancelled'' and dispatched_attempt is not null\n'
    || E'                and last_error like ''legal_hold%'') then return ''cancelled''; end if;\n'
    || E'    return ''not_sending'';\n'
    || E'  end if;';
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  if h = '677951d71298282e58991405b6d1f5da' then return; end if;
  if h <> 'aa01a2b3657bb4827a934d2f2e4a7275' then raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s, h; end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 or (length(d) - length(replace(d, o2, ''))) / length(o2) <> 1
     or (length(d) - length(replace(d, o3, ''))) / length(o3) <> 1 or (length(d) - length(replace(d, o4, ''))) / length(o4) <> 1 then
    raise exception 'VERSION_MISMATCH: % block not found once', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_legal_hold_deletions', s, d, h) on conflict (migration, signature) do nothing;
  execute replace(replace(replace(replace(d, o, n), o2, n2), o3, n3), o4, n4);
end $$;

-- 13. the claim counts an attempt only when the previous one reached Vapi: a row reclaimed while its current attempt
-- was never let go (dispatched_attempt is not that attempt) keeps its attempt number, so an outage of the dispatch step
-- never uses up the 10 attempts. The live switch, the hold filter and the cap are unchanged. Exact text change;
-- production's version (sql/zella_privacy_retention.sql) archived first.
do $$
declare s constant text := 'public.zella_provider_deletions_claim(integer)'; d text; h text;
  o constant text := E'set status = ''sending'', attempts = attempts + 1, next_attempt_at = now()';
  o2 constant text := E'       and (business_id is null or not public.zella_retention_on_hold(business_id))\n';
  o3 constant text := E'returning d.id, d.provider, d.object_kind, d.external_id)';
  n3 constant text := E'returning d.id, d.provider, d.object_kind, d.external_id, d.claim_seq)';
  o4 constant text := E'''external_id'', external_id)';
  n4 constant text := E'''external_id'', external_id, ''claim'', claim_seq)';
  n2 constant text := E'       and (business_id is null or not public.zella_retention_on_hold(business_id))\n'
    || E'       -- zella_legal_hold_deletions: a row a hold left in flight is never claimed again; a person decides\n'
    || E'       and held_at is null\n';
  n constant text := E'set status = ''sending'',\n'
    || E'           -- zella_legal_hold_deletions: no new attempt when the current one never reached Vapi\n'
    || E'           attempts = case when d.status = ''sending'' and d.dispatched_attempt is distinct from d.attempts then d.attempts else d.attempts + 1 end,\n'
    || E'           claim_seq = d.claim_seq + 1,   -- zella_legal_hold_deletions: this claim''s own number, passed back with the result\n'
    || E'           next_attempt_at = now()';
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  if h = '0442e14bd66ee8e073e30b02cf2dc787' then return; end if;
  if h <> 'e4051e6ce14eb53580f892df4b359e82' then raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s, h; end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 or (length(d) - length(replace(d, o2, ''))) / length(o2) <> 1
     or (length(d) - length(replace(d, o3, ''))) / length(o3) <> 1 or (length(d) - length(replace(d, o4, ''))) / length(o4) <> 1 then
    raise exception 'VERSION_MISMATCH: % block not found once', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_legal_hold_deletions', s, d, h) on conflict (migration, signature) do nothing;
  execute replace(replace(replace(replace(d, o, n), o2, n2), o3, n3), o4, n4);
end $$;

CREATE OR REPLACE FUNCTION public.zella_legal_hold_place(p_actor uuid, p_business uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_reason text := left(btrim(coalesce(p_reason, '')), 300); h public.legal_holds; v_cancelled integer; v_sent integer; v_left integer;
begin
  if not public.zella_actor_can(p_actor, 'security.manage') then raise exception 'NOT_ALLOWED'; end if;
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  if not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  -- the same lock as a purge's removal, so a hold never lands in the middle of one
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  if public.zella_retention_on_hold(p_business) then raise exception 'ALREADY_ON_HOLD'; end if;
  -- refused while a purge run is removing this business's files (sql/zella_retention_purge.sql); once it stops, the
  -- remaining files of a business on hold are never removed
  if to_regclass('public.retention_purge_runs') is not null then
    if (select exists (select 1 from public.retention_purge_runs r join public.business_verification_documents d on d.file_path = any (r.file_paths)
                        where r.status in ('running', 'files_pending') and d.business_id = p_business)) then
      raise exception 'PURGE_IN_PROGRESS';
    end if;
  end if;
  insert into public.legal_holds (business_id, reason, placed_by) values (p_business, v_reason, p_actor) returning * into h;
  -- zella_legal_hold_deletions: the hold wins, by status (the dispatch step takes this same lock):
  --   queued: cancelled;
  --   failed or dead_letter: cancelled (its last answer was recorded);
  --   sending, its current attempt never let go (dispatched_attempt is not that attempt): cancelled, also when an
  --     earlier attempt was let go;
  --   sending, its current attempt let go (dispatched_attempt = attempts): not cancelled, marked held (held_at), its
  --     result still recorded (a failed one cancelled, also after the release).
  -- May have been sent (alerted, D-111): every row in sending with a request still out (dispatched_attempt not null),
  -- whether left in flight or cancelled. It never stops the hold.
  select count(*) into v_sent from public.provider_deletions
   where business_id = p_business and status = 'sending' and dispatched_attempt is not null;
  with c as (
    update public.provider_deletions set status = 'cancelled', last_error = 'legal_hold', done_at = now()
     where business_id = p_business
       and (status in ('queued', 'failed', 'dead_letter') or (status = 'sending' and dispatched_attempt is distinct from attempts)) returning 1)
  select count(*) into v_cancelled from c;
  with k as (
    update public.provider_deletions set held_at = now()
     where business_id = p_business and status = 'sending' and dispatched_attempt = attempts returning 1)
  select count(*) into v_left from k;
  if v_sent > 0 then
    -- let go by the worker before the hold: the request may have reached Vapi, or may not yet (never "already sent", NN-11)
    perform public.zella_platform_alert('provider_deletion_sent_before_hold', 'A call deletion may have been sent when a legal hold was placed',
      v_sent || ' call deletion(s) at Vapi may have been sent for this business when the legal hold was placed. Check each result and tell counsel.',
      'urgent', p_business, 'legal_hold:' || h.id::text, jsonb_build_object('legal_hold_id', h.id, 'may_have_been_sent', v_sent));
  end if;
  perform public.zella_actor_audit(p_actor, 'business.legal_hold_placed', 'legal_hold', h.id, p_business, null,
    jsonb_build_object('reason', v_reason, 'deletions_cancelled', v_cancelled, 'deletions_may_have_been_sent', v_sent));
  return to_jsonb(h);
end $function$;

create or replace function public.zella_provider_deletion_hold_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- a deletion queued while the business is on hold, or a failed answer for one the hold left in flight (held_at, also
  -- after the release), is never tried again: it is cancelled, keeping Vapi's error text
  if new.business_id is null or new.status not in ('queued', 'failed') or (tg_op = 'UPDATE' and old.status is not distinct from new.status) then
    return new;
  end if;
  -- the hold lock first, in its own statement: the hold read below then sees a hold placed by a transaction that
  -- committed while this one waited, and a hold placed after this waits for this row and cancels it
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  if new.held_at is not null or public.zella_retention_on_hold(new.business_id) then
    new.last_error := left('legal_hold' || coalesce(': ' || new.last_error, ''), 300);
    new.status := 'cancelled'; new.done_at := now();
  end if;
  return new;
end $$;
revoke all on function public.zella_provider_deletion_hold_trg() from public, anon, authenticated, service_role;

-- 4. the worker's step right before each request (server key only), with its claim's number: 'go' (stamped),
-- 'cancelled' (the business is on hold: the row is cancelled and never sent), 'held' (a hold left it in flight: never
-- again without a person), 'stale' (an earlier claim: the row was claimed again since) or 'not_sending' (not claimed,
-- or cancelled meanwhile)
create or replace function public.zella_provider_deletion_dispatch(p_id uuid, p_claim bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare v public.provider_deletions;
begin
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  select * into v from public.provider_deletions where id = p_id for update;
  if not found or v.status <> 'sending' then return 'not_sending'; end if;
  -- only the worker holding the current claim is let go (item 17): one whose claim timed out and was reclaimed meanwhile
  -- gets 'stale' and sends nothing, so the row never has two requests out (CodeAnt on #232)
  if p_claim is null or p_claim <> v.claim_seq then return 'stale'; end if;
  -- a row a hold left in flight is never let go again by the worker, also after the release: a person decides
  -- (zella_provider_deletion_retry); its late answer is still recorded
  if v.held_at is not null then return 'held'; end if;
  if v.business_id is not null and public.zella_retention_on_hold(v.business_id) then
    update public.provider_deletions set status = 'cancelled', last_error = 'legal_hold', done_at = now() where id = p_id;
    return 'cancelled';
  end if;
  -- this attempt's request is now out (its answer outstanding until recorded)
  update public.provider_deletions set dispatched_at = now(), dispatched_attempt = v.attempts where id = p_id;
  return 'go';
end $$;
revoke all on function public.zella_provider_deletion_dispatch(uuid, bigint) from public, anon, authenticated;
grant execute on function public.zella_provider_deletion_dispatch(uuid, bigint) to service_role;

-- 17. the result with its claim's number (the provider-deletions worker from this pull request): the current claim's
-- answer is recorded as always (the three-argument function); a late answer from an earlier claim is recorded as that
-- claim's: done or not_found (Vapi no longer has the call) finishes the row; failed is 'stale' and is never counted
-- against the current attempt. A finished row answers 'not_sending'. Server key only.
create or replace function public.zella_provider_deletion_result(p_id uuid, p_outcome text, p_error text, p_claim bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare v public.provider_deletions;
begin
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  if p_outcome not in ('done', 'failed', 'not_found') then raise exception 'BAD_OUTCOME'; end if;
  select * into v from public.provider_deletions where id = p_id for update;
  if not found or v.status in ('done', 'not_found') then return 'not_sending'; end if;
  if p_claim is null or p_claim > v.claim_seq then raise exception 'BAD_CLAIM'; end if;
  if v.status = 'sending' and p_claim = v.claim_seq then
    return public.zella_provider_deletion_result(p_id, p_outcome, p_error);
  end if;
  if p_outcome in ('done', 'not_found') then
    update public.provider_deletions set status = p_outcome, done_at = now(), dispatched_attempt = null where id = p_id;
    return p_outcome;
  end if;
  return 'stale';
end $$;
revoke all on function public.zella_provider_deletion_result(uuid, text, text, bigint) from public, anon, authenticated;
grant execute on function public.zella_provider_deletion_result(uuid, text, text, bigint) to service_role;

-- 16. a Zella Voice owner puts a dead letter, or a row a hold left in flight, back in the queue (owner decision D-118:
-- the owner or the partner, D-80; server key only, with the owner's id, called by owner-provision-business with a fresh
-- two step code): attempts start again from 0. The owner rule is sql/zella_platform_approvers.sql's
-- zella_platform_is_approver once that file is applied, the zella_owner role before it (fails closed: anyone else is
-- OWNER_REQUIRED). Refused while the business is on hold (LEGAL_HOLD) and for any other row (NOT_RETRYABLE). Audited
-- (provider_deletion.retried, with the reason).
create or replace function public.zella_provider_deletion_retry(p_actor uuid, p_id uuid, p_reason text) returns text
language plpgsql security definer set search_path = '' as $$
declare v public.provider_deletions; v_reason text := left(btrim(coalesce(p_reason, '')), 300); v_owner boolean;
begin
  -- one owner rule (ARC-7): the D-80 rule where it exists (called by name only then), the owner role before it
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is not null then
    execute 'select public.zella_platform_is_approver($1)' into v_owner using p_actor;
  else
    v_owner := public.zella_actor_role(p_actor) is not distinct from 'zella_owner';
  end if;
  if not coalesce(v_owner, false) then raise exception 'OWNER_REQUIRED'; end if;
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  select * into v from public.provider_deletions where id = p_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if v.business_id is not null and public.zella_retention_on_hold(v.business_id) then raise exception 'LEGAL_HOLD'; end if;
  if not (v.status = 'dead_letter' or (v.status = 'sending' and v.held_at is not null)) then raise exception 'NOT_RETRYABLE'; end if;
  update public.provider_deletions set status = 'queued', attempts = 0, dispatched_attempt = null, held_at = null,
         done_at = null, next_attempt_at = now()
   where id = p_id;
  perform public.zella_actor_audit(p_actor, 'provider_deletion.retried', 'provider_deletion', v.id, v.business_id,
    jsonb_build_object('status', v.status, 'attempts', v.attempts, 'held', v.held_at is not null),
    jsonb_build_object('status', 'queued', 'reason', v_reason));
  return 'queued';
end $$;
revoke all on function public.zella_provider_deletion_retry(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.zella_provider_deletion_retry(uuid, uuid, text) to service_role;

drop trigger if exists zella_provider_deletion_hold on public.provider_deletions;
create trigger zella_provider_deletion_hold before insert or update of status on public.provider_deletions
  for each row execute function public.zella_provider_deletion_hold_trg();

do $$
begin
  if md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure)) <> 'c9e3588829277923f422ac0e2e3bde52' then
    raise exception 'PATCH_FAILED: zella_legal_hold_place is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_provider_deletion_result(uuid,text,text)'::regprocedure)) <> '677951d71298282e58991405b6d1f5da' then
    raise exception 'PATCH_FAILED: zella_provider_deletion_result is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_provider_deletion_result(uuid,text,text,bigint)'::regprocedure)) <> 'f7d5757a823bfc171324ab490ac236d3' then
    raise exception 'PATCH_FAILED: zella_provider_deletion_result(uuid,text,text,bigint) is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_provider_deletion_retry(uuid,uuid,text)'::regprocedure)) <> '556be9cbbed527505cd526270871e753' then
    raise exception 'PATCH_FAILED: zella_provider_deletion_retry is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_provider_deletions_claim(integer)'::regprocedure)) <> '0442e14bd66ee8e073e30b02cf2dc787' then
    raise exception 'PATCH_FAILED: zella_provider_deletions_claim is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_provider_deletion_hold_trg()'::regprocedure)) <> '2f6c7de3e226cc020e38e50fc3555324'
     or md5(pg_get_functiondef('public.zella_provider_deletion_dispatch(uuid,bigint)'::regprocedure)) <> 'acf22a8df2b09da073c233716a3fc774' then
    raise exception 'PATCH_FAILED: the trigger or dispatch function is not this file''s version';
  end if;
end $$;

commit;
