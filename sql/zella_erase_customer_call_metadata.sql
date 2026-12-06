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
--   Nothing else changes.
-- VERSION GUARD (DB-3): both functions must be #686's versions (or this file's); otherwise VERSION_MISMATCH and nothing
-- changes. zella_erase_customer_records c63e4a461987dc90c41edd5f0e09f75f -> b8afb89752caebe316225e0323343f0d;
-- zella_erase_customer (#686 on production, #215, #223, both):
--   4c2171c8f9aeb3ed2d061b77330a9c4b -> 704a152750ececb04364918742c95251, d8df360673f0f71891abb644f8978822 -> 811c8de1ef96c7b01077a48a82045509,
--   b4583db643d9b12ffc44d8707043adcc -> 9e8a9bd6c1bb548f0859724a1db4df6b, defe88289f27f44721f2f5ab531d6d70 -> 41ab209f4af6abee44c36c3f4004ff95.
-- ORDER: right after sql/zella_erase_customer_everything.sql (PR #686). Runs at read committed only, after the schema
-- change lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (owners and admins of the business erase; everyone else refused).
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));  -- b8afb897...
-- TESTS: tests/erase_customer_call_metadata/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_call_metadata_rollback.sql restores both functions exactly;
-- run it before #686's rollback. DEPLOY: database only, with the owner's approval (NN-4).
-- Rules: PRV-5, BIL-3, BIL-4, COM-13, TEN-3, DB-1 to DB-4, QA-3. Owner decision: D-139.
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
  if not (jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', 'b8afb89752caebe316225e0323343f0d') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', 'b8afb89752caebe316225e0323343f0d')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- check public.zella_erase_customer(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('4c2171c8f9aeb3ed2d061b77330a9c4b', '704a152750ececb04364918742c95251', 'd8df360673f0f71891abb644f8978822', '811c8de1ef96c7b01077a48a82045509', 'b4583db643d9b12ffc44d8707043adcc', '9e8a9bd6c1bb548f0859724a1db4df6b', 'defe88289f27f44721f2f5ab531d6d70', '41ab209f4af6abee44c36c3f4004ff95') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('4c2171c8f9aeb3ed2d061b77330a9c4b', '704a152750ececb04364918742c95251', 'd8df360673f0f71891abb644f8978822', '811c8de1ef96c7b01077a48a82045509', 'b4583db643d9b12ffc44d8707043adcc', '9e8a9bd6c1bb548f0859724a1db4df6b', 'defe88289f27f44721f2f5ab531d6d70', '41ab209f4af6abee44c36c3f4004ff95')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', 'b8afb89752caebe316225e0323343f0d') ? v then
    if (length(d) - length(replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where$o$, ''))) / length($o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where$o$, $n$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
   where$n$);
    if md5(d) <> jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', 'b8afb89752caebe316225e0323343f0d') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('c63e4a461987dc90c41edd5f0e09f75f', 'b8afb89752caebe316225e0323343f0d') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
  -- change public.zella_erase_customer(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('4c2171c8f9aeb3ed2d061b77330a9c4b', '704a152750ececb04364918742c95251', 'd8df360673f0f71891abb644f8978822', '811c8de1ef96c7b01077a48a82045509', 'b4583db643d9b12ffc44d8707043adcc', '9e8a9bd6c1bb548f0859724a1db4df6b', 'defe88289f27f44721f2f5ab531d6d70', '41ab209f4af6abee44c36c3f4004ff95') ? v then
    if (length(d) - length(replace(d, $o$recording_url = null, summary = null, from_number = null$o$, ''))) / length($o$recording_url = null, summary = null, from_number = null$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$recording_url = null, summary = null, from_number = null$o$, $n$recording_url = null, summary = '[removed]', from_number = null$n$);
    if md5(d) <> jsonb_build_object('4c2171c8f9aeb3ed2d061b77330a9c4b', '704a152750ececb04364918742c95251', 'd8df360673f0f71891abb644f8978822', '811c8de1ef96c7b01077a48a82045509', 'b4583db643d9b12ffc44d8707043adcc', '9e8a9bd6c1bb548f0859724a1db4df6b', 'defe88289f27f44721f2f5ab531d6d70', '41ab209f4af6abee44c36c3f4004ff95') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure)) <> jsonb_build_object('4c2171c8f9aeb3ed2d061b77330a9c4b', '704a152750ececb04364918742c95251', 'd8df360673f0f71891abb644f8978822', '811c8de1ef96c7b01077a48a82045509', 'b4583db643d9b12ffc44d8707043adcc', '9e8a9bd6c1bb548f0859724a1db4df6b', 'defe88289f27f44721f2f5ab531d6d70', '41ab209f4af6abee44c36c3f4004ff95') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer(uuid,uuid) differs'; end if;
  end if;
end $$;
commit;
