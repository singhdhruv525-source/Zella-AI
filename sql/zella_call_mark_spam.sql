-- Zella Voice: a person marks a call as spam, or as not spam, from the CRM's Calls page (23 Dec 2026). Rules NN-3, NN-6, SEC-11, DB-3,
-- COM-13, ARCHITECTURE REQ-MC-13, section 18.4b and section 27 (Spam lists and review queue: owner, Admin, manager).
-- The gap: spam incidents are only made by the automatic check. A call the check let through could get the outcome "Spam", but its
-- callback stayed open, so Zella Voice could still call the spammer back, and it was not in the review queue.
-- Purpose: one new function, zella_call_mark_spam(call, spam). Only an owner, Admin or manager of the call's own business; anyone else,
-- and a call that isn't there, gets the same NOT_ALLOWED. Every change is in audit_logs with who made it.
--   spam true:  the call's spam incident (the sender's own of that day; a hidden number gets its own) is confirmed through
--               zella_spam_review; the call's outcome is Spam (what it was before is kept); a wait for a person ends; this call's
--               open callbacks are canceled, and so are the automatic ones to the same number (repeat calls share one callback, kept on
--               the latest call); one a person added for another call stays. Nothing blocks the sender: that is a choice of its own
--               on Spam protection.
--   spam false: the incident is marked not spam the same way (an automatic restriction it made is lifted), and the call gets its outcome
--               from before back. No callback, text or call is started or reopened: a person decides that.
-- A call still under way is refused (CALL_IN_PROGRESS): its report comes later and could open a callback again. A call Zella Voice or the
-- team made is refused (NOT_INBOUND). Doing the same thing twice changes nothing.
-- Version guard (DB-3): the functions it relies on are the versions it was written for, and it is missing or this file's; otherwise
-- VERSION_MISMATCH and nothing changes. No table or existing function is changed. Read committed only, under the zella_schema_change
-- lock. Safe to run twice. Verify: tests/call_mark_spam/run.sh (isolated database only). Rollback:
-- sql/rollback/zella_call_mark_spam_rollback.sql. Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare v record; mine oid := to_regprocedure('public.zella_call_mark_spam(uuid,boolean)');
begin
  for v in select * from (values
      ('public.zella_has_role(uuid,text[])', '4a2a290e4a77fc32e648ced3eab8b20e'), ('public.zella_digits(text)', '6acee139ab7b068e36e2f84013d28651'),
      ('public.zella_spam_review(uuid,text,text,boolean)', '1cf7f0c8b75bb9201eef2b3ec91d81e1')) x(sig, want) loop
    if to_regprocedure(v.sig) is null or md5(pg_get_functiondef(to_regprocedure(v.sig))) <> v.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for', v.sig;
    end if;
  end loop;
  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_call_mark_spam') <> (case when mine is null then 0 else 1 end)
     or (mine is not null and md5(pg_get_functiondef(mine)) <> '8c6bf35f43104e9171d94a75b2ab648c') then
    raise exception 'VERSION_MISMATCH: another zella_call_mark_spam is there';
  end if;
end $$;

create or replace function public.zella_call_mark_spam(p_call_id uuid, p_spam boolean)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c public.calls; v_incident uuid; v_status text; v_sender text; v_closed integer := 0; v_before jsonb;
  v_reason constant jsonb := jsonb_build_array(jsonb_build_object('code', 'marked_by_team', 'label', 'Marked as spam by your team', 'points', 0));
begin
  if p_spam is null then raise exception 'BAD_INPUT'; end if;
  select * into c from public.calls where id = p_call_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  if c.direction is distinct from 'inbound' then raise exception 'NOT_INBOUND'; end if;

  -- the incident this call already has (the automatic check, or an earlier mark)
  select e.incident_id into v_incident from public.spam_incident_events e
   where e.source_table = 'calls' and e.source_id = c.id and e.business_id = c.business_id and e.kind in ('detected', 'occurrence') limit 1;

  if p_spam then
    if c.ended_at is null and c.status not in ('completed', 'missed', 'failed') then raise exception 'CALL_IN_PROGRESS'; end if;
    if v_incident is null then
      v_sender := coalesce(public.zella_digits(c.from_number), 'unknown');
      -- risk low: nobody is alerted about something a person has just decided
      insert into public.spam_incidents as i (business_id, channel, sender, sender_display, customer_id, risk_score, risk_level, reasons, action, dedupe_key,
                                              last_source_table, last_source_id, first_seen_at, last_seen_at)
      values (c.business_id, 'call', v_sender, left(c.from_number, 120), c.customer_id, 0, 'low', v_reason, 'flagged',
              'call:' || v_sender || ':' || case when v_sender = 'unknown' then c.id::text else to_char(c.created_at at time zone 'UTC', 'YYYY-MM-DD') end,
              'calls', c.id, c.created_at, c.created_at)
      on conflict (business_id, dedupe_key) do update set occurrences = i.occurrences + 1, last_seen_at = greatest(i.last_seen_at, excluded.last_seen_at),
        reasons = case when i.reasons @> '[{"code": "marked_by_team"}]' then i.reasons else i.reasons || excluded.reasons end,
        last_source_table = excluded.last_source_table, last_source_id = excluded.last_source_id, updated_at = now()
      returning i.id into v_incident;
      insert into public.spam_incident_events (incident_id, business_id, kind, actor, source_table, source_id, detail)
      values (v_incident, c.business_id, 'occurrence', auth.uid(), 'calls', c.id, jsonb_build_object('by', 'team', 'reasons', v_reason));
    end if;
    select status into v_status from public.spam_incidents where id = v_incident for update;
    if v_status <> 'confirmed_spam' then perform public.zella_spam_review(v_incident, 'confirmed_spam', 'Marked on the call', false); end if;

    -- REQ-MC-13: a spam call never starts outbound contact: its own callback, and the automatic missed call one that repeat calls from the
    -- number share (kept on the latest call), are canceled. What another customer on the same phone, or anybody, asked for stays (D-235)
    update public.callbacks set status = 'cancelled', outcome = 'marked_spam', locked_at = null, completed_at = now(), updated_at = now(),
           note = left(coalesce(note || ' ', '') || 'Canceled: the call was marked as spam.', 1000)
     where business_id = c.business_id and status not in ('completed', 'cancelled')
       and (call_id = c.id or (reason = 'missed_call' and created_by <> 'staff' and customer_id is not distinct from c.customer_id
                               and public.zella_digits(contact_number) = public.zella_digits(c.from_number)));
    get diagnostics v_closed = row_count;

    if c.outcome is not distinct from 'spam' and v_status = 'confirmed_spam' and v_closed = 0 then
      return jsonb_build_object('spam', true, 'changed', false, 'incident_id', v_incident, 'callbacks_canceled', 0);
    end if;
    update public.calls
       set outcome = 'spam', outcome_note = case when outcome = 'spam' then outcome_note end, outcome_at = now(),
           escalation_resolved_at = case when needs_human then coalesce(escalation_resolved_at, now()) else escalation_resolved_at end,
           escalation_resolved_by = case when needs_human and escalation_resolved_at is null then auth.uid() else escalation_resolved_by end,
           metadata = case when outcome is distinct from 'spam'
                           then coalesce(metadata, '{}'::jsonb) || jsonb_build_object('before_spam', jsonb_build_object('outcome', outcome, 'note', outcome_note))
                           else metadata end,
           updated_at = now()
     where id = c.id;
  else
    if v_incident is not null then
      select status into v_status from public.spam_incidents where id = v_incident for update;
      if v_status <> 'false_positive' then perform public.zella_spam_review(v_incident, 'false_positive', null, false); end if;
    end if;
    if c.outcome is distinct from 'spam' and coalesce(v_status, 'false_positive') = 'false_positive' then
      return jsonb_build_object('spam', false, 'changed', false, 'incident_id', v_incident, 'callbacks_canceled', 0);
    end if;
    if c.outcome = 'spam' then
      v_before := c.metadata -> 'before_spam';
      -- outcome_at stays set: a report that arrives twice is then still ignored, and can't open a callback
      update public.calls set outcome = v_before ->> 'outcome', outcome_note = v_before ->> 'note', outcome_at = now(), metadata = metadata - 'before_spam', updated_at = now()
       where id = c.id;
    end if;
  end if;

  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (c.business_id, auth.uid(), case when p_spam then 'call.marked_spam' else 'call.marked_not_spam' end, 'call', c.id,
          jsonb_build_object('outcome', c.outcome, 'needs_human', c.needs_human, 'escalation_resolved_at', c.escalation_resolved_at),
          jsonb_build_object('incident_id', v_incident, 'callbacks_canceled', v_closed));
  return jsonb_build_object('spam', p_spam, 'changed', true, 'incident_id', v_incident, 'callbacks_canceled', v_closed);
end $$;
comment on function public.zella_call_mark_spam(uuid, boolean) is
  'The CRM''s Mark as spam and Not spam on a call: confirms or clears its spam incident and cancels its open callbacks; never starts any contact (23 Dec 2026).';
revoke all on function public.zella_call_mark_spam(uuid, boolean) from public, anon;
grant execute on function public.zella_call_mark_spam(uuid, boolean) to authenticated, service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_call_mark_spam(uuid,boolean)'::regprocedure)) <> '8c6bf35f43104e9171d94a75b2ab648c' then
    raise exception 'VERSION_MISMATCH: zella_call_mark_spam came out different';
  end if;
end $$;
commit;
