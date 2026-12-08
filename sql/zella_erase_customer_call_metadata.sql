-- Zella Voice: erasing a customer also clears calls.metadata, keeping only the keys the call triggers read
-- (owner decision D-139, follow up 1; PRV-5). Stacked on PR #686 (sql/zella_erase_customer_everything.sql).
--
-- PURPOSE: calls.metadata holds what the voice provider sent about the call (caller name, number, analysis). #686 left it,
-- because the billing, usage and integrity triggers on calls read it. While testing, a second problem showed: the
-- erasure clears a call's transcript and summary, and zella_call_integrity_trg then turns a short answered call (up to
-- missed_call_max_seconds) with no transcript and no summary into a missed call, and zella_calls_to_callbacks opens a
-- missed-call callback. That happens with production's erasure too.
-- WHAT:
--   1. zella_erase_customer_records: calls.metadata keeps only ended_reason, awaiting_report, ai_failure_handled
--      (zella_call_integrity_trg), awaiting_report and ended_at_source (zella_calls_usage_trg, zella_process_call_usage),
--      spam and is_spam (zella_billing_call_trg, zella_billing_charge_call), and reconcile_attempts, reconcile_claimed_at
--      and reconcile_status (zella_calls_to_reconcile), and provider_status_rank (zella_record_call_status refuses a
--      status event older than the last one by it; found by review). Everything else is removed. Billing sees the same call, so
--      zella_billing_charge_call answers 'unchanged': no second charge. A call still waiting for its report (no
--      outcome yet, awaiting_report or never ended) gets reconcile_attempts 6 and reconcile_status 'erased', so
--      reconciliation never fetches the provider's copy and writes the transcript, summary, recording or number back
--      (found by review). Calls not waiting for a report keep exactly the keys they had.
--   2. zella_erase_customer: the call summary becomes '[removed]' instead of null, so the integrity trigger never takes
--      an erased call for a missed one: no missed-call flag and no new callback.
--   3. Late details for an erased customer are thrown away (owner decision D-232, 6 Dec 2026; found by review): the
--      erasure marks every call of the customer (metadata.erased, kept with the keys above), and the provider's late
--      writers return 'ignored' for a marked call, writing nothing: the end-of-call report (zella_record_inbound_call,
--      so no transcript, summary, recording, number, callback or lead comes back), a status event
--      (zella_record_call_status) and reconciliation (zella_reconcile_call). The report and status writers read the
--      call under its row lock, which the erasure also takes, so a report that arrives while the erasure runs waits for
--      it and is then thrown away; a worker that claimed the call before the erasure is stopped the same way.
--      Production's versions only: zella_record_inbound_call 0433ab15543896cf928ce57e09803140 ->
--      91756805fb56d94e0d57f8657d77bc4a, zella_record_call_status c4ac79f28fbb18da79ac49839f278236 ->
--      4b9b7bacbf9dd67a289a5b889fba3811, zella_reconcile_call 3ce8361c504180cd05c1def66c7914a1 ->
--      5c1dd2c5d4b24c8f13aee8c7afec9cf6. Replacing a function takes no table lock; lock_timeout 5s bounds any wait (AI-12).
--   4. Callbacks (D-232): the erasure closes the customer's open callbacks, and those made from their calls, exactly as
--      production's do-not-contact trigger does (status 'cancelled', outcome 'do_not_contact', auto_call off), because
--      that trigger does not fire for a customer who was already do not contact. So none is dialed or worked again. A
--      callback made from their call with no customer key also loses its number, summary, note, free-text outcome and its
--      attempts' notes and errors (zella_erase_customer clears those only by customer). The result of a callback call
--      (zella_record_call_result) writes nothing for such a callback: it reads the callback under its row lock, which the
--      erasure takes too, so a result arriving during the erasure waits and then finds it closed ('ignored'); and it
--      returns 'ignored' for a callback made from a marked call of its own business whatever its status (the call must
--      belong to the callback's business: defence in depth, tenant review). Nothing is written for it, not even
--      an attempt row: the callback is already closed, and an attempt adds nothing the business needs.
--      zella_record_call_result: production's ee730b23207e031ccd62063f63a579d2 -> c04ea71c946470da8a9bc709a4bf7088.
--   Nothing else changes.
-- VERSION GUARD (DB-3): both functions must be #686's versions (or this file's); otherwise VERSION_MISMATCH and nothing
-- changes. zella_erase_customer_records c63e4a461987dc90c41edd5f0e09f75f -> 0184108cd86c06e9a09b049ebafd76c9;
-- zella_erase_customer (#686 on production, #215, #223, both):
--   362cee7b72d23a4a4a094d8b3a4eb5bc -> f405039f5f81f9911f4fb69498429c76, 60431401cbf06b4109a480359f58a202 -> d9c6da61a1709ebe3f02eb32c096d806,
--   01aa3a222348d4e00bb29e853151bb37 -> 5438933cde6b212d82071f8b294247d8, 90914265f389d48ccfe63932befee835 -> 9cfb0157b8bad9df6c06f427bdd926cd.
-- ORDER: right after sql/zella_erase_customer_everything.sql (PR #686). Runs at read committed only, after the schema
-- change lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (owners and admins of the business erase; everyone else refused).
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));  -- 0184108c...
-- TESTS: tests/erase_customer_call_metadata/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_call_metadata_rollback.sql restores all six functions exactly;
-- run it before #686's rollback. It refuses (ROLLBACK_BLOCKED, naming the count, nothing changed) while any erased call
-- exists: the restored late writers would ignore the mark, so a late report could write deleted details back. Roll
-- forward instead (chosen over leaving a fence: the fence is those writers). DEPLOY: database only, with the owner's
-- approval (NN-4).
-- Rules: PRV-5, BIL-3, BIL-4, COM-13, TEN-3, AI-12, DB-1 to DB-4, QA-3. Owner decisions: D-139, D-232.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '0184108cd86c06e9a09b049ebafd76c9') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '0184108cd86c06e9a09b049ebafd76c9')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- check public.zella_erase_customer(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('362cee7b72d23a4a4a094d8b3a4eb5bc', 'f405039f5f81f9911f4fb69498429c76', '60431401cbf06b4109a480359f58a202', 'd9c6da61a1709ebe3f02eb32c096d806', '01aa3a222348d4e00bb29e853151bb37', '5438933cde6b212d82071f8b294247d8', '90914265f389d48ccfe63932befee835', '9cfb0157b8bad9df6c06f427bdd926cd') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('362cee7b72d23a4a4a094d8b3a4eb5bc', 'f405039f5f81f9911f4fb69498429c76', '60431401cbf06b4109a480359f58a202', 'd9c6da61a1709ebe3f02eb32c096d806', '01aa3a222348d4e00bb29e853151bb37', '5438933cde6b212d82071f8b294247d8', '90914265f389d48ccfe63932befee835', '9cfb0157b8bad9df6c06f427bdd926cd')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '0184108cd86c06e9a09b049ebafd76c9') ? v then
    if (length(d) - length(replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');$o$, ''))) / length($o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');$o$, $n$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank', 'erased'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
                    -- every call is marked: a late report or status event for it is thrown away (D-232)
                    || jsonb_build_object('erased', true)
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');
  -- the customer's open callbacks, and those made from their calls, are closed as the do-not-contact trigger closes
  -- them (that trigger does not fire for a customer who was already do not contact), so none is dialed or worked
  -- again, and a late result for one is ignored (D-232)
  update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', completed_at = coalesce(completed_at, now()),
         auto_call = false, locked_at = null, updated_at = now()
   where business_id = p_business_id and (id = any (v_callbacks) or call_id = any (v_calls)) and status not in ('completed', 'cancelled');
  -- a callback made from their call before the caller was linked to them has no customer key, so zella_erase_customer
  -- leaves its number and words: cleared here, with its attempts' notes and errors
  update public.callback_attempts a set notes = null, error = null from public.callbacks b
   where b.id = a.callback_id and b.business_id = p_business_id and b.call_id = any (v_calls) and b.customer_id is null
     and a.business_id = p_business_id;
  update public.callbacks set contact_number = null, summary = null, note = null,
         outcome = case when outcome in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time')
                        then outcome when outcome is null then null else '[removed]' end
   where business_id = p_business_id and call_id = any (v_calls) and customer_id is null;$n$);
    if md5(d) <> jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '0184108cd86c06e9a09b049ebafd76c9') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '0184108cd86c06e9a09b049ebafd76c9') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
  -- change public.zella_erase_customer(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('362cee7b72d23a4a4a094d8b3a4eb5bc', 'f405039f5f81f9911f4fb69498429c76', '60431401cbf06b4109a480359f58a202', 'd9c6da61a1709ebe3f02eb32c096d806', '01aa3a222348d4e00bb29e853151bb37', '5438933cde6b212d82071f8b294247d8', '90914265f389d48ccfe63932befee835', '9cfb0157b8bad9df6c06f427bdd926cd') ? v then
    if (length(d) - length(replace(d, $o$recording_url = null, summary = null, from_number = null$o$, ''))) / length($o$recording_url = null, summary = null, from_number = null$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$recording_url = null, summary = null, from_number = null$o$, $n$recording_url = null, summary = '[removed]', from_number = null$n$);
    if md5(d) <> jsonb_build_object('362cee7b72d23a4a4a094d8b3a4eb5bc', 'f405039f5f81f9911f4fb69498429c76', '60431401cbf06b4109a480359f58a202', 'd9c6da61a1709ebe3f02eb32c096d806', '01aa3a222348d4e00bb29e853151bb37', '5438933cde6b212d82071f8b294247d8', '90914265f389d48ccfe63932befee835', '9cfb0157b8bad9df6c06f427bdd926cd') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure)) <> jsonb_build_object('362cee7b72d23a4a4a094d8b3a4eb5bc', 'f405039f5f81f9911f4fb69498429c76', '60431401cbf06b4109a480359f58a202', 'd9c6da61a1709ebe3f02eb32c096d806', '01aa3a222348d4e00bb29e853151bb37', '5438933cde6b212d82071f8b294247d8', '90914265f389d48ccfe63932befee835', '9cfb0157b8bad9df6c06f427bdd926cd') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer(uuid,uuid) differs'; end if;
  end if;
end $$;

-- D-232 (owner, 6 Dec 2026): late details for an erased customer are thrown away. The provider's late writers return
-- 'ignored' for a call the erasure marked (metadata.erased): the end-of-call report (zella_record_inbound_call), a
-- status event (zella_record_call_status), reconciliation (zella_reconcile_call) and a callback result for a callback
-- made from a marked call (zella_record_call_result). These are voice-path functions:
-- replacing them takes no table lock; the lock timeout bounds any wait (AI-12).
set local lock_timeout = '5s';
do $$
declare p record; d text; v text; f regprocedure;
begin
  for p in select * from (values
    ('public.zella_record_inbound_call(text,text,text,text,timestamp with time zone,timestamp with time zone,integer,text,text,text,text,boolean)', '0433ab15543896cf928ce57e09803140', '91756805fb56d94e0d57f8657d77bc4a', $o$  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  if found and c.outcome_at is not null and c.ended_at is not null then return 'ignored'; end if;$o$, $n$  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  -- D-232: a late report for a call of an erased customer is thrown away (the erasure marked the call; the row lock
  -- above waits for an erasure in progress, so nothing is written back and no callback or lead is made)
  if found and c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;
  if found and c.outcome_at is not null and c.ended_at is not null then return 'ignored'; end if;$n$),
    ('public.zella_record_call_status(text,text,text,text,text,text,timestamp with time zone,text)', 'c4ac79f28fbb18da79ac49839f278236', '4b9b7bacbf9dd67a289a5b889fba3811', $o$  v_cur := coalesce((c.metadata ->> 'provider_status_rank')::integer, 0);$o$, $n$  -- D-232: a late status event for a call of an erased customer is thrown away (the erasure marked the call; the
  -- row lock above waits for an erasure in progress)
  if c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;
  v_cur := coalesce((c.metadata ->> 'provider_status_rank')::integer, 0);$n$),
    ('public.zella_reconcile_call(text,integer,jsonb)', '3ce8361c504180cd05c1def66c7914a1', '5c1dd2c5d4b24c8f13aee8c7afec9cf6', $o$  if c.id is null then return 'unknown_call'; end if;$o$, $n$  if c.id is null then return 'unknown_call'; end if;
  -- D-232: an erased customer's call is never reconciled; a worker that read the call before the erasure is stopped
  -- by zella_record_inbound_call's own check under the row lock
  if c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;$n$),
    ('public.zella_record_call_result(text,uuid,text,text,text)', 'ee730b23207e031ccd62063f63a579d2', 'c04ea71c946470da8a9bc709a4bf7088', $o$    select status into v_status from public.callbacks where id = p_id for update;
    if v_status is null then return 'not_found'; end if;
    if v_status <> 'in_progress' then return 'ignored'; end if;$o$, $n$    select status into v_status from public.callbacks where id = p_id for update;
    if v_status is null then return 'not_found'; end if;
    -- D-232: nothing is written for an erased customer's callback. The erasure closes the customer's open callbacks
    -- under this row lock, so a result that arrives while it runs waits and then finds the callback closed; and a
    -- callback made from a call the erasure marked is ignored whatever its status.
    if exists (select 1 from public.callbacks b join public.calls k on k.id = b.call_id and k.business_id = b.business_id
                where b.id = p_id and k.metadata ->> 'erased' = 'true') then return 'ignored'; end if;
    if v_status <> 'in_progress' then return 'ignored'; end if;$n$)
  ) t(sig, from_md5, to_md5, old_text, new_text) loop
    f := to_regprocedure(p.sig);
    if f is null then raise exception 'VERSION_MISMATCH: % is missing', p.sig; end if;
    d := pg_get_functiondef(f); v := md5(d);
    continue when v = p.to_md5;   -- already applied
    if v <> p.from_md5 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p.sig; end if;
    if (length(d) - length(replace(d, p.old_text, ''))) / length(p.old_text) <> 1 then
      raise exception 'VERSION_MISMATCH: % block not found once', p.sig;
    end if;
    d := replace(d, p.old_text, p.new_text);
    if md5(d) <> p.to_md5 then raise exception 'VERSION_MISMATCH: unexpected new % definition', p.sig; end if;
    execute d;
    if md5(pg_get_functiondef(f)) <> p.to_md5 then raise exception 'VERSION_MISMATCH: stored % differs', p.sig; end if;
  end loop;
end $$;
commit;
