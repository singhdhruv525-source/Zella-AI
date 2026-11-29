-- 14b (with sql/zella_billing_retry_escalation.sql). A retry that finds no billing period charges nothing, never
-- marks the issue resolved, escalates it once with one alert after 5 tries, and keeps trying ---------------------------
do $$ declare m uuid; n uuid; p uuid; u1 uuid; u2 uuid; iss uuid; r public.usage_processing_issues; begin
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
  -- an uncharged text never ages out of the retry. The issue opened when the text was sent; both are now 70 days old,
  -- past the old 60 day scan. A newer text is counted on the next try, but the old one still has no period, so the
  -- issue stays open (never "recorded")
  update sms_messages set created_at = now() - interval '70 days', sent_at = now() - interval '70 days' where id = m;
  update usage_processing_issues set created_at = now() - interval '70 days' + interval '1 minute', next_attempt_at = now() - interval '1 minute' where id = iss;
  alter table sms_messages disable trigger zella_billing_sms_trg;   -- so the newer text is left for the retry to count
  n := pg_temp.sms('b1000000-0000-4000-8000-0000000000ff', 'Inside the current period');
  alter table sms_messages enable trigger zella_billing_sms_trg;
  assert public.zella_billing_retry_charges(10) = 0, 'an issue with an old uncharged text was resolved';
  select * into r from usage_processing_issues where id = iss;
  assert r.status = 'escalated' and r.resolved_at is null and r.attempts = 7, 'old text dropped: ' || row_to_json(r)::text;
  assert exists (select 1 from usage_charges where idempotency_key = 'sms:' || n), 'the newer text was not counted';
  assert not exists (select 1 from usage_charges where idempotency_key = 'sms:' || m), 'the old text was charged with no period';
  raise notice 'PASS an uncharged text never ages out of the retry: an old one with no period keeps the issue open while a newer one is counted';
  -- a text created long before it was sent is still scanned (by when it was sent), even after a later failure of
  -- another text replaced the one named on the issue
  update sms_messages set created_at = now() - interval '200 days' where id = m;
  -- and a text marked sent with no send time, created 200 days ago: found only because the issue keeps every text named on it
  alter table sms_messages disable trigger zella_billing_sms_trg;
  p := pg_temp.sms('b1000000-0000-4000-8000-0000000000ff', 'Marked sent with no send time');
  alter table sms_messages enable trigger zella_billing_sms_trg;
  update sms_messages set sent_at = null, created_at = now() - interval '200 days' where id = p;
  perform public.zella_usage_open_issue('b1000000-0000-4000-8000-0000000000ff', null, 'billing_charge_failed', 'a failure', jsonb_build_object('table', 'sms_messages', 'id', p));
  perform public.zella_usage_open_issue('b1000000-0000-4000-8000-0000000000ff', null, 'billing_charge_failed', 'a later failure', jsonb_build_object('table', 'sms_messages', 'id', n));
  select * into r from usage_processing_issues where id = iss;
  assert r.detail ->> 'id' = n::text, 'test setup: the later failure did not replace the named text';
  assert r.detail -> 'ids' ? m::text and r.detail -> 'ids' ? p::text and r.detail -> 'ids' ? n::text and jsonb_array_length(r.detail -> 'ids') = 3,
         'the issue did not keep every text named on it: ' || r.detail::text;
  update usage_processing_issues set next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 0, 'a text sent late was dropped after the named text was replaced';
  select * into r from usage_processing_issues where id = iss;
  assert r.resolved_at is null and r.attempts = 8, 'sent-late text dropped: ' || row_to_json(r)::text;
  assert not exists (select 1 from usage_charges where idempotency_key = 'sms:' || m), 'the old text was charged with no period';
  assert exists (select 1 from usage_charges where idempotency_key = 'sms:' || p), 'the text with no send time was dropped';
  raise notice 'PASS every text named on an open issue is kept and retried: one sent long after it was created, and one marked sent with no send time, after a later failure replaced the named text';
  -- a billing period that opens later for that time gets the charge, and only then is the issue recorded. Two texts
  -- that are named nowhere on the issue are charged too, found by their dates: u1 was created and sent inside the 60
  -- days before the issue opened (but more than 60 days ago); u2 was created long before and is found by its send time alone
  alter table sms_messages disable trigger zella_billing_sms_trg;
  u1 := pg_temp.sms('b1000000-0000-4000-8000-0000000000ff', 'Unnamed, created before the issue');
  u2 := pg_temp.sms('b1000000-0000-4000-8000-0000000000ff', 'Unnamed, sent before the issue');
  alter table sms_messages enable trigger zella_billing_sms_trg;
  update sms_messages set created_at = now() - interval '72 days', sent_at = now() - interval '72 days' where id = u1;
  update sms_messages set created_at = now() - interval '200 days', sent_at = now() - interval '72 days' where id = u2;
  assert not (select detail -> 'ids' ? u1::text or detail -> 'ids' ? u2::text or detail ->> 'id' in (u1::text, u2::text) from usage_processing_issues where id = iss),
         'test setup: an unnamed text is named on the issue';
  insert into billing_periods (business_id, business_plan_id, period_start, period_end)
  select business_id, business_plan_id, now() - interval '75 days', min(period_start) from billing_periods
   where business_id = 'b1000000-0000-4000-8000-0000000000ff' group by business_id, business_plan_id order by min(period_start) limit 1;
  update usage_processing_issues set next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 1, 'the issue was not resolved once its period existed';
  select * into r from usage_processing_issues where id = iss;
  assert r.status = 'resolved' and r.resolution = 'recorded', 'resolved as: ' || coalesce(r.resolution, 'nothing');
  assert exists (select 1 from usage_charges where idempotency_key = 'sms:' || m), 'the old text was not charged once its period existed';
  assert exists (select 1 from usage_charges where idempotency_key = 'sms:' || u1), 'a text created in the 60 days before the issue opened was not scanned';
  assert exists (select 1 from usage_charges where idempotency_key = 'sms:' || u2), 'a text sent in the 60 days before the issue opened was not scanned';
  raise notice 'PASS a period that opens later gets the charge, and only then is the issue recorded';
  -- after a try with no period, a try that finds nothing left (the text is no longer sent) closes it as having no
  -- billing period, never as "recorded"
  alter table sms_messages disable trigger zella_billing_sms_trg;   -- it is dated before any period just below
  m := pg_temp.sms('b1000000-0000-4000-8000-0000000000ff', 'Before any billing period');
  alter table sms_messages enable trigger zella_billing_sms_trg;
  update sms_messages set sent_at = now() - interval '100 days', created_at = now() - interval '100 days' where id = m;
  perform public.zella_usage_open_issue('b1000000-0000-4000-8000-0000000000ff', null, 'billing_charge_failed', 'test failure', jsonb_build_object('table', 'sms_messages', 'id', m));
  select id into iss from usage_processing_issues where kind = 'billing_charge_failed' and status <> 'resolved' and business_id = 'b1000000-0000-4000-8000-0000000000ff';
  update usage_processing_issues set next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 0, 'resolved with no period';
  assert (select last_error from usage_processing_issues where id = iss) like 'NO_BILLING_PERIOD%', 'no period not recorded on the issue';
  -- another failure joins and replaces last_error; the no-period try is still remembered
  alter table sms_messages disable trigger zella_billing_sms_trg;
  u1 := pg_temp.sms('b1000000-0000-4000-8000-0000000000ff', 'Another failure');
  alter table sms_messages enable trigger zella_billing_sms_trg;
  perform public.zella_usage_open_issue('b1000000-0000-4000-8000-0000000000ff', null, 'billing_charge_failed', 'a later failure', jsonb_build_object('table', 'sms_messages', 'id', u1));
  select * into r from usage_processing_issues where id = iss;
  assert r.last_error = 'a later failure' and r.detail ->> 'no_period' = 'true', 'test setup / no-period try forgotten: ' || row_to_json(r)::text;
  update sms_messages set status = 'failed' where id in (m, u1);
  update usage_processing_issues set next_attempt_at = now() - interval '1 minute' where id = iss;
  assert public.zella_billing_retry_charges(10) = 1, 'the issue with nothing left was not closed';
  select * into r from usage_processing_issues where id = iss;
  assert r.status = 'resolved' and r.resolution = 'no_billing_period', 'nothing left closed as: ' || coalesce(r.resolution, 'nothing');
  assert not exists (select 1 from usage_charges where idempotency_key = 'sms:' || m), 'a text with no period was charged';
  raise notice 'PASS a try that finds nothing left after no period closes the issue as no billing period, never as recorded';
end $$;
