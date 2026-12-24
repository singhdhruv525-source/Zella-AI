-- Zella Voice: no automatic contact with a caller the spam check flagged until a person says Not spam (23 Dec 2026). Rules COM-13, NN-3,
-- NN-6, SEC-11, DB-3, ARCHITECTURE REQ-MC-13 and section 18.4b. Owner, 23 Dec 2026: a call that looks like spam gets no automatic call back
-- until someone has checked it.
-- The gap: only a blocked or restricted call lost its callback. A call that was flagged or screened (medium risk, or high for one reason)
-- kept an automatic one, so Zella Voice called, and later texted, a number nobody had checked.
-- The rule, in one function (zella_spam_hold). It looks only at contact a call caused: a callback of a call, the automatic missed call
-- callback that repeat calls of one person from one number share, and the lead a phone call made (it carries no call). What another customer
-- on the same phone asked for, by form, text or call, is never held (D-235). Held as spam: a confirmed incident or a block. Held for review:
-- any other incident of those calls that no person has marked Not spam since. A person's latest Not spam clears what was seen before it; an
-- always allowed caller isn't held for review.
-- Where it holds:
--   made:    a callback is saved with its automatic calling off, and its note says why; the text after failed tries (callback_sms) and the
--            welcome, follow up and win back messages to a lead the call made are saved as skipped. The check runs after the call's own callback is made, so recording
--            the incident goes back over the open ones.
--   claimed: zella_claim_callbacks and the four message claims look again, and zella_call_attempt_begin does just before dialing.
-- The person is never lost: the callback stays open, on time and in To do, for the team. What the team makes keeps working: a callback a
-- person asked for is held only on a call that is confirmed or blocked spam, and even then only the automatic calling ends. Not spam starts nothing: the
-- held callback stays with the team, automatic calling off.
-- Version guard (DB-3): what it changes and relies on is the version it was written for, or this file's; otherwise VERSION_MISMATCH and
-- nothing changes. No table changes; one small index. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/spam_hold/run.sh (isolated database only). Rollback: sql/rollback/zella_spam_hold_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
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
declare v record; m text;
begin
  for v in select * from (values   -- what it relies on, unchanged by it
      ('zella_digits(text)', '6acee139ab7b068e36e2f84013d28651'),
      ('zella_spam_listed(uuid,text,text,text)', '2068e335666db07fc6043678b6dbfc56'),
      ('zella_spam_record(uuid,text,text,text,text,uuid,text,uuid,jsonb)', '864411ac6d1eef675e9f90c170e75d2c'),
      ('zella_spam_call_trg()', 'b958eba1d9660ad3096614cd46bc5b76'),
      ('zella_spam_review(uuid,text,text,boolean)', '1cf7f0c8b75bb9201eef2b3ec91d81e1'),
      ('zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)', '5f43e8e3122f1e88f58bd4f3d1d92bd4')) x(sig, want) loop
    if to_regprocedure('public.' || v.sig) is null or md5(pg_get_functiondef(to_regprocedure('public.' || v.sig))) <> v.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for', v.sig;
    end if;
  end loop;
  for v in select * from (values   -- the functions it changes: production's version, or this file's
      ('zella_claim_callbacks(integer)', '31f7d8005535f2fdec7291af6dd30fe1', '62c2fb60c1e90b7f3d907439d08cdbd4'),
      ('zella_claim_followup_calls(integer,text[])', '9b8bb557461beb30ee463b50401ec3eb', '18186c7ceb002ca1871ead47f75ce908'),
      ('zella_claim_followup_tasks(integer,text[])', 'aa59264a965848f97d0656ab5d5f89c0', '196b1ecbc3fcb52000b232cd05ffb0f0'),
      ('zella_claim_followup_texts_base(integer,text[])', 'af50f3300d7aa5589e275c3afa1b98b0', '4bed483f647989d630eab69df362ee34'),
      ('zella_claim_followup_emails_base(integer,text[])', '88602d450b9a6bb47ab0b3ec012e8b3c', 'd431b9568bbe7f1ef42f890da11fa3ae'),
      ('zella_call_attempt_begin(text,uuid,text,text)', '2a152bf414e3cb1b1a563420fff9ded7', '688ffa1752ed3cfdd2da4f40ec1ecb4c')) x(sig, old, new) loop
    m := md5(pg_get_functiondef(to_regprocedure('public.' || v.sig)));
    if m is null or m not in (v.old, v.new) then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', v.sig; end if;
  end loop;
  for v in select * from (values   -- its own: missing, or this file's
      ('zella_spam_hold(uuid,uuid,uuid,text,text,text)', '321004d3f700460445595124a46459de'),
      ('zella_task_spam_hold(uuid,text,uuid,uuid)', '9d11b71e4ef0acf85656203a08e26a3d'),
      ('zella_spam_hold_callback_trg()', 'c3a7bdcc4f9710ca737e1fede5398eff'),
      ('zella_spam_hold_event_trg()', 'c9c537d01fccd66cae4cbb594fcee9a5'),
      ('zella_spam_hold_task_trg()', 'f0fe2aff0d5712646189f0f33275dafe')) x(sig, want) loop
    if to_regprocedure('public.' || v.sig) is not null and md5(pg_get_functiondef(to_regprocedure('public.' || v.sig))) <> v.want then
      raise exception 'VERSION_MISMATCH: another % is there', v.sig;
    end if;
  end loop;
end $$;

create index if not exists spam_incidents_call_sender_idx on public.spam_incidents (business_id, sender) where channel = 'call';

create or replace function public.zella_spam_hold(p_business uuid, p_call uuid, p_customer uuid, p_number text, p_reason text, p_created_by text default null)
returns text
language plpgsql stable security definer set search_path = public as $$
declare
  v_number text := public.zella_digits(p_number); v_list text; v_spam boolean; v_review boolean;
  v_missed boolean := p_reason = 'missed_call' and p_created_by is distinct from 'staff'; v_lead boolean := false;
begin
  -- the lead a phone call made: its automatic callback and messages come from the call, though they carry no call
  if p_reason = 'new_lead' then
    v_lead := exists (select 1 from public.customers c where c.id = p_customer and c.business_id = p_business and c.source = 'phone_call');
  end if;
  -- anything else was asked for by somebody, perhaps another customer on the same phone: not this check's (D-235)
  if p_call is null and not v_missed and not v_lead then return null; end if;
  v_list := public.zella_spam_listed(p_business, 'call',
              coalesce((select k.from_number from public.calls k where k.id = p_call and k.business_id = p_business), p_number), null) ->> 'list';
  if v_list = 'block' then return 'spam'; end if;
  -- the incidents of this call, and of the same person's calls from this number; a person's latest Not spam clears what was seen before it
  with mine as (
    select i.status, greatest(i.last_seen_at, (select max(e.created_at) from public.spam_incident_events e where e.incident_id = i.id and e.kind = 'status')) as at,
           (select max(e.created_at) from public.spam_incident_events e where e.incident_id = i.id and e.kind = 'status' and e.to_status = 'false_positive') as cleared
      from public.spam_incidents i
     where i.business_id = p_business and i.channel = 'call'
       and (i.id in (select e.incident_id from public.spam_incident_events e
                      where e.source_table = 'calls' and e.source_id = p_call and e.business_id = p_business and e.kind in ('detected', 'occurrence'))
            or ((v_missed or v_lead) and i.sender = v_number
                and exists (select 1 from public.spam_incident_events e join public.calls k on k.id = e.source_id and k.business_id = p_business
                             where e.incident_id = i.id and e.source_table = 'calls' and e.kind in ('detected', 'occurrence')
                               -- the same customer; or a caller nobody knew, on either side of a call, or on the call a new lead is being made from
                               and (k.customer_id = p_customer or (v_missed and p_customer is null) or (v_lead and k.customer_id is null)))))),
  held as (select m.status from mine m where m.status <> 'false_positive' and m.at >= coalesce((select max(cleared) from mine), '-infinity'))
  select coalesce(bool_or(status = 'confirmed_spam'), false), coalesce(bool_or(status <> 'confirmed_spam'), false) into v_spam, v_review from held;
  if v_spam then return 'spam'; end if;
  -- the business always allows this caller, or a person on the team asked for this callback
  if v_list = 'allow' or p_created_by = 'staff' then return null; end if;
  return case when v_review then 'review' end;
end $$;

create or replace function public.zella_task_spam_hold(p_business uuid, p_kind text, p_customer uuid, p_callback uuid)
returns text
language plpgsql stable security definer set search_path = public as $$
begin
  -- only the messages a call can lead to; replies, bookings, reminders and quotes are asked for or made by the team
  if p_kind = 'callback_sms' then   -- the text after failed tries: as its callback
    return (select public.zella_spam_hold(b.business_id, b.call_id, b.customer_id, b.contact_number, b.reason, b.created_by)
              from public.callbacks b where b.id = p_callback and b.business_id = p_business);
  elsif p_kind in ('welcome_new_customer', 'no_response_follow_up', 'lead_follow_up', 'lead_final_follow_up', 'lead_reactivation') then   -- to a lead a phone call made
    return (select public.zella_spam_hold(p_business, null, c.id, c.phone, 'new_lead', 'system')
              from public.customers c where c.id = p_customer and c.business_id = p_business);
  end if;
  return null;
end $$;

create or replace function public.zella_spam_hold_callback_trg()
returns trigger
language plpgsql security definer set search_path = public as $$
declare v_why constant text := 'This caller was flagged as possible spam, so Zella Voice didn''t call back by itself. Your team decides.';
begin
  if public.zella_spam_hold(new.business_id, new.call_id, new.customer_id, new.contact_number, new.reason, new.created_by) is null then return new; end if;
  new.auto_call := false;
  if position(v_why in coalesce(new.note, '')) = 0 then new.note := left(coalesce(left(nullif(new.note, ''), 999 - length(v_why)) || ' ', '') || v_why, 1000); end if;
  return new;
end $$;

create or replace function public.zella_spam_hold_event_trg()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- the check runs after the call's own callback was made: writing the callback again lets its trigger end the automatic calling.
  -- One being claimed at this moment is skipped: the claim and the last check before dialing look again. Never in the way of the incident
  update public.callbacks c set updated_at = now()
   where c.id in (select b.id from public.callbacks b join public.spam_incidents i on i.id = new.incident_id
                   where b.business_id = new.business_id and b.auto_call and b.status not in ('completed', 'cancelled', 'in_progress')
                     and (b.call_id = new.source_id or (b.reason in ('missed_call', 'new_lead') and public.zella_digits(b.contact_number) = i.sender))
                     for update of b skip locked);
  return null;
exception when others then
  raise warning 'automatic callbacks not held for incident %: %', new.incident_id, sqlerrm;
  return null;
end $$;

create or replace function public.zella_spam_hold_task_trg()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.zella_task_spam_hold(new.business_id, new.kind, new.customer_id, new.entity_ref) is not null then
    new.status := 'skipped'; new.outcome := 'spam_review'; new.completed_at := now();
  end if;
  return new;
end $$;

comment on function public.zella_spam_hold(uuid,uuid,uuid,text,text,text) is
  'Is this automatic contact, caused by a call, held? spam (confirmed or blocked), review (flagged, no person said Not spam yet) or null. Server only (REQ-MC-13, COM-13; 23 Dec 2026).';
revoke all on function public.zella_spam_hold(uuid,uuid,uuid,text,text,text) from public, anon, authenticated, service_role;
comment on function public.zella_task_spam_hold(uuid,text,uuid,uuid) is
  'zella_spam_hold for an automatic message that a call or its lead can lead to. Server only (REQ-MC-13; 23 Dec 2026).';
revoke all on function public.zella_task_spam_hold(uuid,text,uuid,uuid) from public, anon, authenticated, service_role;
revoke all on function public.zella_spam_hold_callback_trg() from public, anon, authenticated, service_role;
revoke all on function public.zella_spam_hold_event_trg() from public, anon, authenticated, service_role;
revoke all on function public.zella_spam_hold_task_trg() from public, anon, authenticated, service_role;

drop trigger if exists zella_spam_hold on public.callbacks;
create trigger zella_spam_hold before insert or update on public.callbacks for each row
  when (new.auto_call and new.status not in ('completed', 'cancelled', 'in_progress')) execute function public.zella_spam_hold_callback_trg();
drop trigger if exists zella_spam_hold on public.spam_incident_events;
create trigger zella_spam_hold after insert on public.spam_incident_events for each row
  when (new.source_table = 'calls' and new.kind in ('detected', 'occurrence')) execute function public.zella_spam_hold_event_trg();
drop trigger if exists zella_spam_hold on public.followup_tasks;
create trigger zella_spam_hold before insert on public.followup_tasks for each row
  when (new.status = 'pending' and new.kind in ('callback_sms', 'welcome_new_customer', 'no_response_follow_up', 'lead_follow_up', 'lead_final_follow_up', 'lead_reactivation')) execute function public.zella_spam_hold_task_trg();

-- the claims and the last check before dialing: production's versions with the lines marked zella_spam_hold added
CREATE OR REPLACE FUNCTION public.zella_claim_callbacks(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_res jsonb := '[]'::jsonb; v_cb record; v_biz record; v_cust record; v_next timestamptz;
begin
  for v_cb in
    select c.* from public.callbacks c
     where c.status in ('scheduled', 'retry_scheduled', 'due') and c.due_at <= now() and c.auto_call
       and (c.locked_at is null or c.locked_at < now() - interval '15 minutes')
     order by case c.priority when 'urgent' then 0 when 'high' then 1 else 2 end, c.due_at
     limit greatest(1, least(coalesce(p_limit, 10), 50)) for update skip locked
  loop
    select b.id, b.name, public.zella_subject_time_zone(b.id) as tz, b.suspended_at, b.cancelled_at, coalesce(b.is_active, true) as is_active
      into v_biz from public.businesses b where b.id = v_cb.business_id;
    select c.first_name, c.last_name, (coalesce(c.do_not_contact, false) or not public.zella_can_contact(v_cb.business_id, c.id, 'call', 'transactional')) as dnc
      into v_cust from public.customers c where c.id = v_cb.customer_id; -- zella_callback_consent
    if v_cb.customer_id is null then   -- a caller not in the CRM: their latest call consent for this number
      v_cust.dnc := coalesce((select k.status = 'opted_out' from public.contact_consents k where k.business_id = v_cb.business_id and k.channel = 'call'
                                and k.phone_digits = public.zella_digits(v_cb.contact_number) and k.purpose = 'transactional' and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))
                                order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1), false);   -- zella_consent_tie_callbacks (D-247; #728, c): an opt-out wins a tie, a future-dated opt-in waits for its time
    end if;
    if v_biz.id is null or v_biz.suspended_at is not null or v_biz.cancelled_at is not null or not v_biz.is_active then
      update public.callbacks set status = 'needs_review', outcome = 'business_inactive', updated_at = now() where id = v_cb.id; continue;
    end if;
    if coalesce(v_cust.dnc, false) then
      update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', completed_at = now(), updated_at = now() where id = v_cb.id; continue;
    end if;
    if public.zella_message_only(v_cb.business_id) then   /* zella_live_switches: a person calls back (after do not call) */
      update public.callbacks set status = 'needs_review', outcome = 'message_only', updated_at = now() where id = v_cb.id; continue;
    end if;
    if public.zella_spam_hold(v_cb.business_id, v_cb.call_id, v_cb.customer_id, v_cb.contact_number, v_cb.reason, v_cb.created_by) is not null then   /* zella_spam_hold, REQ-MC-13: a person looks first */
      update public.callbacks set updated_at = now() where id = v_cb.id; continue;   -- its trigger ends the automatic calling and says why; it stays open for staff
    end if;
    v_next := /* zella_contact_window */ public.zella_contact_next('call', v_cb.business_id, v_cb.customer_id, now());
    if v_next is null then   /* AA26: hours never overlap the customer's: no automated call, one staff task */
      update public.callbacks set status = 'needs_review', outcome = 'no_allowed_time', auto_call = false, updated_at = now() where id = v_cb.id;
      perform public.zella_contact_no_time(v_cb.business_id, v_cb.customer_id, v_cb.id, 'callback'); continue;
    end if;
    if v_next > now() then
      update public.callbacks set due_at = v_next, updated_at = now() where id = v_cb.id; continue;
    end if;
    update public.callbacks set status = 'in_progress', attempts = attempts + 1, locked_at = now(), updated_at = now() where id = v_cb.id;
    v_res := v_res || jsonb_build_array(jsonb_build_object(
      'callback_id', v_cb.id, 'attempt', v_cb.attempts + 1, 'max_attempts', v_cb.max_attempts, 'reason', v_cb.reason,
      'contact_number', v_cb.contact_number, 'summary', v_cb.summary,
      'business', jsonb_build_object('id', v_biz.id, 'name', v_biz.name, 'timezone', v_biz.tz),
      'customer', jsonb_build_object('id', v_cb.customer_id, 'first_name', v_cust.first_name, 'last_name', v_cust.last_name,
        'timezone', (select x.timezone from public.customers x where x.id = v_cb.customer_id and x.business_id = v_cb.business_id))));
  end loop;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_claim_followup_calls(p_limit integer DEFAULT 10, p_kinds text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_res jsonb := '[]'::jsonb; v_cfg jsonb;
  v_task record; v_biz record; v_cust record; v_appt record; v_next timestamptz; v_purpose text; v_ws time; v_we time;
begin
  for v_task in
    select t.* from public.followup_tasks t
     where t.status = 'pending' and t.channel = 'call' and t.due_at <= now() and (p_kinds is null or t.kind = any (p_kinds))
     order by t.due_at limit greatest(1, least(coalesce(p_limit, 10), 50)) for update skip locked
  loop
    select b.id, b.name, public.zella_subject_time_zone(b.id) as timezone, b.is_active, b.suspended_at, b.cancelled_at
      into v_biz from public.businesses b where b.id = v_task.business_id;
    select c.id, c.first_name, c.last_name, c.phone, c.email, c.timezone into v_cust from public.customers c where c.id = v_task.customer_id;
    v_purpose := case when v_task.kind = 'lead_reactivation' then 'marketing' else 'transactional' end;

    if v_biz.id is null or v_biz.suspended_at is not null or v_biz.cancelled_at is not null or not coalesce(v_biz.is_active, true) then
      update public.followup_tasks set status = 'skipped', outcome = 'business_inactive', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if public.zella_message_only(v_task.business_id) then   /* zella_live_switches */
      update public.followup_tasks set status = 'skipped', outcome = 'message_only', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if v_cust.id is null or not public.zella_can_contact(v_task.business_id, v_task.customer_id, 'call', v_purpose) or nullif(trim(coalesce(v_cust.phone, '')), '') is null then
      if v_cust.id is not null and nullif(trim(coalesce(v_cust.phone, '')), '') is not null and public.zella_can_contact(v_task.business_id, v_task.customer_id, 'sms', v_purpose) then
        update public.followup_tasks set channel = 'sms', updated_at = now() where id = v_task.id;
      elsif v_cust.id is not null and public.zella_valid_email(v_cust.email) and public.zella_can_contact(v_task.business_id, v_task.customer_id, 'email', v_purpose) then
        update public.followup_tasks set channel = 'email', updated_at = now() where id = v_task.id;
      else
        update public.followup_tasks set status = 'skipped', outcome = 'do_not_contact', completed_at = now(), updated_at = now() where id = v_task.id;
      end if;
      continue;
    end if;
    if public.zella_task_spam_hold(v_task.business_id, v_task.kind, v_task.customer_id, v_task.entity_ref) is not null then   /* zella_spam_hold, REQ-MC-13 */
      update public.followup_tasks set status = 'skipped', outcome = 'spam_review', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    v_ws := null; v_we := null;
    if v_task.kind = 'no_show_follow_up' then   -- the automation's own window (default 09:00-19:00), on top of the hours
      select coalesce((a.trigger_config ->> 'window_start')::time, '09:00'), coalesce((a.trigger_config ->> 'window_end')::time, '19:00') into v_ws, v_we
        from public.automations a where a.business_id = v_task.business_id and a.trigger_type = 'no_show_follow_up' order by (a.status = 'active') desc limit 1;
    end if;
    v_next := /* zella_contact_window */ public.zella_contact_next('call', v_task.business_id, v_task.customer_id, now(), null, v_ws, v_we);
    if v_next is null then   /* AA26: hours never overlap the customer's: skipped, one staff task */
      update public.followup_tasks set status = 'skipped', outcome = 'no_allowed_time', completed_at = now(), updated_at = now() where id = v_task.id;
      perform public.zella_contact_no_time(v_task.business_id, v_task.customer_id, v_task.id, replace(v_task.kind, '_', ' ')); continue;
    end if;
    if v_next > now() then
      update public.followup_tasks set due_at = v_next, updated_at = now() where id = v_task.id;
      continue;
    end if;

    /* zella_dedicated_receptionist_outbound: the task's own business's config (D-276 §5.4); held while its assistant isn't ready */
    v_cfg := public.zella_call_config(v_task.business_id, (select c.to_number from public.calls c where c.id = v_task.call_id and c.business_id = v_task.business_id));
    if v_cfg ->> 'hold' is not null then
      update public.followup_tasks set due_at = now() + interval '15 minutes', outcome_notes = v_cfg ->> 'hold', updated_at = now() where id = v_task.id;
      continue;
    end if;
    select a.id, a.title, a.start_time into v_appt from public.appointments a where a.id = v_task.appointment_id;
    update public.followup_tasks set status = 'in_progress', attempts = attempts + 1, claimed_at = now(), updated_at = now() where id = v_task.id;

    v_res := v_res || jsonb_build_array(jsonb_build_object(
      'source', 'task', 'id', v_task.id, 'task_id', v_task.id, 'kind', v_task.kind, 'attempt', v_task.attempts + 1, 'max_attempts', v_task.max_attempts,
      'business', jsonb_build_object('id', v_biz.id, 'name', v_biz.name, 'timezone', v_biz.timezone),
      'customer', jsonb_build_object('id', v_cust.id, 'first_name', v_cust.first_name, 'last_name', v_cust.last_name, 'phone', v_cust.phone, 'timezone', v_cust.timezone),
      'appointment', case when v_appt.id is null then null else jsonb_build_object('id', v_appt.id, 'title', v_appt.title, 'start_time', v_appt.start_time) end) || v_cfg);
  end loop;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_claim_followup_tasks(p_limit integer DEFAULT 10, p_kinds text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_result jsonb := '[]'::jsonb;
  v_task record;
  v_biz record;
  v_cust record;
  v_appt record;
  v_next timestamptz;
  v_ws time; v_we time;
begin
  for v_task in
    select t.* from public.followup_tasks t
     where t.status = 'pending' and t.due_at <= now()
       and (p_kinds is null or t.kind = any (p_kinds))
     order by t.due_at
     limit greatest(1, least(coalesce(p_limit, 10), 50))
     for update skip locked
  loop
    select b.id, b.name, public.zella_subject_time_zone(b.id) as timezone,
           b.is_active, b.suspended_at, b.cancelled_at
      into v_biz from public.businesses b where b.id = v_task.business_id;
    select c.id, c.first_name, c.last_name, c.phone, c.email, coalesce(c.do_not_contact, false) as do_not_contact
      into v_cust from public.customers c where c.id = v_task.customer_id;

    if v_biz.id is null or v_biz.suspended_at is not null or v_biz.cancelled_at is not null or not coalesce(v_biz.is_active, true) then
      update public.followup_tasks set status = 'skipped', outcome = 'business_inactive', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if v_cust.id is null or v_cust.do_not_contact or nullif(trim(coalesce(v_cust.phone, '')), '') is null then
      update public.followup_tasks set status = 'skipped', outcome = 'do_not_contact', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;

    if public.zella_task_spam_hold(v_task.business_id, v_task.kind, v_task.customer_id, v_task.entity_ref) is not null then   /* zella_spam_hold, REQ-MC-13 */
      update public.followup_tasks set status = 'skipped', outcome = 'spam_review', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    -- Outside the calling window: try again when it opens.
    v_ws := null; v_we := null;
    if v_task.kind = 'no_show_follow_up' then   -- the automation's own window (default 09:00-19:00), on top of the hours
      select coalesce((a.trigger_config ->> 'window_start')::time, '09:00'), coalesce((a.trigger_config ->> 'window_end')::time, '19:00') into v_ws, v_we
        from public.automations a where a.business_id = v_task.business_id and a.trigger_type = 'no_show_follow_up' order by (a.status = 'active') desc limit 1;
    end if;
    v_next := /* zella_contact_window */ public.zella_contact_next(public.zella_contact_class(v_task.channel, v_task.kind), v_task.business_id, v_task.customer_id, now(), null, v_ws, v_we);
    if v_next is null then   /* AA26: hours never overlap the customer's: skipped, one staff task */
      update public.followup_tasks set status = 'skipped', outcome = 'no_allowed_time', completed_at = now(), updated_at = now() where id = v_task.id;
      perform public.zella_contact_no_time(v_task.business_id, v_task.customer_id, v_task.id, replace(v_task.kind, '_', ' ')); continue;
    end if;
    if v_next > now() then
      update public.followup_tasks set due_at = v_next, updated_at = now() where id = v_task.id;
      continue;
    end if;

    select a.id, a.title, a.start_time, a.end_time, a.staff_id into v_appt
      from public.appointments a where a.id = v_task.appointment_id;

    update public.followup_tasks
       set status = 'in_progress', attempts = attempts + 1, claimed_at = now(), updated_at = now()
     where id = v_task.id;

    v_result := v_result || jsonb_build_array(jsonb_build_object(
      'task_id', v_task.id,
      'kind', v_task.kind,
      'channel', v_task.channel,
      'attempt', v_task.attempts + 1,
      'max_attempts', v_task.max_attempts,
      'business', jsonb_build_object('id', v_biz.id, 'name', v_biz.name, 'timezone', v_biz.timezone),
      'customer', jsonb_build_object(
        'id', v_cust.id, 'first_name', v_cust.first_name, 'last_name', v_cust.last_name,
        'phone', v_cust.phone, 'email', v_cust.email),
      'appointment', case when v_appt.id is null then null else jsonb_build_object(
        'id', v_appt.id, 'title', v_appt.title, 'start_time', v_appt.start_time,
        'end_time', v_appt.end_time, 'staff_id', v_appt.staff_id) end
    ));
  end loop;
  return v_result;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.zella_claim_followup_texts_base(p_limit integer DEFAULT 10, p_kinds text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_result jsonb := '[]'::jsonb;
  v_task record; v_biz record; v_cust record; v_appt record; v_next timestamptz; v_reply boolean; v_offer record; v_exp timestamptz;
  v_ws time; v_we time; v_now timestamptz;
begin
  for v_task in
    select t.* from public.followup_tasks t
     where t.status = 'pending' and t.channel = 'sms' and t.due_at <= now()
       and (p_kinds is null or t.kind = any (p_kinds))
     order by t.due_at limit greatest(1, least(coalesce(p_limit, 10), 50)) for update skip locked
  loop
    select e.id, e.title, e.status, e.offered_start, e.offered_end, e.offer_expires_at into v_offer from public.waitlist_entries e where false;
    v_now := now();   -- a waitlist offer moves this to the moment after its lock
    v_reply := v_task.kind like 'reply\_%' or v_task.kind = 'waitlist_offer';
    select b.id, b.name, public.zella_subject_time_zone(b.id) as timezone, b.is_active, b.suspended_at, b.cancelled_at
      into v_biz from public.businesses b where b.id = v_task.business_id;
    select c.id, c.first_name, c.last_name, c.phone, c.email, coalesce(c.do_not_contact, false) as do_not_contact,
           coalesce(c.do_not_email, false) as do_not_email, coalesce(c.do_not_sms, false) as do_not_sms
      into v_cust from public.customers c where c.id = v_task.customer_id;

    if v_biz.id is null or v_biz.suspended_at is not null or v_biz.cancelled_at is not null or not coalesce(v_biz.is_active, true) then
      update public.followup_tasks set status = 'skipped', outcome = 'business_inactive', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if v_cust.id is null or v_cust.do_not_contact then
      update public.followup_tasks set status = 'skipped', outcome = 'do_not_contact', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if nullif(trim(coalesce(v_cust.phone, '')), '') is null or v_cust.do_not_sms then
      if not v_reply and public.zella_valid_email(v_cust.email) and not v_cust.do_not_email then
        update public.followup_tasks set channel = 'email', updated_at = now() where id = v_task.id;
      else
        update public.followup_tasks set status = 'skipped', outcome = 'do_not_contact', completed_at = now(), updated_at = now() where id = v_task.id;
      end if;
      continue;
    end if;
    if public.zella_task_spam_hold(v_task.business_id, v_task.kind, v_task.customer_id, v_task.entity_ref) is not null then   /* zella_spam_hold, REQ-MC-13 */
      update public.followup_tasks set status = 'skipped', outcome = 'spam_review', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if v_task.kind = 'waitlist_offer' then   -- this business's open offer, locked so an answer or expiry can't change it under us (TEN-3)
      select e.id, e.title, e.status, e.offered_start, e.offered_end, e.offer_expires_at into v_offer
        from public.waitlist_entries e where e.id = v_task.entity_ref and e.business_id = v_task.business_id for update;
      v_now := clock_timestamp();   -- the lock may have been waited for: the slot's start is checked on the clock as it is now
      if v_offer.id is null or v_offer.status <> 'offered' or v_offer.offered_start <= v_now then   -- gone, answered, or the slot has started
        update public.followup_tasks set status = 'skipped', outcome = 'offer_no_longer_open', completed_at = now(), updated_at = now() where id = v_task.id;
        continue;
      end if;
    end if;
    /* zella_contact_window: each kind keeps its window on the business's clock, the customer's night check on top
       (AA20, AA21, COM-3); a waitlist offer for a slot within 24 hours goes at once, 07:00-21:00 in the customer's
       zone or else the business's; replies go at once; the no-show
       follow-up keeps its automation's own window */
    v_ws := null; v_we := null;
    if v_task.kind = 'no_show_follow_up' then
      select (a.trigger_config ->> 'window_start')::time, (a.trigger_config ->> 'window_end')::time into v_ws, v_we
        from public.automations a where a.business_id = v_task.business_id and a.trigger_type = 'no_show_follow_up' order by (a.status = 'active') desc limit 1;
    end if;
    v_next := public.zella_contact_next(
      case when v_task.kind = 'waitlist_offer' then case when v_offer.offered_start <= v_now + interval '24 hours' then 'offer' else 'service' end
           else public.zella_contact_class('sms', v_task.kind) end,
      v_task.business_id, v_task.customer_id, v_now, null, v_ws, v_we);
    if v_next is null then   /* AA26: hours never overlap the customer's: skipped, one staff task */
      update public.followup_tasks set status = 'skipped', outcome = 'no_allowed_time', completed_at = now(), updated_at = now() where id = v_task.id;
      perform public.zella_contact_no_time(v_task.business_id, v_task.customer_id, v_task.id, replace(v_task.kind, '_', ' ')); continue;
    end if;
    if v_next > v_now then
      if v_task.kind = 'waitlist_offer' and v_next >= v_offer.offered_start then   -- it could only go once the slot has started
        update public.followup_tasks set status = 'skipped', outcome = 'offer_no_longer_open', completed_at = now(), updated_at = now() where id = v_task.id;
        continue;
      end if;
      update public.followup_tasks set due_at = v_next, updated_at = now() where id = v_task.id;
      if v_task.kind = 'waitlist_offer' then   -- the time to answer moves with the text: the offer never expires unsent
        update public.waitlist_entries set offer_expires_at = offer_expires_at + (v_next - v_task.due_at)
         where id = v_task.entity_ref and business_id = v_task.business_id and status = 'offered' and v_next > v_task.due_at;
      end if;
      continue;
    end if;

    if v_task.kind = 'waitlist_offer' then
      if v_offer.offer_expires_at < v_now then
        update public.followup_tasks set status = 'skipped', outcome = 'offer_no_longer_open', completed_at = now(), updated_at = now() where id = v_task.id;
        continue;
      end if;
      -- zella_contact_window: the time to answer starts now, when the offer is sent, and ends by the slot's start
      update public.waitlist_entries set offer_expires_at = least(offered_start, v_now + greatest(offer_expires_at - v_task.due_at, interval '0'))
       where id = v_task.entity_ref and business_id = v_task.business_id returning offer_expires_at into v_exp;
    end if;

    select a.id, a.title, a.start_time, a.end_time, a.staff_id into v_appt from public.appointments a where a.id = v_task.appointment_id;
    update public.followup_tasks set status = 'in_progress', attempts = attempts + 1, claimed_at = now(), updated_at = now() where id = v_task.id;

    v_result := v_result || jsonb_build_array(jsonb_build_object(
      'task_id', v_task.id, 'kind', v_task.kind, 'channel', v_task.channel, 'entity_ref', v_task.entity_ref,
      'callback_reason', (select cb.reason from public.callbacks cb where cb.id = v_task.entity_ref and cb.business_id = v_task.business_id),
      'attempt', v_task.attempts + 1, 'max_attempts', v_task.max_attempts,
      'offer', case when v_task.kind = 'waitlist_offer' then jsonb_build_object('title', v_offer.title, 'start', v_offer.offered_start, 'end', v_offer.offered_end,
                      'expires_at', coalesce(v_exp, v_offer.offer_expires_at), 'line', public.zella_waitlist_offer_line(v_task.entity_ref)) end,
      'business', jsonb_build_object('id', v_biz.id, 'name', v_biz.name, 'timezone', v_biz.timezone),
      'customer', jsonb_build_object('id', v_cust.id, 'first_name', v_cust.first_name, 'last_name', v_cust.last_name, 'phone', v_cust.phone, 'email', v_cust.email,
        'timezone', (select x.timezone from public.customers x where x.id = v_cust.id)),
      'appointment', case when v_appt.id is null then null else jsonb_build_object(
        'id', v_appt.id, 'title', v_appt.title, 'start_time', v_appt.start_time, 'end_time', v_appt.end_time, 'staff_id', v_appt.staff_id) end));
  end loop;
  return v_result;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_claim_followup_emails_base(p_limit integer DEFAULT 10, p_kinds text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_result jsonb := '[]'::jsonb; v_task record; v_biz record; v_cust record; v_appt record; v_next timestamptz; v_ws time; v_we time;
begin
  for v_task in
    select t.* from public.followup_tasks t
     where t.status = 'pending' and t.channel = 'email' and t.due_at <= now()
       and (p_kinds is null or t.kind = any (p_kinds))
     order by t.due_at limit greatest(1, least(coalesce(p_limit, 10), 50)) for update skip locked
  loop
    select b.id, b.name, public.zella_subject_time_zone(b.id) as timezone, b.is_active, b.suspended_at, b.cancelled_at
      into v_biz from public.businesses b where b.id = v_task.business_id;
    select c.id, c.first_name, c.last_name, c.phone, c.email, coalesce(c.do_not_contact, false) as do_not_contact,
           coalesce(c.do_not_email, false) as do_not_email, coalesce(c.do_not_sms, false) as do_not_sms
      into v_cust from public.customers c where c.id = v_task.customer_id;

    if v_biz.id is null or v_biz.suspended_at is not null or v_biz.cancelled_at is not null or not coalesce(v_biz.is_active, true) then
      update public.followup_tasks set status = 'skipped', outcome = 'business_inactive', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if v_cust.id is null or v_cust.do_not_contact then
      update public.followup_tasks set status = 'skipped', outcome = 'do_not_contact', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if v_cust.do_not_email or not public.zella_valid_email(v_cust.email) then
      if public.zella_digits(v_cust.phone) is not null and not v_cust.do_not_sms then
        update public.followup_tasks set channel = 'sms', updated_at = now() where id = v_task.id;   -- the text claim takes it from here
      else
        update public.followup_tasks set status = 'skipped', outcome = 'do_not_contact', completed_at = now(), updated_at = now() where id = v_task.id;
      end if;
      continue;
    end if;
    if public.zella_task_spam_hold(v_task.business_id, v_task.kind, v_task.customer_id, v_task.entity_ref) is not null then   /* zella_spam_hold, REQ-MC-13 */
      update public.followup_tasks set status = 'skipped', outcome = 'spam_review', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    /* zella_contact_window: the same window as texts (COM-3, AA20, AA21); before this, emails went at any hour. The
       no-show follow-up keeps its automation's own window */
    v_ws := null; v_we := null;
    if v_task.kind = 'no_show_follow_up' then
      select (a.trigger_config ->> 'window_start')::time, (a.trigger_config ->> 'window_end')::time into v_ws, v_we
        from public.automations a where a.business_id = v_task.business_id and a.trigger_type = 'no_show_follow_up' order by (a.status = 'active') desc limit 1;
    end if;
    v_next := public.zella_contact_next(public.zella_contact_class('email', v_task.kind), v_task.business_id, v_task.customer_id, now(), null, v_ws, v_we);
    if v_next is null then   /* AA26: hours never overlap the customer's: skipped, one staff task */
      update public.followup_tasks set status = 'skipped', outcome = 'no_allowed_time', completed_at = now(), updated_at = now() where id = v_task.id;
      perform public.zella_contact_no_time(v_task.business_id, v_task.customer_id, v_task.id, replace(v_task.kind, '_', ' ')); continue;
    end if;
    if v_next > now() then
      update public.followup_tasks set due_at = v_next, updated_at = now() where id = v_task.id;
      continue;
    end if;

    select a.id, a.title, a.start_time, a.end_time, a.staff_id into v_appt from public.appointments a where a.id = v_task.appointment_id;
    update public.followup_tasks set status = 'in_progress', attempts = attempts + 1, claimed_at = now(), updated_at = now() where id = v_task.id;

    v_result := v_result || jsonb_build_array(jsonb_build_object(
      'task_id', v_task.id, 'kind', v_task.kind, 'channel', v_task.channel, 'entity_ref', v_task.entity_ref,
      'callback_reason', (select cb.reason from public.callbacks cb where cb.id = v_task.entity_ref and cb.business_id = v_task.business_id),
      'attempt', v_task.attempts + 1, 'max_attempts', v_task.max_attempts,
      'business', jsonb_build_object('id', v_biz.id, 'name', v_biz.name, 'timezone', v_biz.timezone),
      'customer', jsonb_build_object('id', v_cust.id, 'first_name', v_cust.first_name, 'last_name', v_cust.last_name, 'phone', v_cust.phone, 'email', v_cust.email,
        'timezone', (select x.timezone from public.customers x where x.id = v_cust.id)),
      'appointment', case when v_appt.id is null then null else jsonb_build_object(
        'id', v_appt.id, 'title', v_appt.title, 'start_time', v_appt.start_time, 'end_time', v_appt.end_time, 'staff_id', v_appt.staff_id) end));
  end loop;
  return v_result;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_call_attempt_begin(p_source text, p_id uuid, p_assistant_id text, p_phone_number_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_hold text; v_biz uuid; v_status text; v_claimed timestamptz; v_id uuid; v_out text; r record;
begin
  /* zella_opt_out_at_send: the last check before the call, under the lock an opt-out takes, before the item is locked */
  if p_source = 'task' then select business_id, customer_id, public.zella_item_purpose(kind) as purpose, null::text as number into r from public.followup_tasks where id = p_id;
  else select business_id, customer_id, 'transactional'::text as purpose, contact_number as number into r from public.callbacks where id = p_id; end if;
  if r.business_id is not null then v_out := public.zella_send_refused(r.business_id, r.customer_id, 'call', r.purpose, '{}', r.number); end if;
  if p_source = 'task' then
    select business_id, status, claimed_at into v_biz, v_status, v_claimed from public.followup_tasks where id = p_id and channel = 'call' for update;
  elsif p_source = 'callback' then
    select business_id, status, locked_at into v_biz, v_status, v_claimed from public.callbacks where id = p_id for update;
  else raise exception 'BAD_SOURCE'; end if;
  if v_biz is null then raise exception 'NOT_FOUND'; end if;
  if v_status <> 'in_progress' then return jsonb_build_object('ok', false, 'why', 'not_in_progress'); end if;
  -- parked (no claim time): an attempt of it is still open, so no second call
  if v_claimed is null then return jsonb_build_object('ok', false, 'why', 'earlier_attempt_open'); end if;
  if v_out is not null then
    if p_source = 'task' then update public.followup_tasks set status = 'cancelled', outcome = v_out, completed_at = now(), updated_at = now() where id = p_id;
    else update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', auto_call = false, locked_at = null, completed_at = now(), updated_at = now() where id = p_id; end if;
    return jsonb_build_object('ok', false, 'why', v_out);
  end if;
  /* zella_spam_hold, REQ-MC-13: flagged since it was claimed. No call; a callback goes back to staff, without the attempt */
  if p_source = 'task' then
    select public.zella_task_spam_hold(f.business_id, f.kind, f.customer_id, f.entity_ref) into v_hold from public.followup_tasks f where f.id = p_id;
    if v_hold is not null then update public.followup_tasks set status = 'skipped', outcome = 'spam_review', completed_at = now(), updated_at = now() where id = p_id; end if;
  else
    select public.zella_spam_hold(c.business_id, c.call_id, c.customer_id, c.contact_number, c.reason, c.created_by) into v_hold from public.callbacks c where c.id = p_id;
    if v_hold is not null then update public.callbacks set status = 'scheduled', attempts = greatest(0, attempts - 1), locked_at = null, updated_at = now() where id = p_id; end if;
  end if;
  if v_hold is not null then return jsonb_build_object('ok', false, 'why', 'spam_review'); end if;
  -- claimed afresh, which only happens once the item was settled: an attempt left open from before is over
  update public.outbound_call_attempts set status = 'finished', finished_at = now()
   where source = p_source and source_id = p_id and status in ('placing', 'placed', 'unknown');
  insert into public.outbound_call_attempts (business_id, source, source_id, assistant_id, phone_number_id)
  values (v_biz, p_source, p_id, left(p_assistant_id, 100), left(p_phone_number_id, 100)) returning id into v_id;
  /* undone while this waited for the rollback's lock: refused, nothing recorded without its way out */
  if to_regprocedure('public.zella_call_attempt_result(uuid,text,text,text)') is null then raise exception 'NOT_AVAILABLE: zella_send_unknown was rolled back'; end if;
  -- parked: in progress, and no sweep puts it back (they go by these times)
  if p_source = 'task' then update public.followup_tasks set claimed_at = null, updated_at = now() where id = p_id;
  else update public.callbacks set locked_at = null, updated_at = now() where id = p_id; end if;
  return jsonb_build_object('ok', true, 'attempt_id', v_id);
end $function$
;

do $$
declare v record;
begin
  for v in select * from (values
      ('zella_claim_callbacks(integer)', '62c2fb60c1e90b7f3d907439d08cdbd4'),
      ('zella_claim_followup_calls(integer,text[])', '18186c7ceb002ca1871ead47f75ce908'),
      ('zella_claim_followup_tasks(integer,text[])', '196b1ecbc3fcb52000b232cd05ffb0f0'),
      ('zella_claim_followup_texts_base(integer,text[])', '4bed483f647989d630eab69df362ee34'),
      ('zella_claim_followup_emails_base(integer,text[])', 'd431b9568bbe7f1ef42f890da11fa3ae'),
      ('zella_call_attempt_begin(text,uuid,text,text)', '688ffa1752ed3cfdd2da4f40ec1ecb4c'),
      ('zella_spam_hold(uuid,uuid,uuid,text,text,text)', '321004d3f700460445595124a46459de'),
      ('zella_task_spam_hold(uuid,text,uuid,uuid)', '9d11b71e4ef0acf85656203a08e26a3d'),
      ('zella_spam_hold_callback_trg()', 'c3a7bdcc4f9710ca737e1fede5398eff'),
      ('zella_spam_hold_event_trg()', 'c9c537d01fccd66cae4cbb594fcee9a5'),
      ('zella_spam_hold_task_trg()', 'f0fe2aff0d5712646189f0f33275dafe')) x(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure('public.' || v.sig))) <> v.want then raise exception 'VERSION_MISMATCH: % came out different', v.sig; end if;
  end loop;
end $$;
commit;
