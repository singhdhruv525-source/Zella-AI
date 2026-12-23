-- Zella Voice: cancelling a plan while a Stripe schedule is attached (found while fixing audit S1, 22 Dec 2026;
-- docs/PAYMENTS_ARCHITECTURE.md §6.3 and §16.8). Stripe refuses every change of cancel_at_period_end while a subscription
-- is managed by a schedule ("updating any cancelation behavior directly is not allowed", sandbox 22 Dec 2026), so an owner
-- who cancelled with a switch to a smaller plan scheduled had their cancelling held: Stripe would have gone on charging. And a
-- schedule made on a plan that is already cancelling quietly takes the cancelling off (sandbox: cancel_at_period_end
-- false once our phases are set). This file:
--   1. zella_stripe_schedule_clear(subscription, release): whether a schedule is attached or being made, and, asked to,
--      releases it the way its own flow does. Answers none, waiting (a release is on its way) or person.
--        a switch still being set up is cancelled; a scheduled one is released and, once Stripe confirms it, the plan
--        in force is put back and the owner told (never before: Stripe may refuse); a schedule that did its work is only released (schedule_done);
--        a paid renewal's schedule is not released before its period starts: its plan change is paid for, so a person
--        decides. Once the period has started it did its work and is released too (schedule_done), unless the paid change
--        never reached Stripe: then a person is asked as well.
--   2. zella_stripe_cancel_sync: cancelling sends nothing while a schedule is attached; it is sent when Stripe confirms the
--      release (zella_stripe_cancel_resume, from each release's answer). Keeping the plan, when Stripe never had the
--      cancelling, sends nothing and leaves the schedule alone; a release not sent yet is taken back.
--   3. A release with no clear answer, or refused, stays held with the one alert it already has, and the cancelling is not
--      sent on a guess. Stripe answering that the schedule is released already is taken as the release.
--   4. A cancelling never ends the plan before the end of a period that is paid for (zella_stripe_cancel_hold): a renewal paid
--      ahead, or paid for a period Stripe's own doesn't match, holds it with one alert (cancel_after_paid_renewal). It goes
--      when Stripe's period is the paid one; when it never will be, a person decides. One Stripe has already is taken back,
--      and a renewal paid after cancelling moves the end to the end of what is paid; the "Continue my plan" link already sent
--      still works for that cancellation (zella_continue_plan_link).
--   5. A plan change is refused while the plan is cancelling (PLAN_CANCELLING).
-- No table changes. Needs sql/zella_stripe_schedule_phases.sql (before this). Read committed only, under the
-- zella_schema_change and zella_billing_chain locks. Safe to run twice. Rollback:
-- sql/rollback/zella_stripe_cancel_with_schedule_rollback.sql. Tests: tests/stripe_cancel_with_schedule/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

-- the version before this file first, this file's second; anything else is refused
do $$
declare s text; d text; a_txt text; a_md5 text; v_have boolean; m constant text := 'zella_stripe_cancel_with_schedule';
  known constant jsonb := '{
    "public.zella_stripe_cancel_sync(uuid,integer)": ["95a45270466f1cd39ee5c389b911e56a", "7101a686a9458f780ca39a21f76aea47"],
    "public.zella_stripe_after_schedule_release(billing_outbox)": ["637c3441d7fa1f5bfb5ab2e7673915a6", "954e293c18e387d02d63910c9ab0a00a"],
    "public.zella_stripe_failed_schedule_release(billing_outbox)": ["b2a06b9b50eac41d194923ec162cd9bb", "d48ce21e63abe4bfefd8ee4469fbdae2"],
    "public.zella_stripe_failed_schedule(billing_outbox)": ["edd928bf9e15d156bdd42b674dd909c5", "1e3d063ff34bfacd84f099fb8c02f847"],
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["e85fc90ac99b0466468f90908edf0015", "ad2e878111212bb6b6cb344d98aea900"],
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": ["8af93a8b3195e5c4e5a018bd1e39d294", "f6274cecd9d0670b8fc3365f27dcbfe3"],
    "public.zella_renewal_change_undo(uuid,text,text,uuid)": ["2912d7f2a80eca1a58ccf0bc0d8c6501", "154be01ffa69e3ee5263f051e8ce1670"],
    "public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)": ["6fc892e4238e92710977b16e5684b42e", "0fba9bd8a94f0f0703e707a2b9d441f3"],
    "public.zella_stripe_after_cancel(billing_outbox)": ["7c65d1baa034eced5c2803761f21139c", "5b99799750d4b3c27396c2670a57dbb3"],
    "public.zella_stripe_cancel_check(billing_events,jsonb)": ["fbfb923606af688cbaf3ff1582901a51", "4bf22a3f909ae2514a9969057d8fd1f4"],
    "public.zella_continue_plan_link(uuid,timestamp with time zone,boolean,text)": ["d9bd68a917c02741e2084ef21ccb5b6f", "ebd819cadfc9a1ddb8e1b832702c3539"]
  }';
  owned constant jsonb := '{
    "public.zella_schedule_release_state(text[])": "557b86d60f05ca64d603303cf5cea194",
    "public.zella_schedule_released_already(billing_outbox)": "baf1e1fa0ab03b5074eaec9f0326855d",
    "public.zella_stripe_schedule_clear(uuid,uuid,boolean)": "628dbae74df35b9e4191b649c605b24e",
    "public.zella_stripe_cancel_resume(uuid)": "6fe83167a97c7e0495a7f1a5f86e58ad",
    "public.zella_stripe_cancel_hold(uuid)": "8c98db24d20613b33064d965ddf7ef7d",
    "public.zella_stripe_after_schedule_done(billing_outbox)": "16594ddea2583c0382d632ac1c9320c4",
    "public.zella_stripe_after_renewal_release(billing_outbox)": "3015778055b9939c891e7704dd8c9548",
    "public.zella_stripe_failed_schedule_done(billing_outbox)": "1f793f93a3cb8d437b2800beeff0a132",
    "public.zella_stripe_failed_renewal_release(billing_outbox)": "3c309da424a09c8004fd4d53d174f2a0"
  }';
begin
  if to_regprocedure('public.zella_renewal_schedule_waiting(uuid)') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_stripe_schedule_phases.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = m and a.signature = s;
    v_have := found;
    if md5(d) = known -> s ->> 0 then
      if v_have and (a_txt is distinct from md5(d) or a_md5 is distinct from md5(d)) then
        raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (migration %)', s, m;
      end if;
      if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values (m, s, d, md5(d)); end if;
    elsif md5(d) = known -> s ->> 1 then
      if not v_have or a_txt is distinct from known -> s ->> 0 or a_md5 is distinct from known -> s ->> 0 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed', s;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;
set local lock_timeout = '2s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. is a schedule attached, and its release
-- ---------------------------------------------------------------------------------------------------------------
-- Stripe's answer to releasing a schedule that is released already (a person did it, or it ran out): "... currently in the
-- `released` status ..." (sandbox, 22 Dec 2026)
create or replace function public.zella_schedule_released_already(b public.billing_outbox) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(b.path ~ '^/v1/subscription_schedules/[^/]+/release$' and b.response ->> 'status' = '400'
                  and b.error ~ 'currently in the `(released|completed)` status', false);
$$;
-- What became of a release command: 'done' (Stripe confirmed it, or says the schedule is released already), 'waiting',
-- 'stuck' (held: refused, or no clear answer; a person has its alert) or null (never asked for). Server only.
create or replace function public.zella_schedule_release_state(p_keys text[]) returns text
language sql stable security definer set search_path = public as $$
  select case when bool_or(b.status = 'sent' or (b.status in ('held', 'cancelled') and public.zella_schedule_released_already(b))) then 'done'
              when bool_or(b.status in ('pending', 'sending', 'retry_wait')) then 'waiting'
              when bool_or(b.status = 'held') then 'stuck' end
    from public.billing_outbox b where b.idempotency_key = any (p_keys);
$$;

create or replace function public.zella_stripe_schedule_clear(p_business_id uuid, p_subscription uuid, p_release boolean) returns text
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; r public.renewal_checkouts; v text; v_out text := 'none'; v_started boolean;
begin
  for c in select * from public.billing_plan_changes where subscription_id = p_subscription and direction = 'down'
              and (status = 'preparing' or stripe_schedule_id is not null or exists (select 1 from public.billing_outbox b
                    where b.local_kind = 'plan_change' and b.local_id = billing_plan_changes.id and b.kind = 'schedule' and b.status in ('sending', 'retry_wait')))
            order by created_at for update loop
    if c.status = 'preparing' and p_release then
      -- still being set up: cancelled here; a schedule Stripe has, or is making now, is released
      perform public.zella_plan_change_cancel_preparing(c.id, null, 'cancelling', 'The plan was cancelled');
      select * into c from public.billing_plan_changes where id = c.id;
    end if;
    if c.stripe_schedule_id is null then
      -- none yet: only a command that may have reached Stripe counts
      if c.status = 'preparing' or exists (select 1 from public.billing_outbox b where b.local_kind = 'plan_change' and b.local_id = c.id and b.kind = 'schedule'
                                             and b.status in ('sending', 'retry_wait')) then
        v_out := case when v_out = 'person' then v_out else 'waiting' end;
      end if;
      continue;
    end if;
    v := public.zella_schedule_release_state(array['release:' || c.id, 'schedule-done:' || c.id]);
    if v = 'done' then continue; end if;
    if v = 'stuck' then v_out := 'person'; continue; end if;
    if v is null and p_release then
      v_started := c.status = 'applied' or exists (select 1 from public.business_plans n where n.id = c.to_plan_id and n.effective_from <= now());
      if v_started then
        perform public.zella_billing_outbox_add(p_business_id, 'schedule_done', 'schedule-done:' || c.id, 'POST',
          '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id);
      else
        perform public.zella_billing_outbox_add(p_business_id, 'schedule_release', 'release:' || c.id, 'POST',
          '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id);
      end if;
    end if;
    v_out := case when v_out = 'person' then v_out else 'waiting' end;
  end loop;
  for r in select * from public.renewal_checkouts where subscription_id = p_subscription and status = 'paid' and plan_change and change_when = 'renewal'
              and (stripe_schedule_id is not null or change_status = 'pending') order by created_at for update loop
    v := public.zella_schedule_release_state(array['renewal-release:' || r.id, 'schedule-done:' || r.id]);
    if v = 'done' then continue; end if;
    if v = 'waiting' then v_out := case when v_out = 'person' then v_out else 'waiting' end; continue; end if;
    -- paid for and not started, its plan change not at Stripe yet, or a release that is stuck: never undone here
    if v = 'stuck' or r.stripe_schedule_id is null or r.change_status = 'pending' or r.period_start > now() then v_out := 'person'; continue; end if;
    if p_release then
      perform public.zella_billing_outbox_add(p_business_id, 'schedule_done', 'schedule-done:' || r.id, 'POST',
        '/v1/subscription_schedules/' || r.stripe_schedule_id || '/release', '{}'::jsonb, 'renewal', r.id);
    end if;
    v_out := case when v_out = 'person' then v_out else 'waiting' end;
  end loop;
  return v_out;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. the cancelling, sent once nothing is attached
-- ---------------------------------------------------------------------------------------------------------------
-- Whether cancelling at Stripe now would end the plan before the end of a period the owner has paid for (cancel_at_period_end
-- ends it with the period Stripe is in): null when it would not, else the paid renewal, the end of what is paid for, whether
-- that period is still ahead, and why (server only):
--   change  its plan change waits in a schedule or hasn't reached Stripe yet
--   ahead   its period hasn't started; Stripe's next period is the paid one, so the cancelling can go when it starts
--   short   Stripe's own period will not end with the paid one (paid after Stripe's renewal day, or a switch to another
--           interval or to a new period from today failed): no date here is safe, a person decides
create or replace function public.zella_stripe_cancel_hold(p_subscription uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when x.why is not null then jsonb_build_object('checkout_id', x.id, 'why', x.why, 'ahead', x.period_start > now(), 'paid_to', x.period_end, 'plan_change', x.plan_change) end
    from (select r.*, case
            when r.plan_change and (r.change_status = 'pending' or (r.change_status = 'done' and r.change_when = 'renewal' and r.period_start > now())) then 'change'
            when r.plan_change and r.change_status = 'failed' and (r.change_when = 'now' or r.billing_interval is distinct from s.billing_interval) then 'short'
            when r.period_start = r.paid_at and not (r.plan_change and r.change_when = 'now') then 'short'
            when r.period_start > now() then 'ahead' end as why
            from public.renewal_checkouts r join public.subscriptions s on s.id = r.subscription_id
           where r.subscription_id = p_subscription and r.status = 'paid' and r.period_end > now() order by r.period_end desc limit 1) x;
$$;

create or replace function public.zella_stripe_cancel_sync(p_business_id uuid, p_attempt integer default 1) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.subscriptions; o public.billing_outbox; v_key text; v_now boolean; v_sched text; v_hold jsonb; v_text text; v_maybe boolean;
begin
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe' and external_subscription_id is not null for update;
  if s.id is null or s.status in ('cancelled', 'expired', 'pending_payment') or s.desired_cancel_at_period_end is null then return null; end if;
  v_now := s.status = 'trial' and s.desired_cancel_at_period_end;
  -- one key per choice (version) and attempt: a new choice is never answered by an older, cancelled command
  v_key := case when v_now then 'cancelnow:' || s.external_subscription_id || ':' || s.cancel_version
                else 'cancel:' || s.external_subscription_id || ':' || s.cancel_version || ':' || p_attempt end;
  v_maybe := coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false) or exists (select 1 from public.billing_outbox b where b.kind = 'cancel' and b.local_id = s.id
    and b.status = 'retry_wait' and (b.body ->> 'cancel_at_period_end')::boolean);   -- Stripe has the cancelling, or may have
  -- older versions still waiting are never sent: the latest choice wins (one already being sent stays tracked)
  update public.billing_outbox set status = 'cancelled', updated_at = now()
   where business_id = p_business_id and kind = 'cancel' and status in ('pending', 'retry_wait') and local_id = s.id and idempotency_key <> v_key;
  if v_now then
    -- (a trial is deleted at once: Stripe cancels its schedule with it, sandbox 22 Dec 2026)
    o := public.zella_billing_outbox_add(p_business_id, 'cancel', v_key, 'DELETE', '/v1/subscriptions/' || s.external_subscription_id, '{}'::jsonb, 'subscription', s.id);
    return o.id;
  end if;
  if not s.desired_cancel_at_period_end then
    perform public.zella_resolve_platform_alerts('cancel_after_paid_renewal', p_business_id, null, 'The owner kept the plan');
    -- kept before the worker took the release that cancelling asked for: Stripe never heard of it, so the switch stays
    -- scheduled. Its key is freed for a later cancelling. Never one the owner asked for by cancelling the switch itself.
    update public.billing_outbox b set status = 'cancelled', error = 'the plan was kept before this was sent', idempotency_key = b.idempotency_key || ':unsent:' || b.id, updated_at = now()
      from public.billing_plan_changes c
     where b.business_id = p_business_id and b.kind = 'schedule_release' and b.status = 'pending' and b.attempts = 0 and b.local_kind = 'plan_change' and b.local_id = c.id
       and b.idempotency_key = 'release:' || c.id and c.subscription_id = s.id and c.status = 'scheduled' and c.failure_reason is null
       and not exists (select 1 from public.audit_logs l where l.business_id = p_business_id and l.entity_id = c.id and l.action = 'billing.plan_downgrade_cancelled');
  end if;
  if s.desired_cancel_at_period_end then v_hold := public.zella_stripe_cancel_hold(s.id); end if;
  if v_hold is not null then
    -- a cancelling never ends the plan before the end of a period that is paid for: held, with one alert. One Stripe has
    -- already is taken back there (not while a schedule is attached or being made: Stripe refuses it, and the schedule takes
    -- the cancelling off itself). Asked again after every renewal answer and subscription event
    v_text := case when v_hold ->> 'why' = 'ahead' then 'The owner paid the next period' || case when (v_hold ->> 'plan_change')::boolean then ', but its plan change failed' else '' end
             || '. Stripe would end the plan before it, so the cancelling is not sent yet. It goes by itself when that period starts, which closes this alert.'
        when v_hold ->> 'why' = 'change' and (v_hold ->> 'ahead')::boolean then 'The owner paid the next period and its plan change waits in a Stripe schedule, so the cancelling was not sent: Stripe refuses it, and releasing the schedule would undo a paid change. Agree with the owner what happens to the paid period, then cancel in Stripe by hand.'
        when v_hold ->> 'why' = 'change' then 'The period the owner paid for has started, but its plan change never reached Stripe, so the cancelling was not sent. Check the renewal''s commands and the plan Stripe bills. Agree with the owner what happens to the paid period, then cancel in Stripe by hand.'
        else 'The owner paid for a period that Stripe''s own period doesn''t match, so cancelling in the normal way would end the plan before the paid period does and was not sent. Agree with the owner what happens, then set the end in Stripe by hand.' end
      || ' Paid until ' || to_char((v_hold ->> 'paid_to')::timestamptz at time zone 'UTC', 'YYYY-MM-DD HH24:MI') || ' UTC.';
    if not exists (select 1 from public.platform_alerts a where a.kind = 'cancel_after_paid_renewal' and a.business_id = p_business_id and a.status <> 'resolved' and a.detail = v_text) then
      perform public.zella_platform_alert('cancel_after_paid_renewal', 'A plan was cancelled after its renewal was paid', v_text,
        case when v_hold ->> 'why' = 'ahead' and not (v_hold ->> 'plan_change')::boolean then 'warning' else 'urgent' end,
        p_business_id, 'cancel_after_paid_renewal:' || (v_hold ->> 'checkout_id'), jsonb_build_object('checkout_id', v_hold ->> 'checkout_id', 'why', v_hold ->> 'why'));
    end if;
    update public.billing_outbox set status = 'cancelled', error = 'a paid period would have ended too early', updated_at = now()
     where kind = 'cancel' and local_id = s.id and status in ('pending', 'retry_wait') and (body ->> 'cancel_at_period_end')::boolean;
    if v_maybe and not exists (select 1 from public.billing_outbox b where b.kind = 'cancel' and b.local_id = s.id and (b.status in ('pending', 'sending', 'retry_wait')
                         or (b.status = 'held' and not (b.body ->> 'cancel_at_period_end')::boolean and starts_with(b.idempotency_key, 'cancel:' || s.external_subscription_id || ':' || s.cancel_version || ':'))))   -- one refused, or unclear, has its own alert
       and public.zella_stripe_schedule_clear(p_business_id, s.id, false) = 'none' then
      o := public.zella_billing_outbox_add(p_business_id, 'cancel', 'cancel:' || s.external_subscription_id || ':' || s.cancel_version || ':' || public.zella_stripe_cancel_next_attempt(s),
        'POST', '/v1/subscriptions/' || s.external_subscription_id, jsonb_build_object('cancel_at_period_end', false), 'subscription', s.id);
      return o.id;
    end if;
    return null;
  end if;
  -- Stripe refuses either choice while a schedule is attached (sql/zella_stripe_cancel_with_schedule.sql): release it
  -- first when cancelling; this is asked again when the release is confirmed (zella_stripe_cancel_resume)
  v_sched := public.zella_stripe_schedule_clear(p_business_id, s.id, s.desired_cancel_at_period_end);
  if v_sched <> 'none' then return null; end if;
  -- Stripe's period is the paid one now, and nothing is in the way: the question to a person is over
  perform public.zella_resolve_platform_alerts('cancel_after_paid_renewal', p_business_id, null, 'The cancelling goes to Stripe');
  o := public.zella_billing_outbox_add(p_business_id, 'cancel', v_key,
    'POST', '/v1/subscriptions/' || s.external_subscription_id, jsonb_build_object('cancel_at_period_end', s.desired_cancel_at_period_end), 'subscription', s.id);
  return o.id;
end $$;

-- A schedule is gone, or a renewal moved on: the owner's latest choice, if Stripe doesn't have it yet; and a cancelling Stripe
-- has that would cut a paid period short is taken back (server only).
create or replace function public.zella_stripe_cancel_resume(p_business_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.subscriptions;
begin
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe' for update;
  if s.id is null or s.desired_cancel_at_period_end is null
     or (s.desired_cancel_at_period_end = coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)
         and (not s.desired_cancel_at_period_end or public.zella_stripe_cancel_hold(s.id) is null)) then return; end if;
  if exists (select 1 from public.billing_outbox where kind = 'cancel' and local_id = s.id and status in ('pending', 'retry_wait', 'sending')) then return; end if;
  perform public.zella_stripe_cancel_sync(p_business_id, public.zella_stripe_cancel_next_attempt(s));
end $$;

-- each release confirmed (or found released already): the cancelling goes on. The three commands share the endings
create or replace function public.zella_stripe_after_schedule_release(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; nv public.business_plans; po public.business_plans; v_to text;
begin
  update public.billing_plan_changes set status = case when failure_reason is null then 'cancelled' else 'failed' end, updated_at = now()
   where id = r.local_id and status = 'scheduled' returning * into c;
  if c.id is not null then
    select * into nv from public.business_plans where id = c.to_plan_id;
    if nv.id is not null and c.to_values is not null and nv.effective_from <= now() then
      perform public.zella_platform_alert('plan_change_restore_late', 'A cancelled downgrade had already started',
        'Stripe released the schedule after the smaller plan started. Check the plan Stripe bills against the plan in force.', 'warning',
        c.business_id, 'plan_change_restore_late:' || c.id, jsonb_build_object('change_id', c.id));
    else
      perform public.zella_plan_change_restore(c.id);
      if c.status = 'failed' then perform public.zella_plan_change_failed_notice(c.id);
      -- cancelled with the plan (cancelling the switch itself wrote its own entry): the owner is told now that Stripe
      -- confirmed it, never before
      elsif not exists (select 1 from public.audit_logs l where l.business_id = c.business_id and l.entity_id = c.id and l.action = 'billing.plan_downgrade_cancelled') then
        select * into po from public.business_plans where id = c.from_plan_id;
        v_to := initcap(coalesce(c.to_tier, 'the smaller plan'));
        insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
        values (c.business_id, null, 'billing.plan_downgrade_cancelled', 'billing_plan_change', c.id, jsonb_build_object('reason', 'The plan was cancelled'));
        perform public.zella_notify_owners(c.business_id, 'plan_switch_dropped', 'Your switch to ' || v_to || ' won''t happen',
          case when (select coalesce(s.desired_cancel_at_period_end, false) from public.subscriptions s where s.id = c.subscription_id)
               then 'You cancelled your plan, so the switch to ' || v_to || ' was cancelled too. You stay on ' || initcap(po.tier) || ' until your plan ends.'
               else 'When you cancelled your plan, your switch to ' || v_to || ' was cancelled too. You stay on ' || initcap(po.tier) || '. If you still want ' || v_to || ', choose it again.' end,
          'info', 'settings');
      end if;
    end if;
  end if;
  perform public.zella_stripe_cancel_resume(r.business_id);
end $$;
create or replace function public.zella_stripe_after_schedule_done(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_stripe_cancel_resume(r.business_id); $$;
create or replace function public.zella_stripe_after_renewal_release(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_stripe_cancel_resume(r.business_id); $$;

-- Stripe refused to release it. Released already: the same as confirmed. Otherwise as before: the downgrade stays
-- scheduled, the refusal is recorded on it, and the held command's alert asks a person.
create or replace function public.zella_stripe_failed_schedule_release(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.zella_schedule_released_already(r) then
    update public.billing_outbox set status = 'cancelled', updated_at = now() where id = r.id;   -- settled: no alert
    perform public.zella_stripe_after_schedule_release(r);
    return;
  end if;
  update public.billing_plan_changes set release_error = left(coalesce(r.error, 'refused'), 300), updated_at = now() where id = r.local_id and status = 'scheduled';
end $$;
create or replace function public.zella_stripe_failed_schedule_done(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.zella_schedule_released_already(r) then return; end if;
  update public.billing_outbox set status = 'cancelled', updated_at = now() where id = r.id;
  perform public.zella_stripe_cancel_resume(r.business_id);
end $$;
create or replace function public.zella_stripe_failed_renewal_release(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_stripe_failed_schedule_done(r); $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. exact edits: each text must be there exactly once
-- ---------------------------------------------------------------------------------------------------------------
create or replace function pg_temp.zella_patch(p_sig text, p_from text, variadic p_edits text[]) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure); n int := 1;
begin
  if md5(d) <> p_from then return; end if;   -- this file's version already (the guard above accepted nothing else)
  while n < array_length(p_edits, 1) loop
    if (length(d) - length(replace(d, p_edits[n], ''))) / length(p_edits[n]) <> 1 then
      raise exception 'VERSION_MISMATCH: % does not have the expected text once (edit %)', p_sig, (n + 1) / 2;
    end if;
    d := replace(d, p_edits[n], p_edits[n + 1]); n := n + 2;
  end loop;
  execute d;
end $$;

-- Stripe refused to make a schedule for a switch that was cancelled meanwhile: nothing is attached, so the cancelling goes on
select pg_temp.zella_patch('public.zella_stripe_failed_schedule(billing_outbox)', 'edd928bf9e15d156bdd42b674dd909c5',
  $a$'no code') || ')', r.id);
$a$, $b$'no code') || ')', r.id);
  perform public.zella_stripe_cancel_resume(r.business_id);
$b$);
-- a paid renewal's plan change given up before Stripe had a schedule: nothing is attached and no release will answer, so
-- the cancelling is asked again from here
select pg_temp.zella_patch('public.zella_renewal_change_undo(uuid,text,text,uuid)', '2912d7f2a80eca1a58ccf0bc0d8c6501',
  $a$You don''t need to do anything or pay again.', 'warning', 'settings');
$a$, $b$You don''t need to do anything or pay again.', 'warning', 'settings');
  if c.stripe_schedule_id is null then perform public.zella_stripe_cancel_resume(c.business_id); end if;
$b$);
-- a command settled by its own handler (released already) needs no alert
select pg_temp.zella_patch('public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)', 'e85fc90ac99b0466468f90908edf0015',
  $a$  if exists (select 1 from public.platform_alerts a where$a$,
  $b$  if public.zella_schedule_released_already(r) then return 'held'; end if;
  if exists (select 1 from public.platform_alerts a where$b$,
  $a$using r; end if;
    return 'sent';$a$, $b$using r; end if;
    if r.local_kind = 'renewal' then perform public.zella_stripe_cancel_resume(r.business_id); end if;   -- a paid plan change moved on
    return 'sent';$b$);
-- paid after cancelling (a checkout still open): the plan ends with the period paid for, here and at Stripe
select pg_temp.zella_patch('public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)', '6fc892e4238e92710977b16e5684b42e',
  $a$  update public.billing_events set business_id = r.business_id where id = e.id;
$a$, $b$  -- (the old end and the cancellation it belongs to are recorded, for the link in the email already sent)
  with m as (update public.businesses b set cancel_at = r.period_end, updated_at = now() from (select x.id, x.cancel_at from public.businesses x where x.id = r.business_id for update) o
              where b.id = o.id and b.cancel_at < r.period_end and b.cancelled_at is null returning o.cancel_at as was, b.cancel_requested_at as asked)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  select r.business_id, null, 'billing.cancel_end_moved', 'business', r.business_id, jsonb_build_object('cancel_at', m.was),
         jsonb_build_object('cancel_at', r.period_end, 'cancel_requested_at', m.asked, 'checkout_id', r.id) from m;
  perform public.zella_stripe_cancel_resume(r.business_id);
  update public.billing_events set business_id = r.business_id where id = e.id;
$b$);
-- Stripe took a cancelling that would now cut a paid period short: taken back
select pg_temp.zella_patch('public.zella_stripe_after_cancel(billing_outbox)', '7c65d1baa034eced5c2803761f21139c',
  $a$    perform public.zella_stripe_cancel_sync(s.business_id, public.zella_stripe_cancel_next_attempt(s));
  end if;
$a$, $b$    perform public.zella_stripe_cancel_sync(s.business_id, public.zella_stripe_cancel_next_attempt(s));
  elsif s.desired_cancel_at_period_end and public.zella_stripe_cancel_hold(s.id) is not null then
    perform public.zella_stripe_cancel_sync(s.business_id, public.zella_stripe_cancel_next_attempt(s));
  end if;
$b$);
-- the same, seen in Stripe's own event while the paid period is still ahead. Later, a cancelling Stripe has is the end a person
-- set: left alone, and the question is over
select pg_temp.zella_patch('public.zella_stripe_cancel_check(billing_events,jsonb)', 'fbfb923606af688cbaf3ff1582901a51',
  $a$    return 'applied';
  end if;
$a$, $b$    return 'applied';
  end if;
  if s.desired_cancel_at_period_end and (o ->> 'cancel_at_period_end')::boolean then
    if coalesce((public.zella_stripe_cancel_hold(s.id) ->> 'ahead')::boolean, false) then perform public.zella_stripe_cancel_sync(s.business_id, public.zella_stripe_cancel_next_attempt(s));
    else perform public.zella_resolve_platform_alerts('cancel_after_paid_renewal', s.business_id, null, 'Stripe has the cancelling'); end if;
  end if;
$b$);
-- a switch while the plan is cancelling: its schedule would take the cancelling off at Stripe
select pg_temp.zella_patch('public.zella_plan_change_begin(uuid,text,text,text,uuid)', '8af93a8b3195e5c4e5a018bd1e39d294',
  $a$then raise exception 'NO_ACTIVE_SUBSCRIPTION'; end if;
$a$, $b$then raise exception 'NO_ACTIVE_SUBSCRIPTION'; end if;
  if coalesce(s.desired_cancel_at_period_end, false) or coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false) then raise exception 'PLAN_CANCELLING'; end if;
$b$);
-- the "Continue my plan" link is signed for the end date it was sent with. When a payment moved that end, the same link still
-- works for the same cancellation (the recorded one, asked for at the same moment), and for no other
select pg_temp.zella_patch('public.zella_continue_plan_link(uuid,timestamptz,boolean,text)', 'd9bd68a917c02741e2084ef21ccb5b6f',
  $a$  if b.cancel_at <> p_cancel_at then return$a$,
  $b$  if b.cancel_at <> p_cancel_at and not exists (
       select 1 from audit_logs l join businesses x on x.id = l.business_id
        where l.business_id = b.id and l.action = 'billing.cancel_end_moved' and (l.old_data ->> 'cancel_at')::timestamptz = p_cancel_at
          and (l.new_data ->> 'cancel_requested_at')::timestamptz = x.cancel_requested_at) then return$b$);
drop function pg_temp.zella_patch(text, text, text[]);

-- ---------------------------------------------------------------------------------------------------------------
-- 4. rights: every new part is server only; the replaced functions keep theirs
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['zella_schedule_release_state(text[])', 'zella_schedule_released_already(billing_outbox)', 'zella_stripe_schedule_clear(uuid,uuid,boolean)', 'zella_stripe_cancel_resume(uuid)', 'zella_stripe_cancel_hold(uuid)',
    'zella_stripe_after_schedule_done(billing_outbox)', 'zella_stripe_after_renewal_release(billing_outbox)', 'zella_stripe_failed_schedule_done(billing_outbox)', 'zella_stripe_failed_renewal_release(billing_outbox)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- this file's versions, checked after they are made (a partial apply never commits)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_stripe_cancel_sync(uuid,integer)": "7101a686a9458f780ca39a21f76aea47",
    "public.zella_stripe_after_schedule_release(billing_outbox)": "954e293c18e387d02d63910c9ab0a00a",
    "public.zella_stripe_failed_schedule_release(billing_outbox)": "d48ce21e63abe4bfefd8ee4469fbdae2",
    "public.zella_stripe_failed_schedule(billing_outbox)": "1e3d063ff34bfacd84f099fb8c02f847",
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": "ad2e878111212bb6b6cb344d98aea900",
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": "f6274cecd9d0670b8fc3365f27dcbfe3",
    "public.zella_renewal_change_undo(uuid,text,text,uuid)": "154be01ffa69e3ee5263f051e8ce1670",
    "public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)": "0fba9bd8a94f0f0703e707a2b9d441f3",
    "public.zella_stripe_after_cancel(billing_outbox)": "5b99799750d4b3c27396c2670a57dbb3",
    "public.zella_stripe_cancel_check(billing_events,jsonb)": "4bf22a3f909ae2514a9969057d8fd1f4",
    "public.zella_continue_plan_link(uuid,timestamp with time zone,boolean,text)": "ebd819cadfc9a1ddb8e1b832702c3539",
    "public.zella_schedule_release_state(text[])": "557b86d60f05ca64d603303cf5cea194",
    "public.zella_schedule_released_already(billing_outbox)": "baf1e1fa0ab03b5074eaec9f0326855d",
    "public.zella_stripe_schedule_clear(uuid,uuid,boolean)": "628dbae74df35b9e4191b649c605b24e",
    "public.zella_stripe_cancel_resume(uuid)": "6fe83167a97c7e0495a7f1a5f86e58ad",
    "public.zella_stripe_cancel_hold(uuid)": "8c98db24d20613b33064d965ddf7ef7d",
    "public.zella_stripe_after_schedule_done(billing_outbox)": "16594ddea2583c0382d632ac1c9320c4",
    "public.zella_stripe_after_renewal_release(billing_outbox)": "3015778055b9939c891e7704dd8c9548",
    "public.zella_stripe_failed_schedule_done(billing_outbox)": "1f793f93a3cb8d437b2800beeff0a132",
    "public.zella_stripe_failed_renewal_release(billing_outbox)": "3c309da424a09c8004fd4d53d174f2a0"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: % (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
  end loop;
end $$;
commit;
