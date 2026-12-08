-- Zella Voice: the failed payment stop, part R12c: calls are forwarded to the business's own number (#169 rebuild,
-- docs/admin/PR169_REBUILD_PLAN.md section 5; owner decisions D-63, D-76, D-123, D-125, D-126 of 4 and 5 Dec 2026;
-- rules BIL-6, P1, ARC-7, ARC-8, NN-11, REL-3).
-- Purpose: while a business is stopped for a failed plan payment (zella_payment_stop) and payment_stop_live is on, the
-- AI receptionist doesn't answer its calls: each call is forwarded to the business's own fallback number (D-76),
-- whatever usage_enforcement.calls says. With no valid number to forward to, the call ends politely as the gate already
-- does ("Sorry, we can't take your call right now. Please try again later.", voice-rules), and Zella Voice gets an
-- urgent platform alert payment_stop_no_number once a day per business (D-126: the number is mandatory, so this should
-- not happen; nothing new is said to callers). While the switch is off nothing changes for callers: each call is only
-- counted in payment_stop_events (area calls, a dry run) and the gate reports what it would do (payment_would).
-- Replaced (each archived first; production's version from sql/zella_call_limits.sql, or this file's, else
-- VERSION_MISMATCH and nothing changes, DB-3):
--   zella_call_gate(business)   adds payment_stopped, payment_enforced and payment_would; while payment_stop_live is on,
--                               a payment stop decides forward or closed (reason payment_stopped, or no_number_to_forward_to). The number is
--                               the same as today: the receptionist's fallback number, E.164, never a line that rings
--                               back into Zella Voice. Still STABLE: it only reads.
--   zella_assistant_for_call    records each call to a stopped business (zella_payment_stop_note, calls); only while
--                               payment_stop_live is on, a payment stop answers forward (forward_number) or closed (reason payment_stopped), records the call as
--                               forwarded_payment or closed_payment, raises the alert when closed, and never sends the
--                               minutes reminder or the allowance alert (they would be untrue, NN-11). With the switch
--                               off the call carries on unchanged. Everything else is unchanged.
--   assistant_deliveries outcome check: adds forwarded_payment and closed_payment (expand only).
-- zella_assistant_for_call has two production versions this file accepts (8 Dec 2026: sql/zella_calls_at_same_time.sql,
-- card 10, was applied and changed it from 03ee44c3 to c53f11fc, reading calls at the same time from the plan, D-105).
-- On 03ee44c3 this file installs ebf1f0cc. On c53f11fc it installs ebf1f0cc with card 10's exact text change made in
-- it (the same old and new text as sql/zella_calls_at_same_time.sql), 86d2f66d, so the plan-based limit is kept; any
-- other result stops the file. The rollback gives back the version it replaced.
-- Apply order (engineering order from the main session, 5 Dec 2026): this file is applied before
-- sql/zella_money_dates.sql, which also replaces zella_call_gate. That file is blocked and must be rebuilt anyway; when it
-- is rebuilt it must accept this file's zella_call_gate and keep the payment stop. Each apply needs the owner's approval.
-- Who can do what after it: no grant changes (same signatures); both functions stay server only.
-- Dependencies: sql/zella_payment_stop.sql (R12a), sql/zella_call_limits.sql (applied). Read committed only, under the
-- zella_schema_change lock. Safe to run twice. Gives up after a 2 second wait for assistant_deliveries (lock_timeout,
-- AI-12), changing nothing.
-- Verify: tests/payment_stop_calls/run.sh. Rollback: sql/rollback/zella_payment_stop_calls_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4); deploy nothing else with it (voice-rules
-- already plays the closed message and dials forward_number).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; d text; i integer; v_base text := '03ee44c36607ca56782820a30bffee82';
  -- [[production's md5, this file's md5 on it], ...]: zella_assistant_for_call has two production versions (card 10)
  known constant jsonb := jsonb_build_object(
    'public.zella_call_gate(uuid)',                    jsonb_build_array(jsonb_build_array('90a0a69e06ec14294b9eb83a4dd1da34', '91549aa5a536820f8bc3cd4e1090551a')),
    'public.zella_assistant_for_call(text,text,text)', jsonb_build_array(jsonb_build_array('03ee44c36607ca56782820a30bffee82', 'ebf1f0cc50ded706b12581b05fb966cd'),
                                                                         jsonb_build_array('c53f11fc73208b85bde7d9bc35ae0b87', '86d2f66d46f0626718765e594c87ff5c')));
  r12a constant jsonb := '{"public.zella_payment_stop(uuid)": "adab91fd1a350efda09b86933f21437d",
                           "public.zella_payment_stop_note(uuid,text)": "72b0acfbc261b987e0bea44ff338b020"}';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.assistant_deliveries') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_call_limits.sql first';
  end if;
  for s in select jsonb_object_keys(r12a) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(to_regprocedure(s))) <> r12a ->> s then
      raise exception 'VERSION_MISMATCH: apply sql/zella_payment_stop.sql first (% is missing or another version)', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(to_regprocedure(s));
    select k.n - 1 into i from jsonb_array_elements(known -> s) with ordinality k(p, n)
     where md5(d) in (k.p ->> 0, k.p ->> 1);
    if i is null then
      raise exception 'VERSION_MISMATCH: % is not a production version (sql/zella_call_limits.sql, sql/zella_calls_at_same_time.sql) or this file''s', s;
    end if;
    if md5(d) = known -> s -> i ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_payment_stop_calls', s, d, md5(d)) on conflict (migration, signature) do nothing;
    end if;
    if s = 'public.zella_assistant_for_call(text,text,text)' then v_base := known -> s -> i ->> 0; end if;
  end loop;
  -- which production version zella_assistant_for_call is built on, for the block after its replacement (this
  -- transaction only)
  perform set_config('zella.payment_stop_calls_base', v_base, true);
end $$;

-- AI-12: zella_assistant_for_call inserts into assistant_deliveries on every call, and changing its check takes ACCESS
-- EXCLUSIVE on the table. Queued behind a call's open transaction, an ALTER with no limit would hold up every later call
-- behind it, so it waits 2 seconds at most: then the file stops with "lock timeout" and its whole transaction rolls
-- back, nothing changed (run it again when calls are quiet). The check is added NOT VALID (no scan) under that lock;
-- it is validated after the commit, in its own step at the end of this file (CodeAnt round 5 on #679): VALIDATE takes
-- only SHARE UPDATE EXCLUSIVE, which calls' inserts don't wait for, so the scan never holds up a call (the voice-rules
-- answer has a 4 second budget). Until it runs, new rows are still checked; only old rows are unscanned, and they all
-- meet this wider check. The timeout is set here, after the advisory locks above, so waiting for another schema change
-- is unchanged.
set local lock_timeout = '2s';
alter table public.assistant_deliveries drop constraint if exists assistant_deliveries_outcome_check;
alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check
  check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage', 'over_call_limit',
                     'forwarded_payment', 'closed_payment')) not valid;

CREATE OR REPLACE FUNCTION public.zella_call_gate(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare e jsonb; v_payg boolean; v_reload boolean; v_can_reload boolean := false; v_mode text; v_raw text; v_number text; v_stop boolean; v_reason text; v_status text;
        a public.auto_reload_settings; c public.billing_pack_catalog; v_spent bigint;
        v_on boolean := public.zella_usage_enforced('calls');
        /* zella_payment_stop_calls: the one payment check (D-123); it decides only while payment_stop_live is on (D-125) */
        v_pay jsonb := public.zella_payment_stop(p_business_id);
        v_paystop boolean := coalesce((v_pay ->> 'enforced')::boolean, false);
begin
  e := public.zella_call_entitlement_check(p_business_id);
  v_status := coalesce(e ->> 'status', 'error');
  if v_status = 'active' then v_stop := false; v_reason := coalesce(e ->> 'reason', 'within_allowance');
  elsif v_status = 'inactive' then v_stop := true; v_reason := coalesce(e ->> 'reason', 'subscription_inactive');
  elsif v_status = 'exhausted' then
    /* zella_call_limits: auto reload first (owner, 18 Nov 2026); reloads run only once payments can charge */
    select coalesce(u.overage_mode, 'stop') into v_mode from public.business_usage_preferences u where u.business_id = p_business_id;
    select * into a from public.auto_reload_settings x where x.business_id = p_business_id and x.resource = 'minutes' and x.enabled;
    v_reload := a.business_id is not null or v_mode = 'auto_top_up';
    -- a reload can still happen: the same conditions lane F's zella_billing_maybe_reload checks before buying a pack
    if a.business_id is not null and public.zella_payments_live()
       and (select s.status from public.subscriptions s where s.business_id = p_business_id) = 'active' then
      -- a reload in flight counts for 30 minutes at most: a purchase stuck pending (a lost provider reply) never keeps
      -- calls open without payment
      -- (no new reload is bought while one is pending, so an older pending one means no reload is coming)
      if exists (select 1 from public.pack_purchases p where p.business_id = p_business_id and p.resource = 'minutes' and p.source = 'auto_reload' and p.status = 'pending') then
        v_can_reload := exists (select 1 from public.pack_purchases p where p.business_id = p_business_id and p.resource = 'minutes' and p.source = 'auto_reload'
                                  and p.status = 'pending' and p.purchased_at > now() - interval '30 minutes');
      else
        select * into c from public.billing_pack_catalog k where k.code = a.pack_code and k.active and k.resource = 'minutes';
        select coalesce(sum(p.price_cents), 0) into v_spent from public.pack_purchases p
         where p.business_id = p_business_id and p.source = 'auto_reload' and p.status in ('pending', 'granted') and p.purchased_at >= date_trunc('month', now());
        v_can_reload := c.code is not null and v_spent + c.price_cents <= a.monthly_cap_cents;
      end if;
    end if;
    -- pay as you go is its own choice (auto top up is a reload), priced by the plan in force now, not a later version
    v_payg := v_mode = 'pay_as_you_go' and coalesce((public.zella_billing_plan_at(p_business_id, now())).overage_cents_per_minute, 0) > 0;
    if v_can_reload then v_stop := false; v_reason := 'auto_reload';
    elsif v_payg then v_stop := false; v_reason := 'pay_as_you_go';
    else v_stop := true; v_reason := case when v_reload then 'auto_reload_unavailable' else 'allowance_used' end;
    end if;
  else
    -- not set up, unreadable or anything else: the same as used up (owner, 18 Nov 2026); never "unlimited"
    v_stop := true; v_reason := 'allowance_unknown';
  end if;
  if v_stop or coalesce((v_pay ->> 'stopped')::boolean, false) then   /* zella_payment_stop_calls: also for a payment stop */
    select cfg.escalation_rules ->> 'fallback_number' into v_raw
      from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
     where ag.business_id = p_business_id and ag.is_default limit 1;
    -- E.164 only (what voice-rules will dial)
    v_number := public.zella_strict_e164(v_raw);
    -- never a line that rings back into Zella Voice (a Zella Voice number, or the business line that forwards to it):
    -- the call would come straight back here and loop
    if v_number is not null and (public.zella_business_for_number(v_number, null, null) is not null
        or exists (select 1 from public.businesses b where b.id = p_business_id
                    and public.zella_strict_e164(b.setup_data #>> '{integrations,phone,forward_from}') = v_number)) then
      v_number := null;
    end if;
  end if;
  return jsonb_build_object(
    /* zella_payment_stop_calls: a payment stop forwards to the business's own number (D-76), whatever
       usage_enforcement.calls says; with no number the call ends politely as before (D-126) */
    'action', case when v_paystop then case when v_number is not null then 'forward' else 'closed' end
                   when not v_on or not v_stop then 'answer' when v_number is not null then 'forward' else 'closed' end,
    'enforced', v_on, 'would_forward', coalesce(v_stop, false) and v_number is not null,
    'would_close', coalesce(v_stop, false) and v_number is null, 'usage_status', v_status, 'usage_reason', v_reason,
    'reason', case when (v_stop or v_paystop) and v_number is null then 'no_number_to_forward_to'
                   when v_paystop then 'payment_stopped' else v_reason end, 'number', v_number,
    'payment_stopped', coalesce((v_pay ->> 'stopped')::boolean, false), 'payment_enforced', v_paystop,
    'payment_would', case when coalesce((v_pay ->> 'stopped')::boolean, false)
                          then case when v_number is not null then 'forward' else 'closed' end end);
end $function$;
CREATE OR REPLACE FUNCTION public.zella_assistant_for_call(p_called_number text, p_vapi_phone_number_id text, p_provider_call_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_biz uuid := public.zella_business_for_number(p_called_number, p_vapi_phone_number_id, null);   -- no fallback: the number decides
  v_cfg jsonb; v_version uuid; v_gate jsonb; v_cap integer; v_live integer;
  v_fallback text := nullif(public.zella_setting('assistant_fallback_id', 'null'::jsonb) #>> '{}', '');
begin
  if v_fallback is not null and v_fallback !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_fallback := null; end if;
  if v_biz is null then
    insert into assistant_deliveries (business_id, provider_call_id, outcome) values (null, left(p_provider_call_id, 120), 'unknown_number');
    return jsonb_build_object('ok', false, 'outcome', 'unknown_number', 'fallback_assistant_id', v_fallback);
  end if;
  /* zella_call_limits: calls at the same time, counted one call start at a time per business */
  perform pg_advisory_xact_lock(hashtextextended('zella_call_limit:' || v_biz::text, 0));
  select coalesce(b.voice_max_concurrent_calls,
           case when (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}') ~ '^[0-9]{1,3}$'
                then greatest(1, (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}')::integer) else 10 end)
    into v_cap from businesses b where b.id = v_biz;
  -- a call with a record counts until it ends; one whose record never arrived (a lost report) only for 10 minutes
  select count(distinct d.provider_call_id) into v_live from assistant_deliveries d
   left join calls c on c.external_call_id = d.provider_call_id
   where d.business_id = v_biz and d.outcome = 'served' and d.created_at > now() - interval '2 hours' and d.provider_call_id is not null
     and d.provider_call_id <> coalesce(left(p_provider_call_id, 120), '')
     and case when c.id is null then d.created_at > now() - interval '10 minutes'
              else c.ended_at is null and c.status not in ('completed', 'missed', 'failed') end;
  /* zella_payment_stop_calls: every call to a business stopped for a failed payment is recorded (a dry run while
     payment_stop_live is off, D-125). The record and the routing below read the stop separately, so the business's
     subscription and the stop switch are held for this call's transaction first: neither can change between the two
     reads, and the record always matches what the call did (CodeAnt on #679) */
  perform 1 from public.subscriptions where business_id = v_biz for share;
  perform 1 from public.platform_settings where key = 'payment_stop_live' for share;
  perform public.zella_payment_stop_note(v_biz, 'calls');
  v_gate := public.zella_call_gate(v_biz);   /* zella_usage_enforcement */
  /* zella_payment_stop_calls: stopped for a failed payment (D-76, D-123): forward to the business's own number, else
     end politely and tell Zella Voice (D-126); never a minutes reminder, which would be untrue */
  if coalesce((v_gate ->> 'payment_enforced')::boolean, false) then
    insert into assistant_deliveries (business_id, provider_call_id, outcome)
    values (v_biz, left(p_provider_call_id, 120), case when v_gate ->> 'action' = 'forward' then 'forwarded_payment' else 'closed_payment' end);
    if v_gate ->> 'action' = 'forward' then
      return jsonb_build_object('ok', false, 'outcome', 'forward', 'reason', 'payment_stopped', 'forward_number', v_gate ->> 'number');
    end if;
    begin
      -- once a day per business, also after a person resolved that day's alert (the alert function only folds open ones;
      -- CodeAnt on #679)
      if not exists (select 1 from public.platform_alerts a where a.kind = 'payment_stop_no_number' and a.business_id = v_biz
                       and a.dedupe_key = to_char(now(), 'YYYYMMDD') and a.status = 'resolved') then
        perform public.zella_platform_alert('payment_stop_no_number', 'Calls ended: paused for payment, no number to forward to',
          'A call to this business was ended politely because the business is paused for a failed payment and has no valid fallback number to forward callers to. Add its fallback number.',
          'urgent', v_biz, to_char(now(), 'YYYYMMDD'), jsonb_build_object('reason', 'no_number_to_forward_to'));
      end if;
    exception when others then null;   -- an alert never stops the call decision
    end;
    return jsonb_build_object('ok', false, 'outcome', 'closed', 'reason', 'payment_stopped');
  end if;
  if v_live >= coalesce(v_cap, 10) and v_gate ->> 'action' <> 'forward' then
    insert into assistant_deliveries (business_id, provider_call_id, outcome) values (v_biz, left(p_provider_call_id, 120), 'over_call_limit');
    return jsonb_build_object('ok', false, 'outcome', 'closed', 'reason', 'over_call_limit');
  end if;
  if v_gate ->> 'action' in ('forward', 'closed') then
    insert into assistant_deliveries (business_id, provider_call_id, outcome)
    values (v_biz, left(p_provider_call_id, 120), case when v_gate ->> 'action' = 'forward' then 'forwarded_usage' else 'closed_usage' end);
    -- reminders, at most once every 6 hours: the owners (in app, and email once email is live), or Zella Voice when
    -- the allowance can't be read
    begin
      if v_gate ->> 'usage_status' <> 'exhausted' then   -- unknown allowance or a subscription that isn't active
        perform public.zella_platform_alert('usage_allowance_unknown', case when v_gate ->> 'usage_status' = 'inactive'
            then 'Calls stopped: subscription not active' else 'Calls stopped: minutes allowance unknown' end,
          case when v_gate ->> 'usage_status' = 'inactive' then 'A call to this business was not answered by the AI receptionist because its subscription is not active.'
               else 'A call to this business was not answered by the AI receptionist because its minutes allowance is not set up or could not be read.' end,
          'warning', v_biz, to_char(now(), 'YYYYMMDD'), jsonb_build_object('status', v_gate ->> 'usage_status'));
      elsif not exists (select 1 from staff_notifications n where n.business_id = v_biz and n.kind = 'minutes_used_up' and n.created_at > now() - interval '6 hours') then
        perform public.zella_notify_owners(v_biz, 'minutes_used_up', 'Your receptionist minutes are used up',
          'Calls are ' || case when v_gate ->> 'action' = 'forward' then 'being forwarded to your own number' else 'not being answered' end
          || '. Buy more minutes or turn on auto reload in Billing to start answering again.', 'warning', 'billing');
      end if;
    exception when others then null;   -- a reminder never stops the call decision
    end;
    if v_gate ->> 'action' = 'forward' then
      return jsonb_build_object('ok', false, 'outcome', 'forward', 'reason', v_gate ->> 'reason', 'forward_number', v_gate ->> 'number');
    end if;
    return jsonb_build_object('ok', false, 'outcome', 'closed', 'reason', v_gate ->> 'usage_reason');
  end if;
  v_cfg := public.zella_assistant_config(v_biz);
  select v.id into v_version from agent_config_versions v where v.business_id = v_biz and v.status = 'published' order by v.published_at desc nulls last limit 1;
  if coalesce((v_cfg ->> 'ready_to_send')::boolean, false) then
    update agent_config_versions set sync_status = 'live', sync_error = null where id = v_version and (sync_status <> 'live' or sync_error is not null);
    insert into assistant_deliveries (business_id, version_id, provider_call_id, outcome, config_hash)   /* zella_delivery_evidence */
    values (v_biz, v_version, left(p_provider_call_id, 120), 'served', md5((v_cfg -> 'assistant')::text));
    return jsonb_build_object('ok', true, 'outcome', 'served', 'version_id', v_version, 'config_hash', md5((v_cfg -> 'assistant')::text), 'assistant', v_cfg -> 'assistant');
  end if;
  update agent_config_versions set sync_status = 'failed', sync_error = left(array_to_string(array(select jsonb_array_elements_text(v_cfg -> 'problems')), '; '), 500)
   where id = v_version and sync_status <> 'failed';
  insert into assistant_deliveries (business_id, version_id, provider_call_id, outcome, problems)
  values (v_biz, v_version, left(p_provider_call_id, 120), 'not_ready', coalesce(v_cfg -> 'problems', '[]'));
  -- the owners hear about it once a day at most; the problems are platform settings the Zella Voice team fixes
  if not exists (select 1 from staff_notifications n where n.business_id = v_biz and n.kind = 'assistant_not_ready' and n.created_at > now() - interval '24 hours') then
    begin
      perform public.zella_notify_owners(v_biz, 'assistant_not_ready', 'A call could not use your receptionist settings',
        'The Zella Voice team has been told what to fix. Calls are ' || case when v_fallback is null then 'not being answered by the AI receptionist' else 'using the standby receptionist' end || ' until then.', 'warning', 'receptionist');
    exception when others then null;
    end;
  end if;
  return jsonb_build_object('ok', false, 'outcome', 'not_ready', 'problems', coalesce(v_cfg -> 'problems', '[]'), 'fallback_assistant_id', v_fallback);
end $function$;
-- on card 10's production version (c53f11fc): card 10's exact text change, made in the version above, so calls at the
-- same time still come from the plan (zella_concurrent_call_limit, D-105). The old text must be there exactly once and
-- the result must be 86d2f66d, otherwise the whole file stops (VERSION_MISMATCH) and nothing changes
do $$
declare d text; n text; want text;
  sig constant text := 'public.zella_assistant_for_call(text,text,text)';
  old_text constant text := $o$  select coalesce(b.voice_max_concurrent_calls,
           case when (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}') ~ '^[0-9]{1,3}$'
                then greatest(1, (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}')::integer) else 10 end)
    into v_cap from businesses b where b.id = v_biz;$o$;
  new_text constant text := $n$  v_cap := public.zella_concurrent_call_limit(v_biz);   /* zella_calls_at_same_time: from the plan (D-105) */$n$;
begin
  if current_setting('zella.payment_stop_calls_base', true) = 'c53f11fc73208b85bde7d9bc35ae0b87' then
    d := pg_get_functiondef(sig::regprocedure);
    n := replace(d, old_text, new_text);
    if (length(d) - length(n)) <> length(old_text) - length(new_text) or md5(n) <> '86d2f66d46f0626718765e594c87ff5c' then
      raise exception 'VERSION_MISMATCH: card 10''s change could not be made exactly in %', sig;
    end if;
    execute n;
  end if;
  want := case current_setting('zella.payment_stop_calls_base', true)
            when 'c53f11fc73208b85bde7d9bc35ae0b87' then '86d2f66d46f0626718765e594c87ff5c' else 'ebf1f0cc50ded706b12581b05fb966cd' end;
  if md5(pg_get_functiondef(sig::regprocedure)) <> want then
    raise exception 'VERSION_MISMATCH: % is not the version this file makes on its production version', sig;
  end if;
end $$;
commit;

-- The outcome check's scan, after the commit and in its own transaction (CodeAnt round 5 on #679): SHARE UPDATE
-- EXCLUSIVE only, so calls go on writing assistant_deliveries while it runs. Waits 2 seconds at most for another
-- schema change or vacuum; if it stops, the check stays NOT VALID (new rows are still checked): run this line again.
-- Safe to run twice.
set lock_timeout = '2s';
alter table public.assistant_deliveries validate constraint assistant_deliveries_outcome_check;
reset lock_timeout;
