-- 14b (with sql/zella_billing_retry_escalation.sql). A retry that finds no billing period charges nothing, never
-- marks the issue resolved, escalates it once with one alert after 5 tries, and keeps trying ---------------------------
do $$ declare m uuid; iss uuid; r public.usage_processing_issues; begin
  m := pg_temp.sms('b1000000-0000-4000-8000-0000000000ff', 'Outside any billing period');
  update sms_messages set sent_at = now() - interval '50 days', created_at = now() - interval '50 days' where id = m;
  perform public.zella_usage_open_issue('b1000000-0000-4000-8000-0000000000ff', null, 'billing_charge_failed', 'test failure', jsonb_build_object('table', 'sms_messages', 'id', m));
  select id into iss from usage_processing_issues where kind = 'billing_charge_failed' and status <> 'resolved';
  update usage_processing_issues set next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 0, 'an issue with no billing period was resolved on the first try';
  select * into r from usage_processing_issues where id = iss;
  assert r.status = 'open' and r.attempts = 1 and r.last_error like 'NO_BILLING_PERIOD%' and r.next_attempt_at > now(),
         'kept for retry: ' || row_to_json(r)::text;
  assert not exists (select 1 from platform_alerts where dedupe_key = 'billing-no-period:' || iss), 'alerted before the fifth try';
  -- the fifth try: escalated, one alert, still open for later tries
  update usage_processing_issues set attempts = 4, next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 0, 'the fifth try resolved an issue that charged nothing';
  select * into r from usage_processing_issues where id = iss;
  assert r.status = 'escalated' and r.escalated_at is not null and r.resolved_at is null and r.attempts = 5 and r.next_attempt_at > now(),
         'not escalated and kept for retry: ' || row_to_json(r)::text;
  assert (select count(*) from platform_alerts where dedupe_key = 'billing-no-period:' || iss and status <> 'resolved') = 1, 'no single platform alert';
  -- an escalated issue is still tried, and alerts only once
  update usage_processing_issues set next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 0, 'resolved on a later try with still no period';
  assert (select occurrences from platform_alerts where dedupe_key = 'billing-no-period:' || iss) = 1, 'alerted again';
  select * into r from usage_processing_issues where id = iss;
  assert r.attempts = 6 and r.status = 'escalated' and r.resolved_at is null, 'the later try was not made: ' || row_to_json(r)::text;
  assert not exists (select 1 from usage_charges where idempotency_key = 'sms:' || m), 'a text outside any period was charged';
  raise notice 'PASS a retry with no billing period charges nothing and is never resolved: after 5 tries it is escalated once with one alert, and still tried';
  -- the text ages out of the 60 day scan while still uncharged: the next try finds nothing, and the issue is closed as
  -- having no billing period, never as "recorded"
  update sms_messages set created_at = now() - interval '61 days' where id = m;
  update usage_processing_issues set next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 1, 'the aged-out issue was not closed';
  select * into r from usage_processing_issues where id = iss;
  assert r.status = 'resolved' and r.resolution = 'no_billing_period', 'aged out closed as: ' || coalesce(r.resolution, 'nothing');
  assert not exists (select 1 from usage_charges where idempotency_key = 'sms:' || m), 'an aged-out text was charged';
  raise notice 'PASS a text that aged out of the 60 day scan uncharged is closed as no billing period (after its alert), never as recorded';
end $$;
