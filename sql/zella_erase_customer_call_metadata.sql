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
--      status event older than the last one by it; found by review), and followed_up_at when it holds a time (a missed call
--      the business marked followed up; without it zella_calls_page counted the erased call as an open missed call again,
--      CodeAnt on #690). Everything else is removed, who followed up too. Billing sees the same call, so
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
--      it and is then thrown away; a worker that claimed the call before the erasure is stopped the same way, and every
--      write of reconciliation looks at the mark again on the row as it is then (its first look takes no lock, so its
--      not found, provider error and not ended answers were written over the erasure's; CodeAnt on #690). The report
--      takes the call's customer FOR KEY SHARE before the call's row lock (the erasure's order since #686 locks the
--      customer before its first write). The same order, found by review: zella_record_call_status (an ended-with-error
--      event makes a callback through zella_call_integrity_trg, which needs the customer), zella_record_call_result
--      and zella_record_callback_attempt (an attempt can add a follow-up text for the customer) take the customer
--      first too; taken the other way round they deadlocked with an erasure (PostgreSQL ended one of the two; nothing
--      half done was kept, but the call event or the erasure failed). A writer outside this file that locks a
--      customer's row first and the customer later can still meet an erasure that way (listed in DEPLOY_ORDER).
--      A call not yet linked to anyone (found by review: a report from the customer's number during the erasure linked
--      the call and wrote its transcript, summary, recording and number, and last_contacted_at): the customer the report
--      matches by the caller's number is waited for (zella_customer_erased, #686) and dropped when erased.
--      Such a call goes with the customer (CodeAnt on #690, 23 Dec 2026: a late status event put the number back and made
--      a callback to it, and a late report made a new lead). A call stays unlinked until its report comes, so:
--        a. the erasure (zella_erase_customer_records) takes the business's unlinked incoming calls whose number matches this
--           customer alone, while late events can still write to them (no outcome or no end yet): number, words and the
--           call's messages and questions go, the provider's copy is queued for deletion, and the call is marked. Not taken:
--           a number two customers share (never guessed) and a finished call nobody is linked to;
--        b. new zella_erased_caller_call (no grants), used first by the report and the status event: an event for such a call,
--           or one not recorded yet, waits for the erasure under way, leaves only a marked call row with no number and no
--           words, and answers 'ignored', as for a linked call (so it is not charged either);
--        c. zella_calls_to_callbacks 6b0170a1493655d86778e306de462701 -> 7f15a855c55014d118e7e876d9affd21: a marked call
--           raises no missed call, needs-a-person notice or callback (zella_sweep_open_calls closes a call left open).
--      After the erasure the number matches nobody, so a new call from it is a new caller's, charged as usual.
--      Production's versions only: zella_record_inbound_call 0433ab15543896cf928ce57e09803140 ->
--      d0bd3221ceef26986259c8638c3f46a1, zella_record_call_status c4ac79f28fbb18da79ac49839f278236 ->
--      d07bd224b324fdecdced7b4e9900cfaa, zella_reconcile_call 640e83020f7a5f2799aa7860917ef605 (sql/zella_call_costs.sql's,
--      applied) -> fa9f2c5699c94097e99d7248fcabc597. Also sql/zella_quarantined_events.sql's (F-11, applied 23 Dec 2026)
--      zella_record_inbound_call d470d7f1e5fd1311b75c641a6d3a7242 -> 2144976c457f15ce64e1fe3c232252c9, with its kept
--      event block left as it is. That file accepts only production's version, so it goes BEFORE this one. Replacing a function takes no table lock; every lock waits at most 2 seconds
--      (lock_timeout, AI-12).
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
--      zella_record_call_result: production's ee730b23207e031ccd62063f63a579d2 -> 2f7018102c0a774db771a2d8d8251b77.
--      zella_record_callback_attempt (it also gives an erased customer's callback no late attempt): production's
--      c80bef3bd34071a67f5d4009a211dbac -> df4d1efd7ac9fdabe8b44c46567c81aa, after sql/zella_brand_name_full.sql
--      3144d213ba3264d63071aedd7b455c70 -> a3684419e3e86fd266bbd702e683e247, after sql/zella_contact_window.sql
--      27cd1c73299d6a92ea83394910abcc52 -> 6f57d47079afe2ebfaf38ad7f64c8ee0 (production before #255), after
--      sql/zella_staff_own_work.sql (#255, applied 23 Dec 2026: production's today) 21b68b0b0a694fb52b3599b98fbe820c -> 185f5390b7c2d9fa511f3dac921ab033, with that
--      file's own check (NOT_YOURS) left as it is. #255 refuses this file's version, so it goes BEFORE this one.
--   5. The lead and callback paths (D-232; found by review). A lead form or call that matched the customer while the
--      erasure ran used to append its note to the erased customer's row (zella_capture_lead's exact match updates
--      customers.notes after waiting for the erasure's row lock). New trigger zella_erased_customer_row_guard (before
--      update on customers): an erased customer's row (its 'customer_erased' audit record, #686) takes no new name,
--      number, email, address, note, company, birth date, tag, qualification answer, lost reason, metadata or last
--      contact time (CUSTOMER_ERASED); opt-out flags and statuses still change (NN-8). A callback, task or duplicate
--      review that links them is refused by #686's zella_erased_customer_link_guard.
--   Nothing else changes.
-- VERSION GUARD (DB-3): both functions must be #686's versions (or this file's); otherwise VERSION_MISMATCH and nothing
-- changes. zella_erase_customer_records c63e4a461987dc90c41edd5f0e09f75f -> 3b7350fa6dfc29742a76b5de62c8a3f1;
-- zella_erase_customer (#686 on production, #215, #223, both; then each of those after #728):
--   739c8cb28ece4783e2048bf53dc67b2b -> 4897a9642fe7f31498602ce9081ae84f, 68810614a965fd3270d863e66170431f -> 68d8430c5ae02ca854091747063ee719,
--   93b5948fd34fcdf9bb288c5038f629a3 -> 7a979a8562de6629cb51330a63f7e58a, 972a3f6cad165091985dcca399d6e217 -> 0bb61f0be7e5e1dd13023d36e9647336,
--   9dac5579d80c192714ec0284a8985207 -> 5ce4801f6093be6eee191d6f3df6481e, 40f24df75c483ade4edc19b9d1e17b71 -> e55ef589f14140ba3b67c22a073e23e1,
--   dbbba4c11318d0391333a0b27d52ba75 -> fe2c4d20930387a10fbf34634e7a06ea, 12710692940f06df240ac99b6936c802 -> df01f0a37a48a2ec1ab54a8f52942bbf.
--   25fc9e8fe9a4ccd6db286d193dc1769d (sql/zella_quarantined_events.sql's) -> a278daabcdd89449c3eacaff4f68accf.
--   33307a72d828181ed858df33f67d4eda (that one after #728, sql/zella_merge_keeps_opt_out.sql) -> e41f3d8ba1385e7e376ba2392f088f36: its
--   customer-structure lock and its wait stay as they are.
--   ORDER WITH #728: #728 first (applied 23 Dec 2026: production's version is 33307a72 now). It accepts main's versions only, so after this file it refuses (VERSION_MISMATCH, naming
--   zella_erase_customer and a278daab) and changes nothing. This file can't be rolled back once a customer was erased, so
--   if it ever goes first, #728 needs one more pair, a278daab -> e41f3d8b (the two edits commute), in its file and rollback.
--   zella_erased_caller_call absent or this file's (b188342a8635a6d9e7cc4b7d57c4dba0).
--   zella_erased_customer_row_guard absent or this file's (06fdfebae78fa20940d6a49ce9456dca).
-- ORDER: after sql/zella_erase_customer_everything.sql (PR #686) and sql/zella_staff_own_work.sql (#255), both applied. Runs at read committed only, after the schema
-- change lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (owners and admins of the business erase; everyone else refused).
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));  -- 3b7350fa...
-- TESTS: tests/erase_customer_call_metadata/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_call_metadata_rollback.sql restores all eight functions exactly
-- and drops the two new ones and the row guard trigger; run it before #686's rollback. It refuses (ROLLBACK_BLOCKED, naming the counts, nothing
-- changed) while any erased call or erased customer exists: the restored late writers would ignore the mark, so a late report could write deleted details back. Roll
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
-- every lock from here waits at most 2 seconds (AI-12): CREATE TRIGGER below locks customers, which the voice path
-- reads; on a timeout nothing changes, run it again
set local lock_timeout = '2s';

do $$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '3b7350fa6dfc29742a76b5de62c8a3f1') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '3b7350fa6dfc29742a76b5de62c8a3f1')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- check public.zella_erase_customer(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('25fc9e8fe9a4ccd6db286d193dc1769d', 'a278daabcdd89449c3eacaff4f68accf', '33307a72d828181ed858df33f67d4eda', 'e41f3d8ba1385e7e376ba2392f088f36', '739c8cb28ece4783e2048bf53dc67b2b', '4897a9642fe7f31498602ce9081ae84f', '68810614a965fd3270d863e66170431f', '68d8430c5ae02ca854091747063ee719', '93b5948fd34fcdf9bb288c5038f629a3', '7a979a8562de6629cb51330a63f7e58a', '972a3f6cad165091985dcca399d6e217', '0bb61f0be7e5e1dd13023d36e9647336', '9dac5579d80c192714ec0284a8985207', '5ce4801f6093be6eee191d6f3df6481e', '40f24df75c483ade4edc19b9d1e17b71', 'e55ef589f14140ba3b67c22a073e23e1', 'dbbba4c11318d0391333a0b27d52ba75', 'fe2c4d20930387a10fbf34634e7a06ea', '12710692940f06df240ac99b6936c802', 'df01f0a37a48a2ec1ab54a8f52942bbf') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('25fc9e8fe9a4ccd6db286d193dc1769d', 'a278daabcdd89449c3eacaff4f68accf', '33307a72d828181ed858df33f67d4eda', 'e41f3d8ba1385e7e376ba2392f088f36', '739c8cb28ece4783e2048bf53dc67b2b', '4897a9642fe7f31498602ce9081ae84f', '68810614a965fd3270d863e66170431f', '68d8430c5ae02ca854091747063ee719', '93b5948fd34fcdf9bb288c5038f629a3', '7a979a8562de6629cb51330a63f7e58a', '972a3f6cad165091985dcca399d6e217', '0bb61f0be7e5e1dd13023d36e9647336', '9dac5579d80c192714ec0284a8985207', '5ce4801f6093be6eee191d6f3df6481e', '40f24df75c483ade4edc19b9d1e17b71', 'e55ef589f14140ba3b67c22a073e23e1', 'dbbba4c11318d0391333a0b27d52ba75', 'fe2c4d20930387a10fbf34634e7a06ea', '12710692940f06df240ac99b6936c802', 'df01f0a37a48a2ec1ab54a8f52942bbf')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '3b7350fa6dfc29742a76b5de62c8a3f1') ? v then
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
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank', 'erased')
                         -- when the business marked a missed call followed up (zella_call_mark_followed_up): without it the
                         -- call would be an open missed call again (zella_calls_page). Only a time, never who
                         or (e.key = 'followed_up_at' and e.value #>> '{}' ~ '^\d{4}-\d{2}-\d{2}[T ][0-9:.+Z-]+$'))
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
    if (length(d) - length(replace(d, $o$    into v_calls, v_ext from public.calls where customer_id = p_customer_id and business_id = p_business_id;$o$, ''))) / length($o$    into v_calls, v_ext from public.calls where customer_id = p_customer_id and business_id = p_business_id;$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$    into v_calls, v_ext from public.calls where customer_id = p_customer_id and business_id = p_business_id;$o$, $n$    into v_calls, v_ext from public.calls where customer_id = p_customer_id and business_id = p_business_id;
  -- and the business's calls not linked to anyone yet, from this customer's number when it is theirs alone (the report's
  -- rule, zella_record_inbound_call: an exact match), while their late events can still write to them (no outcome or no
  -- end yet): a status event, the report or reconciliation brought the number back and called it (D-232; CodeAnt on
  -- #690). Their number and words go here; everything below then takes them as the customer's calls, marked
  declare v_open uuid[]; v_open_ext text[];
  begin
    with u as (
      update public.calls c set from_number = null, to_number = null, transcript = null, recording_url = null, summary = '[removed]',
             metadata = coalesce(c.metadata, '{}'::jsonb) || jsonb_build_object('erased', true)
        from public.customers x, public.zella_match_customer(p_business_id, x.phone, null) m
       where x.id = p_customer_id and x.business_id = p_business_id and m.certainty = 'exact' and m.customer_id = x.id
         and c.business_id = p_business_id and c.customer_id is null and coalesce(c.direction, 'inbound') = 'inbound'
         and (c.outcome_at is null or c.ended_at is null) and public.zella_digits(c.from_number) = public.zella_digits(x.phone)
      returning c.id, c.external_call_id)
    select coalesce(array_agg(u.id), '{}'), coalesce(array_agg(u.external_call_id) filter (where u.external_call_id is not null), '{}')
      into v_open, v_open_ext from u;
    v_calls := v_calls || v_open; v_ext := v_ext || v_open_ext;
    perform public.zella_queue_provider_deletion(p_business_id, e.id, 'customer_erasure') from unnest(v_open_ext) e(id);
    update public.call_messages set caller_name = null, caller_phone = null, message = '[removed]'
     where call_id = any (v_open) and customer_id is null and business_id = p_business_id;
    update public.knowledge_gaps set question = '[removed]', question_key = 'erased:' || id::text, suggested_title = null, suggested_answer = null
     where call_id = any (v_open) and customer_id is null and business_id = p_business_id;
    update public.customer_requests set summary = '[removed]', resolution_note = case when resolution_note is null then null else '[removed]' end
     where call_id = any (v_open) and customer_id is null and business_id = p_business_id;
    update public.followup_tasks set outcome_notes = null, vars = '{}'::jsonb
     where call_id = any (v_open) and customer_id is null and business_id = p_business_id;
  end;$n$);
    if md5(d) <> jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '3b7350fa6dfc29742a76b5de62c8a3f1') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', '3b7350fa6dfc29742a76b5de62c8a3f1') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
  -- change public.zella_erase_customer(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('25fc9e8fe9a4ccd6db286d193dc1769d', 'a278daabcdd89449c3eacaff4f68accf', '33307a72d828181ed858df33f67d4eda', 'e41f3d8ba1385e7e376ba2392f088f36', '739c8cb28ece4783e2048bf53dc67b2b', '4897a9642fe7f31498602ce9081ae84f', '68810614a965fd3270d863e66170431f', '68d8430c5ae02ca854091747063ee719', '93b5948fd34fcdf9bb288c5038f629a3', '7a979a8562de6629cb51330a63f7e58a', '972a3f6cad165091985dcca399d6e217', '0bb61f0be7e5e1dd13023d36e9647336', '9dac5579d80c192714ec0284a8985207', '5ce4801f6093be6eee191d6f3df6481e', '40f24df75c483ade4edc19b9d1e17b71', 'e55ef589f14140ba3b67c22a073e23e1', 'dbbba4c11318d0391333a0b27d52ba75', 'fe2c4d20930387a10fbf34634e7a06ea', '12710692940f06df240ac99b6936c802', 'df01f0a37a48a2ec1ab54a8f52942bbf') ? v then
    if (length(d) - length(replace(d, $o$recording_url = null, summary = null, from_number = null$o$, ''))) / length($o$recording_url = null, summary = null, from_number = null$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$recording_url = null, summary = null, from_number = null$o$, $n$recording_url = null, summary = '[removed]', from_number = null$n$);
    if md5(d) <> jsonb_build_object('25fc9e8fe9a4ccd6db286d193dc1769d', 'a278daabcdd89449c3eacaff4f68accf', '33307a72d828181ed858df33f67d4eda', 'e41f3d8ba1385e7e376ba2392f088f36', '739c8cb28ece4783e2048bf53dc67b2b', '4897a9642fe7f31498602ce9081ae84f', '68810614a965fd3270d863e66170431f', '68d8430c5ae02ca854091747063ee719', '93b5948fd34fcdf9bb288c5038f629a3', '7a979a8562de6629cb51330a63f7e58a', '972a3f6cad165091985dcca399d6e217', '0bb61f0be7e5e1dd13023d36e9647336', '9dac5579d80c192714ec0284a8985207', '5ce4801f6093be6eee191d6f3df6481e', '40f24df75c483ade4edc19b9d1e17b71', 'e55ef589f14140ba3b67c22a073e23e1', 'dbbba4c11318d0391333a0b27d52ba75', 'fe2c4d20930387a10fbf34634e7a06ea', '12710692940f06df240ac99b6936c802', 'df01f0a37a48a2ec1ab54a8f52942bbf') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure)) <> jsonb_build_object('25fc9e8fe9a4ccd6db286d193dc1769d', 'a278daabcdd89449c3eacaff4f68accf', '33307a72d828181ed858df33f67d4eda', 'e41f3d8ba1385e7e376ba2392f088f36', '739c8cb28ece4783e2048bf53dc67b2b', '4897a9642fe7f31498602ce9081ae84f', '68810614a965fd3270d863e66170431f', '68d8430c5ae02ca854091747063ee719', '93b5948fd34fcdf9bb288c5038f629a3', '7a979a8562de6629cb51330a63f7e58a', '972a3f6cad165091985dcca399d6e217', '0bb61f0be7e5e1dd13023d36e9647336', '9dac5579d80c192714ec0284a8985207', '5ce4801f6093be6eee191d6f3df6481e', '40f24df75c483ade4edc19b9d1e17b71', 'e55ef589f14140ba3b67c22a073e23e1', 'dbbba4c11318d0391333a0b27d52ba75', 'fe2c4d20930387a10fbf34634e7a06ea', '12710692940f06df240ac99b6936c802', 'df01f0a37a48a2ec1ab54a8f52942bbf') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer(uuid,uuid) differs'; end if;
  end if;
end $$;

-- D-232 (CodeAnt on #690): an event for a call nobody is linked to yet, from the number of a customer who is being erased.
-- New function, before the writers that use it; absent or exactly this file's version
do $$ begin
  if to_regprocedure('public.zella_erased_caller_call(text,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_caller_call(text,text,text,text)'))) <> 'b188342a8635a6d9e7cc4b7d57c4dba0' then
    raise exception 'VERSION_MISMATCH: public.zella_erased_caller_call(text,text,text,text) exists with another definition';
  end if;
end $$;
create or replace function public.zella_erased_caller_call(p_provider_call_id text, p_called_number text, p_vapi_phone_number_id text, p_from_number text)
 returns boolean
 language plpgsql
 set search_path to ''
as $function$
-- D-232: true when a provider's event is for a call from the number of a customer who is being erased, so the caller throws
-- it away. Only a call not linked to anyone, or not recorded yet: a linked or marked one is the caller's own check. The
-- customer is the one the number matches exactly (zella_record_inbound_call's rule), waited for before the call's row is
-- locked (zella_customer_erased; the erasure's order). Such a call, which the erasure could not see, is kept only so that
-- its next event is thrown away too: marked, closed for reconciliation, with no number and no words, and the provider's
-- copy is queued for deletion. Once the erasure is done the number matches nobody: a new call from it is a new caller's.
-- Server internal: no grants.
declare v_biz uuid; v_from text; v_cust uuid;
begin
  if exists (select 1 from public.calls k where k.external_call_id = p_provider_call_id
              and (k.customer_id is not null or k.metadata ->> 'erased' = 'true')) then return false; end if;
  select k.business_id, k.from_number into v_biz, v_from from public.calls k where k.external_call_id = p_provider_call_id;
  v_from := coalesce(nullif(p_from_number, ''), v_from);
  if public.zella_digits(v_from) is null then return false; end if;
  if v_biz is null then
    -- a number no business has, or one two businesses have, is the caller's to answer (and alert) once
    if (select count(distinct n.business_id) from public.business_phone_numbers n
         where n.e164 = public.zella_normalize_e164(p_called_number) or n.vapi_phone_number_id = nullif(p_vapi_phone_number_id, '')) <> 1 then return false; end if;
    v_biz := public.zella_business_for_number(p_called_number, p_vapi_phone_number_id, null);
  end if;
  if v_biz is null then return false; end if;
  select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_from, null) m where m.certainty = 'exact';
  if v_cust is null or not public.zella_customer_erased(v_cust) then return false; end if;
  insert into public.calls (business_id, direction, status, external_call_id, started_at, ai_handled, summary, metadata)
  values (v_biz, 'inbound', 'answered', p_provider_call_id, now(), true, '[removed]',
          jsonb_build_object('erased', true, 'reconcile_attempts', 6, 'reconcile_status', 'erased'))
  on conflict (external_call_id) where external_call_id is not null do nothing;
  update public.calls set from_number = null, to_number = null, transcript = null, recording_url = null, summary = '[removed]',
         escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source', 'provider_status_rank'))
                    || jsonb_build_object('erased', true, 'reconcile_attempts', 6, 'reconcile_status', 'erased')
   where external_call_id = p_provider_call_id and business_id = v_biz and customer_id is null
     and metadata ->> 'erased' is distinct from 'true' and (outcome_at is null or ended_at is null);
  perform public.zella_queue_provider_deletion(v_biz, p_provider_call_id, 'customer_erasure');
  return true;
end
$function$;
revoke all on function public.zella_erased_caller_call(text, text, text, text) from public, anon, authenticated, service_role;

-- D-232 (owner, 6 Dec 2026): late details for an erased customer are thrown away. The provider's late writers return
-- 'ignored' for a call the erasure marked (metadata.erased): the end-of-call report (zella_record_inbound_call), a
-- status event (zella_record_call_status), reconciliation (zella_reconcile_call) and a callback result for a callback
-- made from a marked call (zella_record_call_result). These are voice-path functions:
-- replacing them takes no table lock.
do $$
declare p record; d text; v text; f regprocedure; kept text;
  plain constant text := $p$  if v_biz is null then return 'unknown_business'; end if;$p$;
begin
  for p in select * from (values
    ('public.zella_record_inbound_call(text,text,text,text,timestamp with time zone,timestamp with time zone,integer,text,text,text,text,boolean)', '0433ab15543896cf928ce57e09803140 d470d7f1e5fd1311b75c641a6d3a7242', 'd0bd3221ceef26986259c8638c3f46a1 2144976c457f15ce64e1fe3c232252c9', $o$  v_booked boolean := false; v_msg boolean := false; v_cb boolean := false; v_lead jsonb;
begin
  if nullif(p_provider_call_id, '') is null then return 'ignored'; end if;
  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  if found and c.outcome_at is not null and c.ended_at is not null then return 'ignored'; end if;
  v_biz := c.business_id;
  if v_biz is null then v_biz := public.zella_business_for_number(p_called_number, p_vapi_phone_number_id, null); end if;
  if v_biz is null then return 'unknown_business'; end if;
  if not found then
    insert into public.calls (business_id, direction, status, from_number, to_number, external_call_id, started_at, ai_handled)
    values (v_biz, 'inbound', 'answered', v_phone, left(p_called_number, 30), p_provider_call_id, coalesce(p_started_at, now() - make_interval(secs => v_secs)), true)
    on conflict (external_call_id) where external_call_id is not null do nothing -- zella_one_call_row
    returning * into c;
    if c.id is null then select * into c from public.calls where external_call_id = p_provider_call_id for update; end if;
  end if;
  v_phone := coalesce(v_phone, c.from_number);

  v_cust := c.customer_id;
  if v_cust is null and public.zella_digits(v_phone) is not null then
    begin select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_phone, null) m where m.certainty = 'exact' limit 1;
    exception when others then v_cust := null; end;
  end if;

  v_msg := exists (select 1 from public.call_messages where call_id = c.id);
  v_cb := exists (select 1 from public.callbacks where call_id = c.id);
  v_booked := v_cust is not null and exists (select 1 from public.appointments a where a.customer_id = v_cust and a.business_id = v_biz
                 and a.created_at between coalesce(c.started_at, now() - interval '3 hours') - interval '1 minute' and coalesce(p_ended_at, now()) + interval '3 minutes' and a.status <> 'cancelled');

  if coalesce(p_wants_callback, false) and not v_cb and public.zella_digits(v_phone) is not null then
    perform public.zella_create_callback(v_biz, v_phone, 'requested', 'normal', left(coalesce(nullif(trim(p_summary), ''), 'Caller asked for a call back.'), 500), null, v_cust, c.id, null, 'phone_assistant', null);
    v_cb := true;
  end if;

  if c.outcome is null then
    v_out := case
      when v_booked then 'booked'
      when v_msg then 'left_message'
      when v_cb or c.needs_human then 'callback_needed'
      when v_secs < 6 then 'other'
      when nullif(trim(p_summary), '') is not null then 'resolved'
      else 'other' end;
    v_note := case v_out when 'booked' then 'Booked during the call.' when 'left_message' then 'The caller left a message.' when 'callback_needed' then 'Needs a call back.'
                         when 'resolved' then 'Handled on the call.' else case when v_secs < 6 then 'Caller hung up quickly.' else 'No summary was returned.' end end;
  end if;

  if v_cust is null and v_out in ('booked', 'left_message', 'callback_needed') and public.zella_digits(v_phone) is not null then
    v_lead := public.zella_capture_lead(v_biz, null, null, v_phone, null, 'phone_call', left(p_summary, 500), null);
    v_cust := nullif(v_lead ->> 'customer_id', '')::uuid;
    /* zella_ai_caller_fixes_callback */
    if v_cust is not null then
      update public.callbacks set customer_id = v_cust where call_id = c.id and customer_id is null;
      update public.call_messages set customer_id = v_cust where call_id = c.id and customer_id is null;
    end if;
  end if;$o$, $n$  v_booked boolean := false; v_msg boolean := false; v_cb boolean := false; v_lead jsonb; v_erased boolean := false;
begin
  if nullif(p_provider_call_id, '') is null then return 'ignored'; end if;
  -- D-232: the call's customer first, under a key share lock (zella_customer_erased), then the call under its row lock:
  -- an erasure locks the customer row before its first write and then the customer's calls, so a report takes them in
  -- the same order and the two never deadlock; a report that comes during an erasure waits for it
  perform public.zella_customer_erased(k.customer_id) from public.calls k
   where k.external_call_id = p_provider_call_id and k.customer_id is not null;
  -- D-232: a call not linked to anyone, or not recorded yet, from the number of a customer being erased (waited for): kept
  -- marked, with nothing about them, and this event is thrown away (zella_erased_caller_call; CodeAnt on #690)
  if public.zella_erased_caller_call(p_provider_call_id, p_called_number, p_vapi_phone_number_id, p_from_number) then return 'ignored'; end if;
  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  -- D-232: a late report for a call of an erased customer is thrown away (the erasure marked the call; the row lock
  -- above waits for an erasure in progress, so nothing is written back and no callback or lead is made)
  if found and c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;
  if found and c.outcome_at is not null and c.ended_at is not null then return 'ignored'; end if;
  v_biz := c.business_id;
  if v_biz is null then v_biz := public.zella_business_for_number(p_called_number, p_vapi_phone_number_id, null); end if;
  if v_biz is null then return 'unknown_business'; end if;
  if not found then
    insert into public.calls (business_id, direction, status, from_number, to_number, external_call_id, started_at, ai_handled)
    values (v_biz, 'inbound', 'answered', v_phone, left(p_called_number, 30), p_provider_call_id, coalesce(p_started_at, now() - make_interval(secs => v_secs)), true)
    on conflict (external_call_id) where external_call_id is not null do nothing -- zella_one_call_row
    returning * into c;
    if c.id is null then select * into c from public.calls where external_call_id = p_provider_call_id for update; end if;
  end if;
  v_phone := coalesce(v_phone, c.from_number);

  v_cust := c.customer_id;
  if v_cust is null and public.zella_digits(v_phone) is not null then
    begin select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_phone, null) m where m.certainty = 'exact' limit 1;
    exception when others then v_cust := null; end;
  end if;
  -- D-232: a customer matched by the caller's number is waited for (an erasure under way holds the row) and dropped when
  -- erased: the call is recorded unlinked, and no callback, lead or last contact is made for them
  if v_cust is not null and c.customer_id is null and public.zella_customer_erased(v_cust) then v_cust := null; v_erased := true; end if;

  v_msg := exists (select 1 from public.call_messages where call_id = c.id);
  v_cb := exists (select 1 from public.callbacks where call_id = c.id);
  v_booked := v_cust is not null and exists (select 1 from public.appointments a where a.customer_id = v_cust and a.business_id = v_biz
                 and a.created_at between coalesce(c.started_at, now() - interval '3 hours') - interval '1 minute' and coalesce(p_ended_at, now()) + interval '3 minutes' and a.status <> 'cancelled');

  if coalesce(p_wants_callback, false) and not v_cb and not v_erased and public.zella_digits(v_phone) is not null then
    perform public.zella_create_callback(v_biz, v_phone, 'requested', 'normal', left(coalesce(nullif(trim(p_summary), ''), 'Caller asked for a call back.'), 500), null, v_cust, c.id, null, 'phone_assistant', null);
    v_cb := true;
  end if;

  if c.outcome is null then
    v_out := case
      when v_booked then 'booked'
      when v_msg then 'left_message'
      when v_cb or c.needs_human then 'callback_needed'
      when v_secs < 6 then 'other'
      when nullif(trim(p_summary), '') is not null then 'resolved'
      else 'other' end;
    v_note := case v_out when 'booked' then 'Booked during the call.' when 'left_message' then 'The caller left a message.' when 'callback_needed' then 'Needs a call back.'
                         when 'resolved' then 'Handled on the call.' else case when v_secs < 6 then 'Caller hung up quickly.' else 'No summary was returned.' end end;
  end if;

  if v_cust is null and not v_erased and v_out in ('booked', 'left_message', 'callback_needed') and public.zella_digits(v_phone) is not null then
    v_lead := public.zella_capture_lead(v_biz, null, null, v_phone, null, 'phone_call', left(p_summary, 500), null);
    v_cust := nullif(v_lead ->> 'customer_id', '')::uuid;
    /* zella_ai_caller_fixes_callback */
    if v_cust is not null then
      update public.callbacks set customer_id = v_cust where call_id = c.id and customer_id is null;
      update public.call_messages set customer_id = v_cust where call_id = c.id and customer_id is null;
    end if;
  end if;$n$),
    ('public.zella_record_call_status(text,text,text,text,text,text,timestamp with time zone,text)', 'c4ac79f28fbb18da79ac49839f278236', 'd07bd224b324fdecdced7b4e9900cfaa', $o$  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  if not found then
    v_biz := public.zella_business_for_number(p_called_number, p_vapi_phone_number_id, null);
    if v_biz is null then return 'unknown_business'; end if;
    insert into public.calls (business_id, direction, status, from_number, to_number, external_call_id, started_at, ai_handled, metadata)
    values (v_biz, 'inbound', 'ringing', nullif(left(coalesce(p_from_number, ''), 30), ''), nullif(left(coalesce(p_called_number, ''), 30), ''),
            p_provider_call_id, p_event_at, true, jsonb_build_object('created_from', 'status_update'))
    on conflict (external_call_id) where external_call_id is not null do nothing;
    select * into c from public.calls where external_call_id = p_provider_call_id for update;
  end if;

  v_cur := coalesce((c.metadata ->> 'provider_status_rank')::integer, 0);$o$, $n$  -- D-232: the call's customer first, under a key share lock (zella_customer_erased), then the call under its row lock:
  -- an erasure locks the customer row before its first write and then the customer's calls, so a status event takes
  -- them in the same order; taken the other way round, a call ended with an error (zella_call_integrity_trg makes a
  -- callback, which needs the customer) deadlocked with an erasure (found by review)
  perform public.zella_customer_erased(k.customer_id) from public.calls k
   where k.external_call_id = p_provider_call_id and k.customer_id is not null;
  -- D-232: a call not linked to anyone, or not recorded yet, from the number of a customer being erased (waited for): kept
  -- marked, with nothing about them, and this event is thrown away (zella_erased_caller_call; CodeAnt on #690)
  if public.zella_erased_caller_call(p_provider_call_id, p_called_number, p_vapi_phone_number_id, p_from_number) then return 'ignored'; end if;
  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  if not found then
    v_biz := public.zella_business_for_number(p_called_number, p_vapi_phone_number_id, null);
    if v_biz is null then return 'unknown_business'; end if;
    insert into public.calls (business_id, direction, status, from_number, to_number, external_call_id, started_at, ai_handled, metadata)
    values (v_biz, 'inbound', 'ringing', nullif(left(coalesce(p_from_number, ''), 30), ''), nullif(left(coalesce(p_called_number, ''), 30), ''),
            p_provider_call_id, p_event_at, true, jsonb_build_object('created_from', 'status_update'))
    on conflict (external_call_id) where external_call_id is not null do nothing;
    select * into c from public.calls where external_call_id = p_provider_call_id for update;
  end if;

  -- D-232: a late status event for a call of an erased customer is thrown away (the erasure marked the call; the
  -- row lock above waits for an erasure in progress)
  if c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;
  v_cur := coalesce((c.metadata ->> 'provider_status_rank')::integer, 0);$n$),
    ('public.zella_reconcile_call(text,integer,jsonb)', '640e83020f7a5f2799aa7860917ef605', 'fa9f2c5699c94097e99d7248fcabc597', $o$  if c.id is null then return 'unknown_call'; end if;
  if c.outcome_at is not null then return 'already_final'; end if;
  if p_status_code = 404 then
    update public.calls set metadata = metadata || jsonb_build_object('reconcile_status',
             case when coalesce((metadata ->> 'reconcile_attempts')::integer, 0) >= 6 then 'not_found' else 'retry' end) where id = c.id;
    return 'not_found';
  end if;
  if p_status_code is null or p_status_code < 200 or p_status_code >= 300 then
    update public.calls set metadata = metadata || jsonb_build_object('reconcile_status', 'provider_error', 'reconcile_error', p_status_code) where id = c.id;
    return 'provider_error';
  end if;
  if j ->> 'id' is distinct from p_provider_call_id then return 'mismatch'; end if;     -- never apply another call's data
  if j ->> 'status' is distinct from 'ended' then
    update public.calls set metadata = metadata || jsonb_build_object('reconcile_status', 'not_ended', 'provider_status_seen', left(j ->> 'status', 30)) where id = c.id;
    return 'not_ended';
  end if;
  begin v_start := nullif(j ->> 'startedAt', '')::timestamptz; exception when others then v_start := null; end;
  begin v_end := nullif(j ->> 'endedAt', '')::timestamptz; exception when others then v_end := null; end;
  v_secs := case when v_start is not null and v_end is not null and v_end >= v_start then extract(epoch from (v_end - v_start))::integer end;
  v_res := public.zella_record_inbound_call(p_provider_call_id,
    j #>> '{phoneNumber,number}', left(j ->> 'phoneNumberId', 100), j #>> '{customer,number}', v_start, v_end, v_secs,
    left(coalesce(j ->> 'endedReason', ''), 80),
    left(coalesce(j #>> '{analysis,summary}', j ->> 'summary', ''), 1500),
    case when coalesce(j #>> '{artifact,recordingUrl}', j ->> 'recordingUrl', '') ~ '^https://' then left(coalesce(j #>> '{artifact,recordingUrl}', j ->> 'recordingUrl'), 1000) end,
    left(coalesce(j #>> '{artifact,transcript}', j ->> 'transcript', ''), 60000),
    coalesce((j #>> '{analysis,structuredData,callback_requested}')::boolean, false),
    public.zella_caller_spoke(j));   -- D-286: whether the caller spoke, never the words
  -- zella_call_costs (owner, 15 Dec 2026): the call's cost from the same record, by the live report's rules; never stops this
  v_cost := public.zella_call_cost_reconcile(p_provider_call_id, j);
  update public.calls set metadata = metadata || jsonb_build_object('reconcile_status', 'reconciled', 'reconciled_at', now(), 'reconcile_cost', v_cost) where id = c.id;
  return v_res;$o$, $n$  if c.id is null then return 'unknown_call'; end if;
  -- D-232: an erased customer's call is never reconciled. The call is read without a lock, so an erasure can finish after
  -- this look: each write below looks again (its row is read again once the erasure is committed), and the record itself
  -- is refused by zella_record_inbound_call's own check under the row lock (CodeAnt on #690)
  if c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;
  if c.outcome_at is not null then return 'already_final'; end if;
  if p_status_code = 404 then
    update public.calls set metadata = metadata || jsonb_build_object('reconcile_status',
             case when coalesce((metadata ->> 'reconcile_attempts')::integer, 0) >= 6 then 'not_found' else 'retry' end) where id = c.id and metadata ->> 'erased' is distinct from 'true';
    if not found then return 'ignored'; end if;
    return 'not_found';
  end if;
  if p_status_code is null or p_status_code < 200 or p_status_code >= 300 then
    update public.calls set metadata = metadata || jsonb_build_object('reconcile_status', 'provider_error', 'reconcile_error', p_status_code) where id = c.id and metadata ->> 'erased' is distinct from 'true';
    if not found then return 'ignored'; end if;
    return 'provider_error';
  end if;
  if j ->> 'id' is distinct from p_provider_call_id then return 'mismatch'; end if;     -- never apply another call's data
  if j ->> 'status' is distinct from 'ended' then
    update public.calls set metadata = metadata || jsonb_build_object('reconcile_status', 'not_ended', 'provider_status_seen', left(j ->> 'status', 30)) where id = c.id and metadata ->> 'erased' is distinct from 'true';
    if not found then return 'ignored'; end if;
    return 'not_ended';
  end if;
  begin v_start := nullif(j ->> 'startedAt', '')::timestamptz; exception when others then v_start := null; end;
  begin v_end := nullif(j ->> 'endedAt', '')::timestamptz; exception when others then v_end := null; end;
  v_secs := case when v_start is not null and v_end is not null and v_end >= v_start then extract(epoch from (v_end - v_start))::integer end;
  v_res := public.zella_record_inbound_call(p_provider_call_id,
    j #>> '{phoneNumber,number}', left(j ->> 'phoneNumberId', 100), j #>> '{customer,number}', v_start, v_end, v_secs,
    left(coalesce(j ->> 'endedReason', ''), 80),
    left(coalesce(j #>> '{analysis,summary}', j ->> 'summary', ''), 1500),
    case when coalesce(j #>> '{artifact,recordingUrl}', j ->> 'recordingUrl', '') ~ '^https://' then left(coalesce(j #>> '{artifact,recordingUrl}', j ->> 'recordingUrl'), 1000) end,
    left(coalesce(j #>> '{artifact,transcript}', j ->> 'transcript', ''), 60000),
    coalesce((j #>> '{analysis,structuredData,callback_requested}')::boolean, false),
    public.zella_caller_spoke(j));   -- D-286: whether the caller spoke, never the words
  if exists (select 1 from public.calls where id = c.id and metadata ->> 'erased' = 'true') then return 'ignored'; end if;
  -- zella_call_costs (owner, 15 Dec 2026): the call's cost from the same record, by the live report's rules; never stops this
  v_cost := public.zella_call_cost_reconcile(p_provider_call_id, j);
  update public.calls set metadata = metadata || jsonb_build_object('reconcile_status', 'reconciled', 'reconciled_at', now(), 'reconcile_cost', v_cost) where id = c.id and metadata ->> 'erased' is distinct from 'true';
  return v_res;$n$),
    ('public.zella_record_call_result(text,uuid,text,text,text)', 'ee730b23207e031ccd62063f63a579d2', '2f7018102c0a774db771a2d8d8251b77', $o$    select status into v_status from public.callbacks where id = p_id for update;
    if v_status is null then return 'not_found'; end if;
    if v_status <> 'in_progress' then return 'ignored'; end if;$o$, $n$    -- D-232: the callback's customer first (key share, zella_customer_erased), then the callback under its row lock,
    -- the erasure's order: the attempt can add a follow-up text for the customer, which needs the customer while this
    -- holds the callback, and that deadlocked with an erasure (found by review)
    perform public.zella_customer_erased(k.customer_id) from public.callbacks k where k.id = p_id and k.customer_id is not null;
    select status into v_status from public.callbacks where id = p_id for update;
    if v_status is null then return 'not_found'; end if;
    -- D-232: nothing is written for an erased customer's callback. The erasure closes the customer's open callbacks
    -- under this row lock, so a result that arrives while it runs waits and then finds the callback closed; and a
    -- callback made from a call the erasure marked is ignored whatever its status.
    if exists (select 1 from public.callbacks b join public.calls k on k.id = b.call_id and k.business_id = b.business_id
                where b.id = p_id and k.metadata ->> 'erased' = 'true') then return 'ignored'; end if;
    if v_status <> 'in_progress' then return 'ignored'; end if;$n$),
    ('public.zella_calls_to_callbacks()', '6b0170a1493655d86778e306de462701', '7f15a855c55014d118e7e876d9affd21', $o$        v_dir text := coalesce(v_row ->> 'direction', 'inbound');
begin
  if v_dir <> 'inbound' then return new; end if;$o$, $n$        v_dir text := coalesce(v_row ->> 'direction', 'inbound');
begin
  if v_dir <> 'inbound' then return new; end if;
  -- D-232 (CodeAnt on #690): a call the erasure marked tells the business of no missed call or caller who needs a person and
  -- makes no callback (the clean up of calls left open made an unanswered one a missed call from a hidden number)
  if v_row #>> '{metadata,erased}' = 'true' then return new; end if;$n$)
  ) t(sig, from_md5, to_md5, old_text, new_text) loop
    f := to_regprocedure(p.sig);
    if f is null then raise exception 'VERSION_MISMATCH: % is missing', p.sig; end if;
    d := pg_get_functiondef(f); v := md5(d);
    continue when v = any (string_to_array(p.to_md5, ' '));   -- already applied
    p.to_md5 := (string_to_array(p.to_md5, ' '))[array_position(string_to_array(p.from_md5, ' '), v)];   -- the result of the version found
    if p.to_md5 is null then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p.sig; end if;
    -- sql/zella_quarantined_events.sql (F-11) writes its own block in place of one line in the middle of the text changed
    -- here (zella_record_inbound_call): that block is set aside for the change and put back exactly
    kept := substring(d from '  if v_biz is null then\n    -- zella_quarantined_events.*?return ''unknown_business'';\n  end if;');
    if kept is not null then d := replace(d, kept, plain); end if;
    if (length(d) - length(replace(d, p.old_text, ''))) / length(p.old_text) <> 1 then
      raise exception 'VERSION_MISMATCH: % block not found once', p.sig;
    end if;
    d := replace(d, p.old_text, p.new_text);
    if kept is not null then d := replace(d, plain, kept); end if;
    if md5(d) <> p.to_md5 then raise exception 'VERSION_MISMATCH: unexpected new % definition', p.sig; end if;
    execute d;
    if md5(pg_get_functiondef(f)) <> p.to_md5 then raise exception 'VERSION_MISMATCH: stored % differs', p.sig; end if;
  end loop;
end $$;

-- zella_record_callback_attempt: the callback's customer first, then the callback (the erasure's lock order; found by
-- review: an attempt's follow-up text deadlocked with an erasure), and an erased customer's callback takes no late
-- attempt. The version sql/zella_brand_name_full.sql, sql/zella_contact_window.sql (both applied) or
-- sql/zella_staff_own_work.sql (#255) leaves, or the one before them
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_record_callback_attempt(uuid,text,text,text,text)');
  known constant jsonb := jsonb_build_object('c80bef3bd34071a67f5d4009a211dbac', 'df4d1efd7ac9fdabe8b44c46567c81aa', '3144d213ba3264d63071aedd7b455c70', 'a3684419e3e86fd266bbd702e683e247', '27cd1c73299d6a92ea83394910abcc52', '6f57d47079afe2ebfaf38ad7f64c8ee0', '21b68b0b0a694fb52b3599b98fbe820c', '185f5390b7c2d9fa511f3dac921ab033');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_record_callback_attempt(uuid,text,text,text,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_record_callback_attempt(uuid,text,text,text,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  select * into v_cb from public.callbacks where id = p_callback_id for update;
  if not found then raise exception 'CALLBACK_NOT_FOUND'; end if;
$o$, ''))) / length($o$  select * into v_cb from public.callbacks where id = p_callback_id for update;
  if not found then raise exception 'CALLBACK_NOT_FOUND'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_record_callback_attempt(uuid,text,text,text,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  select * into v_cb from public.callbacks where id = p_callback_id for update;
  if not found then raise exception 'CALLBACK_NOT_FOUND'; end if;
$o$, $n$  -- D-232 (zella_erase_customer_call_metadata): the callback's customer first (key share, zella_customer_erased), then
  -- the callback under its row lock, the erasure's order: a follow-up text below needs the customer while this holds the
  -- callback, and that deadlocked with an erasure (found by review)
  perform public.zella_customer_erased(k.customer_id) from public.callbacks k where k.id = p_callback_id and k.customer_id is not null;
  select * into v_cb from public.callbacks where id = p_callback_id for update;
  if not found then raise exception 'CALLBACK_NOT_FOUND'; end if;
  -- an erased customer's callback takes no late attempt, note or follow-up (D-232): the erasure closed it
  if v_cb.customer_id is not null and public.zella_customer_erased(v_cb.customer_id) then return v_cb.status; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_record_callback_attempt(uuid,text,text,text,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_record_callback_attempt(uuid,text,text,text,text) differs'; end if;
end $zdo$;

-- D-232, the lead path (found by review): an erased customer's row takes no new personal detail
-- (zella_erased_customer_row_guard); the function: absent or exactly this file's version
do $$ begin
  if to_regprocedure('public.zella_erased_customer_row_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_customer_row_guard()'))) <> '06fdfebae78fa20940d6a49ce9456dca' then
    raise exception 'VERSION_MISMATCH: public.zella_erased_customer_row_guard() exists with another definition';
  end if;
end $$;
create or replace function public.zella_erased_customer_row_guard()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
-- D-232: an erased customer's row takes no new personal detail, whoever writes it (a lead form or a call that matched
-- them while the erasure ran, a staff edit afterwards): a name, number, email, address, note, company, birth date, tag,
-- qualification answer, lost reason, metadata or last contact time set on it is refused with CUSTOMER_ERASED. Opt-out
-- flags and statuses still change (NN-8). A BEFORE UPDATE trigger runs after the row lock, so an update that waited for
-- an erasure sees its 'customer_erased' audit record here. The erasure's own update passes (its record comes after it).
begin
  if (new.first_name is distinct from old.first_name and new.first_name is distinct from 'Deleted')
     or (new.last_name is distinct from old.last_name and new.last_name is not null)
     or (new.email is distinct from old.email and new.email is not null)
     or (new.phone is distinct from old.phone and new.phone is not null)
     or (new.company_name is distinct from old.company_name and new.company_name is not null)
     or (new.notes is distinct from old.notes and new.notes is not null)
     or (new.address is distinct from old.address and new.address is not null)
     or (new.date_of_birth is distinct from old.date_of_birth and new.date_of_birth is not null)
     or (new.lost_reason is distinct from old.lost_reason and new.lost_reason is not null)
     or (new.tags is distinct from old.tags and coalesce(cardinality(new.tags), 0) > 0)
     or (new.qualification is distinct from old.qualification and coalesce(new.qualification, '{}'::jsonb) <> '{}'::jsonb)
     or (new.metadata is distinct from old.metadata and coalesce(new.metadata, '{}'::jsonb) <> '{}'::jsonb)
     or (new.last_contacted_at is distinct from old.last_contacted_at and new.last_contacted_at is not null) then
    if exists (select 1 from public.audit_logs a where a.entity_type = 'customer' and a.entity_id = old.id
                and a.action = 'customer_erased' and a.business_id = old.business_id) then
      raise exception 'CUSTOMER_ERASED';
    end if;
  end if;
  return new;
end
$function$;
revoke all on function public.zella_erased_customer_row_guard() from public, anon, authenticated, service_role;
drop trigger if exists zella_erased_customer_row_guard on public.customers;
create trigger zella_erased_customer_row_guard before update on public.customers
  for each row execute function public.zella_erased_customer_row_guard();
commit;
