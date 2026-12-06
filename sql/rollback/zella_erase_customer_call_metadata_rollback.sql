-- Zella Voice: undoes sql/zella_erase_customer_call_metadata.sql exactly: zella_erase_customer_records and
-- zella_erase_customer go back to PR #686's versions, with their owner and grants. No row changes. Refuses
-- (ROLLBACK_DRIFT) if either changed since; safe to run twice. Run it before #686's rollback, with the owner's approval.
-- Rules: DB-4, NN-10.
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
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('b8afb89752caebe316225e0323343f0d', 'c63e4a461987dc90c41edd5f0e09f75f') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('b8afb89752caebe316225e0323343f0d', 'c63e4a461987dc90c41edd5f0e09f75f')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- check public.zella_erase_customer(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('704a152750ececb04364918742c95251', '4c2171c8f9aeb3ed2d061b77330a9c4b', '811c8de1ef96c7b01077a48a82045509', 'd8df360673f0f71891abb644f8978822', '9e8a9bd6c1bb548f0859724a1db4df6b', 'b4583db643d9b12ffc44d8707043adcc', '41ab209f4af6abee44c36c3f4004ff95', 'defe88289f27f44721f2f5ab531d6d70') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('704a152750ececb04364918742c95251', '4c2171c8f9aeb3ed2d061b77330a9c4b', '811c8de1ef96c7b01077a48a82045509', 'd8df360673f0f71891abb644f8978822', '9e8a9bd6c1bb548f0859724a1db4df6b', 'b4583db643d9b12ffc44d8707043adcc', '41ab209f4af6abee44c36c3f4004ff95', 'defe88289f27f44721f2f5ab531d6d70')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('b8afb89752caebe316225e0323343f0d', 'c63e4a461987dc90c41edd5f0e09f75f') ? v then
    if (length(d) - length(replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
   where$o$, ''))) / length($o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
   where$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
   where$o$, $n$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where$n$);
    if md5(d) <> jsonb_build_object('b8afb89752caebe316225e0323343f0d', 'c63e4a461987dc90c41edd5f0e09f75f') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('b8afb89752caebe316225e0323343f0d', 'c63e4a461987dc90c41edd5f0e09f75f') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
  -- change public.zella_erase_customer(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('704a152750ececb04364918742c95251', '4c2171c8f9aeb3ed2d061b77330a9c4b', '811c8de1ef96c7b01077a48a82045509', 'd8df360673f0f71891abb644f8978822', '9e8a9bd6c1bb548f0859724a1db4df6b', 'b4583db643d9b12ffc44d8707043adcc', '41ab209f4af6abee44c36c3f4004ff95', 'defe88289f27f44721f2f5ab531d6d70') ? v then
    if (length(d) - length(replace(d, $o$recording_url = null, summary = '[removed]', from_number = null$o$, ''))) / length($o$recording_url = null, summary = '[removed]', from_number = null$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$recording_url = null, summary = '[removed]', from_number = null$o$, $n$recording_url = null, summary = null, from_number = null$n$);
    if md5(d) <> jsonb_build_object('704a152750ececb04364918742c95251', '4c2171c8f9aeb3ed2d061b77330a9c4b', '811c8de1ef96c7b01077a48a82045509', 'd8df360673f0f71891abb644f8978822', '9e8a9bd6c1bb548f0859724a1db4df6b', 'b4583db643d9b12ffc44d8707043adcc', '41ab209f4af6abee44c36c3f4004ff95', 'defe88289f27f44721f2f5ab531d6d70') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure)) <> jsonb_build_object('704a152750ececb04364918742c95251', '4c2171c8f9aeb3ed2d061b77330a9c4b', '811c8de1ef96c7b01077a48a82045509', 'd8df360673f0f71891abb644f8978822', '9e8a9bd6c1bb548f0859724a1db4df6b', 'b4583db643d9b12ffc44d8707043adcc', '41ab209f4af6abee44c36c3f4004ff95', 'defe88289f27f44721f2f5ab531d6d70') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer(uuid,uuid) differs'; end if;
  end if;
end $$;
commit;
