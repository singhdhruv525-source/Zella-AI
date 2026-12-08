-- Zella Voice: every message and call to a customer keeps its window on the business's own clock, with the customer's
-- night check on top (owner decisions AA20, AA21, AA22, 2 Dec 2026; COM-3 and DB-10 as worded in PR #178; COM-14,
-- COM-15, AUT-4, ARC-5, ARC-7). Fixes rows 4, 6, 7, 9 to 21, 48 and 49 of the time zone audit of 2 Dec 2026.
-- Before this file every callback, lead call, follow-up and offer used one 09:00-19:00 window in the business's zone
-- (zella_next_call_time), never the customer's zone; the follow-up email claim had no window at all; marketing texts
-- refused outside 08:00-21:00 were skipped (dropped); a waitlist offer made after 19:00 waited for 09:00 and expired
-- unsent; reminders were checked on the customer's clock only.
--
--   zella_subject_time_zone(p_business, p_location default null): THE one time zone lookup (ARC-7). The business's
--     zone, or America/New_York when it has none or Postgres doesn't know it. p_location is accepted and ignored on
--     this branch: the locations branch replaces the body at merge (docs/ARCHITECTURE.md, "Time zones").
--   zella_contact_class(p_channel, p_kind): which COM-3 window a contact keeps: call (every call), call_followup
--     (texts after a call attempt: callback_sms, no_response_follow_up, lead_follow_up, lead_final_follow_up),
--     marketing (lead_reactivation, cross_sell), prompt (cancellation and reschedule confirmations), immediate
--     (reply_*), service (everything else).
--   zella_contact_window(p_class, p_business, p_customer, p_at, p_location, p_start, p_end): the earliest moment at or
--     after p_at inside the class's window on the business's clock (calls: opening hours, or 08:00-21:00 for a
--     business open 24/7, closure days skipped, or with no hours set; reminders 07:00-21:00; service and marketing
--     09:00-19:00, or the part of an automation's own window inside it; prompt: at once) and, when the customer's own zone is known, inside 07:00-21:00
--     there (calls: 08:00-21:00 in the called person's zone, the customer's else the business's: US calling-time
--     rules, counsel confirms scope). It only moves later. zella_contact_next is the same but returns null when the
--     business's hours never overlap the customer's 07:00-21:00, or the business has no open time in the next 60 days
--     (full-day closures); zella_contact_window then returns p_at, which is NOT an allowed time (only the claims,
--     with zella_contact_next, decide): the claims then end the item as skipped (callbacks:
--     needs_review) with the reason 'no_allowed_time' and one staff task, zella_contact_no_time (AA26, AUT-4).
--     Replies to the customer's own message and confirmations of a booking they just made go at once, any hour (AA25).
--   zella_reminder_plan: dropped and created again (same owner and grants) with one more column, skipped: a reminder time is now inside
--     07:00-21:00 on the business's clock AND the recipient's (moved earlier until both hold); one that can't land
--     before the visit comes back with skipped = 'no_time_before_visit' (AA22).
-- Replaced (each must be exactly the version below or this file's, else VERSION_MISMATCH and nothing changes, DB-3);
-- the only changes are the window, the time zone lookup and, where noted, the customer's zone in the payload:
--   zella_next_call_time            STABLE instead of IMMUTABLE (it reads the time zone database; audit row 51)
--   zella_claim_callbacks, zella_claim_followup_calls, zella_claim_followup_tasks, zella_claim_followup_texts_base,
--   zella_claim_reminders           the final check before handing work to n8n now uses zella_contact_window; the
--                                   payload's customer carries its timezone (null when unknown) so n8n can name the
--                                   business's zone in times it writes (audit row 37); business.timezone is
--                                   zella_subject_time_zone. Work is moved whenever its allowed time is later than
--                                   now, even by seconds (never handed over before its window opens). The no-show
--                                   follow-up keeps its automation's window_start/window_end (calls, texts and emails).
--                                   A late reminder that can't wait for its window before the visit is skipped
--                                   'no_time_before_visit' (AA22; was 'outside_contact_hours')
--   zella_claim_followup_texts_base also: a waitlist offer for a slot within 24 hours goes at once (class 'offer': the
--                                   night check on top, in the business's zone when the customer's is unknown, owner
--                                   decision 3 Dec 2026; checked at the moment after the offer's lock), a later one in 09:00-19:00; its time to answer starts when it is sent (moved
--                                   with the text, restarted at hand-over, never past the slot's start), so it no
--                                   longer expires unsent (row 13); an offer whose slot has started, or whose text
--                                   could only go once it has, is skipped 'offer_no_longer_open' (checked on the clock
--                                   after the offer's lock, not the transaction's start). The offer is read and locked
--                                   within the task's own business (TEN-3)
--   zella_claim_followup_emails_base gains the same window as texts (rows 7, 12, 16 to 20: welcome, feedback,
--                                   cross-sell, service due, record status, recovered texts and lead follow-ups by
--                                   email no longer go out at night)
--   zella_create_callback, zella_record_callback_attempt, zella_reschedule_callback, zella_update_callback,
--   zella_complete_followup_task, zella_handle_staff_unavailable, zella_appointment_after,
--   zella_queue_no_show_followup, zella_queue_quote_followups, zella_queue_lead_reactivation, zella_offer_slot
--                                   plan with zella_contact_window instead of zella_next_call_time. Also in
--                                   zella_record_callback_attempt: the owner note says "Zella Voice tried" (NN-12).
--                                   Also in zella_offer_slot: an offer that could only be sent after the slot starts
--                                   is not made (the entry keeps waiting for the next slot) and doesn't count toward
--                                   the automation's offers; an entry offered again cancels its earlier offer's text
--                                   still waiting ('offer_replaced'). Also in zella_complete_followup_task: a no-show call's
--                                   retry keeps the automation's own window.
--   zella_prepare_sms               a marketing text outside 09:00-19:00 (COM-3; was 08:00-21:00) is refused with
--                                   'outside_contact_hours' and its retry_at, not 'quiet_hours'
--   zella_skip_followup_task        reason 'outside_contact_hours' moves the task back to pending at its next allowed
--                                   time (DB decides, ARC-3) and returns 'moved': never dropped (row 15, AUT-4); it
--                                   locks the task first, so overlapping reports make one staff task
--   zella_schedule_reminders        the business zone through zella_subject_time_zone; a time the plan can't fit is
--                                   kept as a skipped reminder with error 'no_time_before_visit' (once per time)
-- Not changed: replies (reply_*) and booking confirmations still go at once with no night check (AA25, COM-3). Rows already queued keep their due time until their
-- claim, which applies the new window (nothing is rewritten, DB-5).
-- Who: every function is server only (no grant to signed-in or signed-out callers, SEC-7); each reads one business's
-- rows and the customer only when it belongs to that business (TEN-3).
-- Needs sql/zella_customer_timezone.sql and sql/zella_reminder_times.sql (PR #168) applied first. Safe to run twice.
-- Messaging safety order (owner approval, 4 Dec 2026): needs sql/zella_live_switches.sql applied first. That file
-- changes zella_prepare_sms, zella_claim_callbacks and zella_claim_followup_calls too (message only, ARC-8, NN-3), so
-- this file accepts only its version of those three (else VERSION_MISMATCH "apply sql/zella_live_switches.sql first")
-- and keeps its check, unchanged and in the same place, in each new body: in zella_prepare_sms message only refuses
-- before the plan gate; in zella_claim_callbacks it sends a due callback to a person after the business and do not
-- contact checks and before the window; in zella_claim_followup_calls it skips a due call before the consent check.
-- The rollback puts live switches' version of the three back (md5 checked). Tests: tests/messaging_safety_order/run.sh.
-- On top of #727 and #725 (owner decision D-258, 7 Dec 2026; both go first): zella_prepare_sms may be #727's with live
-- switches' check (4724dbb5) and zella_create_callback #725's (da0bf254). This file then makes its own change on them by
-- exact edits, archives the version it found, and checks the result: 57a87a76 and 3a3e563f, exactly what #727 and #725
-- make of this file's own versions, so the stop line and the callback key stay. #727's version on production's
-- (a5e0c67e, live switches not applied) is refused ("apply sql/zella_live_switches.sql first"). The rollback puts the
-- archived version back (md5 checked against its pair). Tests: tests/contact_window/after_stop_line.sh.
-- Verify: select public.zella_contact_window('service', <business>, <customer>, now());
-- Needs the owner's approval before it is applied to production (NN-4). Rollback:
-- sql/rollback/zella_contact_window_rollback.sql. Tests: tests/contact_window/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed (the
-- messaging safety order: contact window's rollback and the texting sender's apply never pass their checks together)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  replaced constant jsonb := '{
    "public.zella_next_call_time(timestamp with time zone,text,time without time zone,time without time zone)": [
        "e63a509d5e470897044aa65119b8ced3",
        "cb8fadf93fb9dab87547ea1e055373c0"
    ],
    "public.zella_claim_callbacks(integer)": [
        "0852ba59a692af5bcaf267f21e2655ed",
        "a02b3cdd66649320c5037a3447eddec9"
    ],
    "public.zella_claim_followup_calls(integer,text[])": [
        "7fb3dfcf27bb757119632a36cc8a5a4e",
        "b5cfa7ee6972b2509adf7ea56565327d"
    ],
    "public.zella_claim_followup_tasks(integer,text[])": [
        "62c4fae4bb407e09eda7c875e92ddf1b",
        "aa59264a965848f97d0656ab5d5f89c0"
    ],
    "public.zella_claim_followup_texts_base(integer,text[])": [
        "32705f9a7db5640db270154141e95acd",
        "af50f3300d7aa5589e275c3afa1b98b0"
    ],
    "public.zella_claim_followup_emails_base(integer,text[])": [
        "ce80e97811a22937ea241bef660586a8",
        "88602d450b9a6bb47ab0b3ec012e8b3c"
    ],
    "public.zella_claim_reminders(integer,text)": [
        "cbe05693c4237422400b37b7abe4dff2",
        "f43db5aebd8b19abd1189a7423478cab"
    ],
    "public.zella_schedule_reminders(uuid,jsonb,text)": [
        "e4e668e44e1997f202be4e6ac86ed923",
        "373e5586e6e45137b6a05b153f64f0ad"
    ],
    "public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)": [
        "f9221c13455723bc762b3f20587c5f17",
        "d64861c5e50e9318f02336baebd4c7e8"
    ],
    "public.zella_record_callback_attempt(uuid,text,text,text,text)": [
        "c80bef3bd34071a67f5d4009a211dbac",
        "27cd1c73299d6a92ea83394910abcc52"
    ],
    "public.zella_reschedule_callback(uuid,timestamp with time zone)": [
        "69b62a0abdb837a78d497dce20188534",
        "d8ff0b7680b60164fb79f0c61b12c1c7"
    ],
    "public.zella_update_callback(uuid,text,text,timestamp with time zone,uuid)": [
        "d878017a00481546093cb90b0667fa78",
        "0e9dff4581a2b252b39ddc99e006a3a5"
    ],
    "public.zella_complete_followup_task(uuid,text,text,text,uuid,integer)": [
        "bb10e661454ffe7079fce5d0f0925846",
        "4c0af3720e67d5b8b80b28f859ce2494"
    ],
    "public.zella_handle_staff_unavailable(uuid,uuid,timestamp with time zone,timestamp with time zone,text)": [
        "3a199b956dfd113dd55027ed257925c1",
        "ae66404dca1234044bb7d48ba2b88ea1"
    ],
    "public.zella_appointment_after()": [
        "86add5aa810ddd4b8ec6dd796a3ef1f3",
        "f92499b1f61c7e85860a79a680116abc"
    ],
    "public.zella_queue_no_show_followup()": [
        "f8220ae4e9a7bae694fdc7717a9397fd",
        "723605c371da5f85c107008a2d70f86c"
    ],
    "public.zella_queue_quote_followups()": [
        "291b598defea46efe32881c0360f33d6",
        "16b2330b86057fca2ce6702ca76c63b9"
    ],
    "public.zella_queue_lead_reactivation(integer)": [
        "59e6ca6fcdb86322a33fc5105e25f602",
        "055ed70e25443b1030e3546885cbbaef"
    ],
    "public.zella_offer_slot(uuid,timestamp with time zone,timestamp with time zone,uuid,uuid)": [
        "9e45a6f120927b18227f9a531b3130a1",
        "916c1e48c4d6b88070088ee767b39a48"
    ],
    "public.zella_prepare_sms(uuid,uuid,text,jsonb,text)": [
        "d4d29b8c4ae326b01873024e20180de1",
        "b2189a1192db5b1148e99993408e9c6f"
    ],
    "public.zella_skip_followup_task(uuid,text)": [
        "f663e9bb18c506febde05266dcaff389",
        "717a5446e33c1bc17e07aa975c5a1106"
    ]
}';
  added constant jsonb := '{
    "public.zella_subject_time_zone(uuid,uuid)": "2807ee58552e0d33dd84c1eab7ed3663",
    "public.zella_contact_class(text,text)": "290ee35b01898286aa2339ff38ab1866",
    "public.zella_contact_next(text,uuid,uuid,timestamp with time zone,uuid,time without time zone,time without time zone)": "1f9dde83a6d4fd66d4bc8f1522dc0288",
    "public.zella_contact_window(text,uuid,uuid,timestamp with time zone,uuid,time without time zone,time without time zone)": "4f90f61f7b64b1423e7500e6cf5a68ec",
    "public.zella_contact_no_time(uuid,uuid,uuid,text)": "67a6b77a3f5aef1dc5432597d89016d9"
}';
  -- owner decision D-258 (7 Dec 2026): #727 (sql/zella_sms_stop_line.sql) and #725 (sql/zella_callback_customer.sql) come
  -- first, so two functions may also be their version; each becomes exactly what that file makes of this file's own
  -- version (exact pairs, found then result; the edits are below, the result is checked). zella_create_callback may also
  -- be #235's (sql/zella_tool_policy_shared.sql) with #725, 9285ad0b: it becomes 8786da22, the same text as #235 applied
  -- after this file (the specialists' review of #731)
  rebuilt constant jsonb := '{
    "public.zella_prepare_sms(uuid,uuid,text,jsonb,text)": ["4724dbb5adca331d7074fdfdd2b59f17", "57a87a76d551898afe5d6c8c6ade47e0"],
    "public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)": ["da0bf254779526bd621399be81e823ed", "3a3e563f928e427288c628068d48d32d",
                                                                                                                "9285ad0b3f7c8b23739b5e597fdc54fc", "8786da222d317e0da57ee11fd81ede69"]
}';
  -- production's versions of the three functions sql/zella_live_switches.sql changes first (messaging safety order)
  production constant jsonb := '{
    "public.zella_prepare_sms(uuid,uuid,text,jsonb,text)": "8d7704f5f3400e7242fe00caede48b90",
    "public.zella_claim_callbacks(integer)": "f461b104451734eb97ab673d9dcce9e0",
    "public.zella_claim_followup_calls(integer,text[])": "d9c7b21d02cc49765aadeea1a54a2a4d"
}';
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'customers' and column_name = 'timezone') then
    raise exception 'VERSION_MISMATCH: customers.timezone is missing (apply sql/zella_customer_timezone.sql first)';
  end if;
  if to_regprocedure('public.zella_message_only(uuid)') is null then
    raise exception 'VERSION_MISMATCH: zella_message_only is missing (apply sql/zella_live_switches.sql first)';
  end if;
  for s in select jsonb_object_keys(production) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) = production ->> s then
      raise exception 'VERSION_MISMATCH: % is production''s version (apply sql/zella_live_switches.sql first)', s;
    end if;
  end loop;
  if to_regprocedure('public.zella_reminder_window(timestamptz,text,text)') is null or to_regprocedure('public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_reminder_times.sql first';
  end if;
  if not (md5(pg_get_functiondef('public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)'::regprocedure)) in ('e0eec9bdb4461fac32b7ddc8772fa966', 'a9697681c08869ea6cca517d1fbb4ba0')) then
    raise exception 'VERSION_MISMATCH: zella_reminder_plan is not the version this file was written against';
  end if;
  -- to_regprocedure, not a cast: a missing zella_prepare_sms reaches the loop below and its VERSION_MISMATCH, never
  -- Postgres's own error (CodeAnt nitpick on #731)
  if md5(pg_get_functiondef(to_regprocedure('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'))) = 'a5e0c67e3eb9bcaa1ad88f13380860f0' then
    raise exception 'VERSION_MISMATCH: zella_prepare_sms is #727''s on production''s version (apply sql/zella_live_switches.sql first)';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    if not (md5(pg_get_functiondef(to_regprocedure(s))) in (replaced -> s ->> 0, replaced -> s ->> 1)
            or md5(pg_get_functiondef(to_regprocedure(s))) in (select jsonb_array_elements_text(coalesce(rebuilt -> s, '[]'::jsonb)))) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- owner decision D-258: on #727's zella_prepare_sms (with live switches' check, 4724dbb5) and #725's zella_create_callback
-- (da0bf254) this file's change is made by exact edits (the same change as its full versions below: the marketing window
-- in the one, the calling window and the words "Zella Voice" in the other), so the stop line and the callback key stay.
-- The version found is archived for the rollback; the result is kept aside and put in place after the full versions
-- below, then checked (57a87a76, 3a3e563f), all in this one transaction. Already this file's: kept as it is.
create temp table zella_contact_window_keep (sig text primary key, def text not null, want text not null) on commit drop;
do $$
declare r record; d text; e jsonb; i integer;
begin
  for r in select * from (values
      ('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)', array['4724dbb5adca331d7074fdfdd2b59f17'], array['57a87a76d551898afe5d6c8c6ade47e0'],
       jsonb_build_array(
       jsonb_build_array($o1$  if v_purpose = 'marketing' then
    v_hour := extract(hour from (now() at time zone coalesce(b.timezone, 'America/New_York')));
    if v_hour < 8 or v_hour >= 21 then
      return jsonb_build_object('allowed', false, 'reason', 'quiet_hours', 'live', v_live);
    end if;
$o1$::text, $n1$  /* zella_contact_window: marketing goes 09:00-19:00 on the business's clock, the customer's night check on top (COM-3);
     outside it the text is moved by zella_skip_followup_task, never dropped */
  if v_purpose = 'marketing' and public.zella_contact_next('marketing', p_business_id, p_customer_id, now()) is null then   /* AA26 */
    return jsonb_build_object('allowed', false, 'reason', 'no_allowed_time', 'live', v_live);
  end if;
  if v_purpose = 'marketing' and public.zella_contact_window('marketing', p_business_id, p_customer_id, now()) > now() then
    return jsonb_build_object('allowed', false, 'reason', 'outside_contact_hours', 'live', v_live,
      'retry_at', public.zella_contact_window('marketing', p_business_id, p_customer_id, now()));
$n1$::text))),
      -- #725's (da0bf254), or #235's with #725 (9285ad0b): the same edits on either (exact pairs)
      ('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)', array['da0bf254779526bd621399be81e823ed', '9285ad0b3f7c8b23739b5e597fdc54fc'],
       array['3a3e563f928e427288c628068d48d32d', '8786da222d317e0da57ee11fd81ede69'],
       jsonb_build_array(
       jsonb_build_array($o2$  -- Zella calls back by itself only when the business switched that on.
$o2$::text, $n2$  -- Zella Voice calls back by itself only when the business switched that on.
$n2$::text),
       jsonb_build_array($o3$  v_due := public.zella_next_call_time(coalesce(p_preferred_at, now() + make_interval(mins => v_first)), v_tz);
$o3$::text, $n3$  v_due := /* zella_contact_window */ public.zella_contact_window('call', p_business_id, v_cust, coalesce(p_preferred_at, now() + make_interval(mins => v_first)));
$n3$::text)))
    ) v(sig, found, result, edits) loop
    d := pg_get_functiondef(r.sig::regprocedure);
    i := array_position(r.found, md5(d));
    if md5(d) = any (r.result) then
      insert into zella_contact_window_keep values (r.sig, d, md5(d));
    elsif i is not null then
      -- an archived copy must be exactly the version found: its stored checksum and the checksum of its own text (a copy
      -- whose text was changed under a matching checksum would be kept, and the rollback would restore it; CodeAnt on #731)
      if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_contact_window' and a.signature = r.sig
                   and (a.definition_md5 <> md5(d) or md5(a.definition) <> a.definition_md5)) then
        raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', r.sig;
      end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_contact_window', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
      for e in select * from jsonb_array_elements(r.edits) loop
        if (length(d) - length(replace(d, e ->> 0, ''))) / length(e ->> 0) <> 1 then
          raise exception 'VERSION_MISMATCH: % does not have a part this file changes exactly once', r.sig;
        end if;
        d := replace(d, e ->> 0, e ->> 1);
      end loop;
      if md5(d) <> r.result[i] then raise exception 'VERSION_MISMATCH: % would not become this file''s version; nothing changed', r.sig; end if;
      insert into zella_contact_window_keep values (r.sig, d, r.result[i]);
    end if;
  end loop;
end $$;

-- ---- the one time zone lookup (ARC-7): the location's when it has its own, else the business's
create or replace function public.zella_subject_time_zone(p_business uuid, p_location uuid default null) returns text
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  -- p_location: kept for the locations merge (docs/ARCHITECTURE.md, "Time zones"); on this branch every subject
  -- uses its business's zone.
  select nullif(trim(b.timezone), '') into v from public.businesses b where b.id = p_business;
  if v is null then return 'America/New_York'; end if;   -- the platform default every function already used
  begin
    perform now() at time zone v;
  exception when others then
    return 'America/New_York';   -- a stored zone Postgres doesn't know (sql/zella_business_clock.sql refuses new ones)
  end;
  return v;
end $$;

-- ---- which window a message or call keeps (COM-3), from its channel and kind
create or replace function public.zella_contact_class(p_channel text, p_kind text) returns text
language sql immutable set search_path = public as $$
  select case
    when p_channel = 'call' then 'call'
    when p_kind like 'reply\_%' then 'immediate'
    when p_kind in ('cancellation_confirmation', 'reschedule_confirmation') then 'prompt'
    when p_kind in ('callback_sms', 'no_response_follow_up', 'lead_follow_up', 'lead_final_follow_up') then 'call_followup'
    when p_kind in ('lead_reactivation', 'cross_sell') then 'marketing'
    else 'service' end;
$$;

-- ---- the earliest moment at or after p_at that a contact of class p_class may reach this business's customer
--   1. the business's window, on the business's clock (the location's when it has one; AA21):
--        call, call_followup  the business's opening hours (zella_business_open, closures included); a business with
--                             no hours set or open all day every day: 08:00-21:00 (a 24/7 one also skips its closure
--                             days); p_start/p_end narrow it further (an automation's own window: the no-show follow-up's)
--        reminder             07:00-21:00
--        service, marketing   09:00-19:00 (p_start/p_end only narrow it: an automation's own window; a wider one is
--                             cut to 09:00-19:00, one that doesn't overlap it is ignored)
--        prompt               at once (customer-caused confirmations)
--        offer                at once (waitlist offers for a slot within 24 hours); its night check below uses the
--                             business's zone when the customer's is unknown (owner decision, 3 Dec 2026)
--        immediate            at once, no check (replies)
--   2. the night check on top (AA20): when the customer's own zone is known, 07:00-21:00 there. A call also meets US
--      calling-time rules: 08:00-21:00 in the called person's zone (the customer's, else the business's).
--   Both are applied until one moment satisfies both: it only ever moves later, never earlier. Every step is local
--   wall-clock time, so a daylight-saving change moves nothing. zella_contact_next returns null when the business's
--   hours never overlap the customer's 07:00-21:00 (60 tries), or when the business has no open time at all in the
--   next 60 days (full-day closures): the claims then end the item as "no allowed time" with one staff task (owner
--   decision AA26, AUT-4). zella_contact_window is the planners' form: the same answer, or p_at when nothing fits.
--   That p_at is NOT an allowed time: only the claim's zella_contact_next decides, and it skips the item.
create or replace function public.zella_contact_next(p_class text, p_business uuid, p_customer uuid, p_at timestamptz,
  p_location uuid default null, p_start time default null, p_end time default null) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare v_btz text := public.zella_subject_time_zone(p_business, p_location); v_ctz text; v_rtz text;
        v_bs time; v_be time; v_rs time := time '07:00'; v_re time := time '21:00'; v_hours boolean := false;
        v timestamptz := coalesce(p_at, now()); v_b timestamptz; v_r timestamptz; v_x timestamptz; v_open jsonb; i integer;
        v_ws time; v_we time; v_247 boolean := false;
begin
  if p_class = 'immediate' then return v; end if;
  if p_class not in ('call', 'call_followup', 'reminder', 'service', 'marketing', 'prompt', 'offer') then raise exception 'BAD_CONTACT_CLASS'; end if;
  select nullif(trim(c.timezone), '') into v_ctz from public.customers c where c.id = p_customer and c.business_id = p_business;
  if v_ctz is not null then
    begin perform now() at time zone v_ctz; exception when others then v_ctz := null; end;
  end if;
  v_rtz := v_ctz;
  if p_class = 'call' then v_rtz := coalesce(v_ctz, v_btz); v_rs := time '08:00'; end if;   -- US calling-time rules
  if p_class = 'offer' then v_rtz := coalesce(v_ctz, v_btz); end if;   -- waitlist offers: the night check in the business's zone when the customer's is unknown
  if p_class in ('call', 'call_followup') then
    v_hours := exists (select 1 from public.business_hours h where h.business_id = p_business);
    v_247 := v_hours and (select count(distinct h.weekday) from public.business_hours h
            where h.business_id = p_business and h.opens = time '00:00' and h.closes >= time '23:59') = 7;
    if v_247 then v_hours := false; end if;
    if not v_hours then v_bs := time '08:00'; v_be := time '21:00'; end if;   -- open 24/7 (or no hours set)
    if p_start is not null and p_end is not null and p_end > p_start then v_ws := p_start; v_we := p_end; end if;   -- an automation's own window
  elsif p_class = 'reminder' then v_bs := time '07:00'; v_be := time '21:00';
  elsif p_class in ('service', 'marketing') then   -- an automation's own window only narrows 09:00-19:00 (COM-3)
    v_bs := greatest(coalesce(p_start, time '09:00'), time '09:00'); v_be := least(coalesce(p_end, time '19:00'), time '19:00');
    if v_be <= v_bs then v_bs := time '09:00'; v_be := time '19:00'; end if;
  end if;
  for i in 1..60 loop
    if v_hours then
      v_open := public.zella_business_open(p_business, v);
      v_b := case when coalesce((v_open ->> 'open')::boolean, true) then v else (v_open ->> 'next_open')::timestamptz end;
      if v_b is null then return null; end if;   -- closed for the whole search (full-day closures): no allowed time (AA26)
    elsif v_bs is not null then
      v_b := public.zella_next_call_time(v, v_btz, v_bs, v_be);
      if v_247 then   -- open 24/7: 08:00-21:00, and still closed on its closure days
        v_open := public.zella_business_open(p_business, v_b);
        if not coalesce((v_open ->> 'open')::boolean, true) then
          v_x := (v_open ->> 'next_open')::timestamptz;
          if v_x is null then return null; end if;   -- closed for the whole search: no allowed time (AA26)
          v := v_x; continue;
        end if;
      end if;
    else
      v_b := v;
    end if;
    if v_ws is not null then   -- the automation's window on top of the business's hours
      v_x := public.zella_next_call_time(v_b, v_btz, v_ws, v_we);
      if v_x <> v_b then v := v_x; continue; end if;
    end if;
    if v_rtz is null then return v_b; end if;
    v_r := public.zella_next_call_time(v_b, v_rtz, v_rs, v_re);
    if v_r = v_b then return v_b; end if;
    v := v_r;
  end loop;
  return null;   -- no moment fits both (AA26)
end $$;

create or replace function public.zella_contact_window(p_class text, p_business uuid, p_customer uuid, p_at timestamptz,
  p_location uuid default null, p_start time default null, p_end time default null) returns timestamptz
language sql stable security definer set search_path = public as $$
  select coalesce(public.zella_contact_next(p_class, p_business, p_customer, p_at, p_location, p_start, p_end), coalesce(p_at, now()));
$$;

-- ---- AA26: no allowed time. One open staff task per item (entity), never a second one for the same item.
create or replace function public.zella_contact_no_time(p_business uuid, p_customer uuid, p_entity uuid, p_what text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select t.id into v from public.crm_tasks t where t.business_id = p_business and t.kind = 'no_allowed_time' and t.entity_id = p_entity and t.status = 'open' limit 1;
  if v is not null then return v; end if;
  return public.zella_create_task(p_business, p_customer, 'no_allowed_time', 'Contact by hand: ' || left(coalesce(p_what, 'a message'), 80),
    'The business''s allowed hours never overlap 07:00 to 21:00 in this customer''s time zone, so nothing was sent automatically. Contact them yourself or check their time zone.',
    'normal', now(), null, 'automation', p_entity);
end $$;

-- ---- the reminder plan (sql/zella_reminder_times.sql), now on the business's clock with the night check on top
-- (AA21): each time must sit inside 07:00-21:00 in the business's zone and in the recipient's, moving EARLIER until
-- both hold. A time that can't land in its window before the visit (and after now) is returned with skipped =
-- 'no_time_before_visit' so the scheduler records it (AA22, AUT-4). One more column than the version it replaces,
-- so the old one is dropped first (only when it is exactly sql/zella_reminder_times.sql's version).
do $$
begin
  if md5(pg_get_functiondef('public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)'::regprocedure)) = 'e0eec9bdb4461fac32b7ddc8772fa966' then
  create temp table if not exists zella_plan_acl on commit drop as   -- its owner and grants, put back after it is created again
    select p.proowner::regrole::text as owner, p.proowner as ownerid, p.proacl as acl from pg_proc p where p.oid = 'public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)'::regprocedure;
    drop function public.zella_reminder_plan(timestamptz, timestamptz, numeric[], text, text);
  end if;
end $$;
create or replace function public.zella_reminder_plan(p_start timestamptz, p_now timestamptz, p_offsets numeric[], p_business_tz text, p_recipient_tz text)
returns table (hours_before numeric, due_at timestamptz, moved boolean, skipped text)
language plpgsql stable set search_path = public as $$
declare v_btz text := coalesce(nullif(trim(p_business_tz), ''), 'America/New_York'); v_rtz text := nullif(trim(p_recipient_tz), '');
        v_offsets numeric[] := p_offsets; h numeric; v_due timestamptz; v_at timestamptz; v_x timestamptz; v_taken timestamptz[] := '{}'; i integer;
begin
  begin perform p_now at time zone v_btz; exception when others then v_btz := 'America/New_York'; end;
  v_rtz := coalesce(v_rtz, v_btz);
  begin perform p_now at time zone v_rtz; exception when others then v_rtz := v_btz; end;
  if p_start is null or p_now is null or p_start <= p_now then return; end if;
  if v_offsets is null then   -- platform default: REQ-MSG-30 (COM-15), by notice in the business's zone
    v_offsets := case
      when p_start - p_now > interval '48 hours' then array[24, 2]::numeric[]
      when p_start - p_now < interval '1 hour' then array[]::numeric[]
      when (p_start at time zone v_btz)::date = (p_now at time zone v_btz)::date then array[1]::numeric[]
      when p_start - interval '2 hours' > p_now then array[2]::numeric[]
      else array[1]::numeric[] end;
  end if;
  for h in select distinct x from unnest(v_offsets) x where x > 0 order by 1 desc loop
    if h % 24 = 0 then   -- whole days keep the visit's wall-clock time in the business's zone
      v_at := ((p_start at time zone v_btz) - make_interval(days => (h / 24)::integer)) at time zone v_btz;
    else
      v_at := p_start - make_interval(secs => h * 3600);
    end if;
    v_due := v_at;
    for i in 1..10 loop   -- 07:00-21:00 on the business's clock, then in the recipient's zone, until both hold
      v_x := public.zella_reminder_window(public.zella_reminder_window(v_due, v_btz, 'earlier'), v_rtz, 'earlier');
      exit when v_x = v_due;
      v_due := v_x;
    end loop;
    if v_due <= p_now or v_due >= p_start then
      hours_before := h; due_at := v_at; moved := false; skipped := 'no_time_before_visit';
      return next; continue;
    end if;
    if v_due = any (v_taken) then continue; end if;   -- two times on one moment: one reminder, never a duplicate
    v_taken := v_taken || v_due;
    hours_before := h; due_at := v_due; moved := v_due <> v_at; skipped := null;
    return next;
  end loop;
end $$;

-- ---- replaced: public.zella_next_call_time(timestamp with time zone,text,time without time zone,time without time zone)
CREATE OR REPLACE FUNCTION public.zella_next_call_time(p_at timestamp with time zone, p_timezone text, p_start time without time zone DEFAULT '09:00:00'::time without time zone, p_end time without time zone DEFAULT '19:00:00'::time without time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare
  v_tz text := coalesce(nullif(p_timezone, ''), 'America/New_York');
  v_local timestamp := p_at at time zone v_tz;
  v_time time := v_local::time;
begin
  if v_time >= p_start and v_time < p_end then
    return p_at;
  end if;
  if v_time < p_start then
    return (v_local::date + p_start) at time zone v_tz;
  end if;
  return ((v_local::date + 1) + p_start) at time zone v_tz;
end;
$function$;

-- ---- replaced: public.zella_claim_callbacks(integer)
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
                                and k.phone_digits = public.zella_digits(v_cb.contact_number) order by k.recorded_at desc limit 1), false);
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
end $function$;

-- ---- replaced: public.zella_claim_followup_calls(integer,text[])
CREATE OR REPLACE FUNCTION public.zella_claim_followup_calls(p_limit integer DEFAULT 10, p_kinds text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_res jsonb := '[]'::jsonb; v_cfg jsonb := public.zella_call_config();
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

    select a.id, a.title, a.start_time into v_appt from public.appointments a where a.id = v_task.appointment_id;
    update public.followup_tasks set status = 'in_progress', attempts = attempts + 1, claimed_at = now(), updated_at = now() where id = v_task.id;

    v_res := v_res || jsonb_build_array(jsonb_build_object(
      'source', 'task', 'id', v_task.id, 'task_id', v_task.id, 'kind', v_task.kind, 'attempt', v_task.attempts + 1, 'max_attempts', v_task.max_attempts,
      'business', jsonb_build_object('id', v_biz.id, 'name', v_biz.name, 'timezone', v_biz.timezone),
      'customer', jsonb_build_object('id', v_cust.id, 'first_name', v_cust.first_name, 'last_name', v_cust.last_name, 'phone', v_cust.phone, 'timezone', v_cust.timezone),
      'appointment', case when v_appt.id is null then null else jsonb_build_object('id', v_appt.id, 'title', v_appt.title, 'start_time', v_appt.start_time) end) || v_cfg);
  end loop;
  return v_res;
end $function$;

-- ---- replaced: public.zella_claim_followup_tasks(integer,text[])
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
$function$;

-- ---- replaced: public.zella_claim_followup_texts_base(integer,text[])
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
end $function$;

-- ---- replaced: public.zella_claim_followup_emails_base(integer,text[])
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
end $function$;

-- ---- replaced: public.zella_claim_reminders(integer,text)
CREATE OR REPLACE FUNCTION public.zella_claim_reminders(p_limit integer DEFAULT 25, p_channel text DEFAULT 'sms'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_res jsonb := '[]'::jsonb; r record; a record; c record; b record; v_staff text;
        v_channel text := case when p_channel = 'email' then 'email' else 'sms' end;
        v_phone_ok boolean; v_email_ok boolean; v_rtz text; v_next timestamptz;
begin
  for r in select * from public.appointment_reminders where status = 'pending' and due_at <= now() and channel = v_channel order by due_at
           limit greatest(1, least(coalesce(p_limit, 25), 100)) for update skip locked loop
    select * into a from public.appointments where id = r.appointment_id;
    select * into c from public.customers where id = r.customer_id;
    select id, name, public.zella_subject_time_zone(id) as tz, suspended_at, cancelled_at into b from public.businesses where id = r.business_id;
    if a.id is null or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or (r.kind in ('reminder', 'confirmation_request') and a.start_time <= now()) then
      update public.appointment_reminders set status = 'skipped', error = 'appointment_no_longer_active' where id = r.id; continue;
    end if;
    /* zella_reminder_times: a reminder goes only between 07:00 and 21:00 in the recipient's time (COM-3); a late one
       waits for the next 07:00 if that is still before the visit, otherwise it is skipped, never sent at night */
    if r.kind = 'reminder' then
      v_next := public.zella_contact_next('reminder', r.business_id, r.customer_id, now());   /* zella_contact_window: the business's clock, the night check on top (AA21) */
      if v_next is null then   /* AA26: no allowed time before or after: skipped, one staff task */
        update public.appointment_reminders set status = 'skipped', error = 'no_allowed_time' where id = r.id;
        perform public.zella_contact_no_time(r.business_id, r.customer_id, r.id, 'appointment reminder'); continue;
      end if;
      if v_next > now() then
        if v_next < a.start_time then
          update public.appointment_reminders set due_at = v_next where id = r.id;
        else
          update public.appointment_reminders set status = 'skipped', error = 'no_time_before_visit' where id = r.id;   -- AA22
        end if;
        continue;
      end if;
    end if;
    /* zella_channel_review: held while the owner chooses how it is sent */
    if public.zella_channel_on_hold(r.business_id, case when r.kind = 'reminder' then 'appointment_reminder' else 'appointment_confirmation' end) then
      update public.appointment_reminders set status = 'skipped', error = 'channel_needs_review' where id = r.id; continue;
    end if;
    /* zella_message_settings_fix: the automation that queued it must still be on */
    if not exists (select 1 from public.automations x where x.business_id = r.business_id and x.status = 'active'
                     and x.trigger_type = case when r.kind = 'reminder' then 'appointment_reminder' else 'appointment_confirmation' end) then
      update public.appointment_reminders set status = 'skipped', error = 'automation_off' where id = r.id; continue;
    end if;
    if b.suspended_at is not null or b.cancelled_at is not null or c.id is null or coalesce(c.do_not_contact, false) or (public.zella_digits(c.phone) is null and nullif(trim(coalesce(c.email, '')), '') is null) then
      update public.appointment_reminders set status = 'skipped', error = 'cannot_contact' where id = r.id; continue;
    end if;
    v_phone_ok := public.zella_digits(c.phone) is not null and not coalesce(c.do_not_sms, false);
    v_email_ok := public.zella_valid_email(c.email) and not coalesce(c.do_not_email, false);
    if v_channel = 'sms' and not v_phone_ok and v_email_ok then
      update public.appointment_reminders set channel = 'email' where id = r.id; continue;
    elsif v_channel = 'email' and not v_email_ok and v_phone_ok then
      update public.appointment_reminders set channel = 'sms' where id = r.id; continue;
    end if;
    if (v_channel = 'sms' and not v_phone_ok) or (v_channel = 'email' and not v_email_ok) then
      update public.appointment_reminders set status = 'skipped', error = 'cannot_contact' where id = r.id; continue;
    end if;
    select s.name into v_staff from public.staff_members s where s.id = a.staff_id;
    update public.appointment_reminders set status = 'sending', attempts = attempts + 1 where id = r.id;
    v_res := v_res || jsonb_build_array(jsonb_build_object('reminder_id', r.id, 'kind', r.kind, 'channel', r.channel, 'reason', r.reason, 'hours_before', r.hours_before,
      'reschedule_line', public.zella_confirmation_code_line(a.id) || public.zella_reschedule_line(a.id),   /* zella_caller_verification */
      'business', jsonb_build_object('id', b.id, 'name', b.name, 'timezone', b.tz),
      'customer', jsonb_build_object('id', c.id, 'first_name', c.first_name, 'phone', c.phone, 'email', c.email, 'timezone', c.timezone, 'preferred_contact', to_jsonb(c) ->> 'preferred_contact'),
      'appointment', jsonb_build_object('id', a.id, 'title', a.title, 'start_time', a.start_time, 'end_time', a.end_time, 'staff', v_staff)));
  end loop;
  return v_res;
end $function$;

-- ---- replaced: public.zella_schedule_reminders(uuid,jsonb,text)
CREATE OR REPLACE FUNCTION public.zella_schedule_reminders(p_appointment_id uuid, p_config jsonb, p_reason text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; v_btz text; v_rtz text; p record; n integer := 0; k integer;
        v_channel text := case when coalesce(p_config ->> 'channel', 'sms') = 'email' then 'email' else 'sms' end;
begin
  select * into a from public.appointments where id = p_appointment_id;
  if not found or a.status not in ('scheduled', 'confirmed') or coalesce(a.booking_state, 'confirmed') <> 'confirmed' or a.start_time <= now() then return 0; end if;
  v_btz := public.zella_subject_time_zone(a.business_id);   /* zella_contact_window */
  v_rtz := coalesce((select nullif(trim(c.timezone), '') from public.customers c where c.id = a.customer_id and c.business_id = a.business_id), v_btz);
  for p in select * from public.zella_reminder_plan(a.start_time, now(), public.zella_reminder_offsets(a.business_id, p_config), v_btz, v_rtz) loop
    if p.skipped is not null then   /* AA22: a time that can't land in its window before the visit is skipped, its reason kept */
      insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel, status, error)
      select a.business_id, a.id, a.customer_id, 'reminder', p.hours_before, p_reason, p.due_at, v_channel, 'skipped', p.skipped
       where not exists (select 1 from public.appointment_reminders x where x.appointment_id = a.id and x.kind = 'reminder' and x.status = 'skipped'
                           and x.hours_before = p.hours_before and x.error = p.skipped and x.due_at = p.due_at);
      continue;
    end if;
    insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel)
    values (a.business_id, a.id, a.customer_id, 'reminder', p.hours_before, p_reason, p.due_at, v_channel) on conflict do nothing;
    get diagnostics k = row_count; n := n + k;
  end loop;
  return n;
end $function$;

-- ---- replaced: public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)
CREATE OR REPLACE FUNCTION public.zella_create_callback(p_business_id uuid, p_contact_number text, p_reason text DEFAULT 'other'::text, p_priority text DEFAULT 'normal'::text, p_summary text DEFAULT NULL::text, p_preferred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_customer_id uuid DEFAULT NULL::uuid, p_call_id uuid DEFAULT NULL::uuid, p_appointment_id uuid DEFAULT NULL::uuid, p_created_by text DEFAULT 'ai'::text, p_automation text DEFAULT 'missed_call_follow_up'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tz text; v_auto record; v_due timestamptz; v_cust uuid := p_customer_id; v_id uuid; v_note text;
  v_reason text := case when p_reason in ('missed_call','new_lead','requested','needs_human','transfer_failed','appointment_request','booking_failed','after_hours') then p_reason else 'other' end;
  v_priority text := case when p_priority in ('high','urgent') then p_priority else 'normal' end;
  v_max integer; v_delay integer; v_first integer;
begin
  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = p_business_id;
  if v_tz is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if nullif(trim(coalesce(p_contact_number, '')), '') is null and v_cust is null then raise exception 'NO_CONTACT'; end if;
  if v_cust is null then select m.customer_id into v_cust from public.zella_match_customer(p_business_id, p_contact_number, null) m where m.certainty = 'exact'; end if;
  if nullif(trim(coalesce(p_contact_number, '')), '') is null then select c.phone into p_contact_number from public.customers c where c.id = v_cust; end if;

  -- Zella Voice calls back by itself only when the business switched that on.
  select a.* into v_auto from public.automations a
   where a.business_id = p_business_id and a.trigger_type = case when p_automation = 'new_lead_callback' then 'new_lead_callback' else 'missed_call_follow_up' end and a.status = 'active' limit 1;
  v_max := coalesce((v_auto.trigger_config ->> 'max_attempts')::integer, 3);
  -- missed-call: retry after retry_delay_minutes (default 2h); new lead: retry_after_hours (default 24h)
  v_delay := coalesce((v_auto.trigger_config ->> 'retry_delay_minutes')::integer, (v_auto.trigger_config ->> 'retry_after_hours')::integer * 60, 120);
  v_first := coalesce((v_auto.trigger_config ->> 'minutes_after')::integer, 5);

  -- Never silently book an inappropriate time: move it into the calling window.
  v_due := /* zella_contact_window */ public.zella_contact_window('call', p_business_id, v_cust, coalesce(p_preferred_at, now() + make_interval(mins => v_first)));
  if p_preferred_at is not null and v_due <> p_preferred_at then
    v_note := 'The requested time was outside calling hours, so it was moved to the next available time.';
  end if;

  insert into public.callbacks (business_id, customer_id, call_id, appointment_id, reason, priority, status, contact_number, summary,
      preferred_at, due_at, auto_call, max_attempts, retry_delay_minutes, note, created_by)
  values (p_business_id, v_cust, p_call_id, p_appointment_id, v_reason, v_priority, 'scheduled', p_contact_number, left(p_summary, 1000),
      p_preferred_at, v_due, (v_auto.id is not null and coalesce(v_auto.trigger_config ->> 'channel', 'call') = 'call' and v_reason not in ('needs_human', 'transfer_failed')),
      v_max, v_delay, v_note, case when p_created_by in ('ai','system','staff') then p_created_by else 'ai' end)
  on conflict (business_id, (public.zella_digits(contact_number)), reason) where contact_number is not null and status not in ('completed','cancelled','needs_review')
  do update set summary = coalesce(excluded.summary, callbacks.summary), priority = case when excluded.priority = 'urgent' or callbacks.priority = 'urgent' then 'urgent' when excluded.priority = 'high' or callbacks.priority = 'high' then 'high' else 'normal' end,
                call_id = coalesce(excluded.call_id, callbacks.call_id), updated_at = now()
  returning id into v_id;

  perform public.zella_notify(p_business_id, 'callback', 'Callback needed',
    coalesce(p_summary, 'A caller needs a call back.'), case when v_priority = 'normal' then 'info' else 'urgent' end, 'callbacks', v_id);
  return v_id;
end $function$;

-- ---- replaced: public.zella_record_callback_attempt(uuid,text,text,text,text)
CREATE OR REPLACE FUNCTION public.zella_record_callback_attempt(p_callback_id uuid, p_outcome text, p_provider_ref text DEFAULT NULL::text, p_error text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_cb record; v_tz text; v_next timestamptz; v_status text; v_by text; v_uid uuid := auth.uid();
begin
  select * into v_cb from public.callbacks where id = p_callback_id for update;
  if not found then raise exception 'CALLBACK_NOT_FOUND'; end if;
  if v_uid is not null and not public.zella_can_edit(v_cb.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if p_outcome not in ('connected','no_answer','busy','voicemail','invalid_number','failed_connection','declined') then raise exception 'BAD_OUTCOME'; end if;
  if v_cb.status in ('completed','cancelled') then raise exception 'ALREADY_CLOSED'; end if;
  v_by := case when v_uid is null then 'system' else v_uid::text end;
  -- staff calling by hand count as an attempt too
  if v_cb.status <> 'in_progress' then v_cb.attempts := v_cb.attempts + 1; end if;

  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = v_cb.business_id;
  if p_outcome in ('no_answer','busy','voicemail','failed_connection') and v_cb.attempts < v_cb.max_attempts then
    v_status := 'retry_scheduled';
    v_next := /* zella_contact_window */ public.zella_contact_window('call', v_cb.business_id, v_cb.customer_id, now() + make_interval(mins => greatest(5, v_cb.retry_delay_minutes)));
  elsif p_outcome in ('no_answer','busy','voicemail','failed_connection','invalid_number') then
    v_status := 'needs_review';       -- attempt limit reached (or bad number): stop automatic calling, hand to staff
  elsif p_outcome = 'connected' then v_status := 'contacted';
  else v_status := 'completed';       -- declined
  end if;

  insert into public.callback_attempts (callback_id, business_id, attempt_no, outcome, provider_ref, error, notes, next_attempt_at, initiated_by)
  values (p_callback_id, v_cb.business_id, v_cb.attempts, p_outcome, p_provider_ref, left(p_error, 300), p_notes, v_next, v_by);

  update public.callbacks set status = v_status, attempts = v_cb.attempts, due_at = coalesce(v_next, due_at), locked_at = null,
      outcome = case when v_status in ('contacted','completed','needs_review') then p_outcome else outcome end,
      completed_at = case when v_status = 'completed' then now() else completed_at end,
      auto_call = case when v_status = 'needs_review' then false else auto_call end,
      note = coalesce(nullif(p_notes, ''), note), updated_at = now()
   where id = p_callback_id;

  if v_status = 'needs_review' and p_outcome <> 'invalid_number' and v_cb.reason in ('missed_call', 'new_lead') then
    -- the business allowed a text as a last resort
    if exists (select 1 from public.automations a where a.business_id = v_cb.business_id and a.status = 'active'
                 and a.trigger_type = case when v_cb.reason = 'new_lead' then 'new_lead_callback' else 'missed_call_follow_up' end
                 and coalesce((a.trigger_config ->> 'fallback_sms')::boolean, false))
       and v_cb.customer_id is not null
       and exists (select 1 from public.customers c where c.id = v_cb.customer_id and not coalesce(c.do_not_contact, false) and public.zella_digits(c.phone) is not null) then
      insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref)
      values (v_cb.business_id, v_cb.customer_id, 'callback_sms', 'sms', /* zella_contact_window */ public.zella_contact_window('call_followup', v_cb.business_id, v_cb.customer_id, now()), 1, v_cb.id) on conflict do nothing;
    end if;
  end if;
  if v_status = 'needs_review' then
    perform public.zella_notify(v_cb.business_id, 'callback_review', 'A callback needs a person',
      case when p_outcome = 'invalid_number' then 'The phone number could not be reached.' else 'Zella Voice tried ' || v_cb.attempts || ' times without reaching them.' end,
      'warning', 'callbacks', p_callback_id);
  end if;
  return v_status;
end $function$;

-- ---- replaced: public.zella_reschedule_callback(uuid,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.zella_reschedule_callback(p_callback_id uuid, p_new_time timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare cb record; v_tz text; v_due timestamptz;
begin
  select * into cb from public.callbacks where id = p_callback_id;
  if cb.id is null then raise exception 'NOT_FOUND'; end if;
  if not public.zella_has_role(cb.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  select coalesce(timezone, 'America/New_York') into v_tz from public.businesses where id = cb.business_id;
  v_due := /* zella_contact_window */ public.zella_contact_window('call', cb.business_id, cb.customer_id, greatest(p_new_time, now()));
  update public.callbacks set due_at = v_due, preferred_at = p_new_time, status = 'scheduled', locked_at = null, overdue_notified_at = null, overdue_escalated_at = null, updated_at = now()
   where id = p_callback_id and status not in ('completed','cancelled');
  return v_due;
end $function$;

-- ---- replaced: public.zella_update_callback(uuid,text,text,timestamp with time zone,uuid)
CREATE OR REPLACE FUNCTION public.zella_update_callback(p_callback_id uuid, p_status text DEFAULT NULL::text, p_note text DEFAULT NULL::text, p_preferred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_assign_to uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_cb record; v_tz text; v_status text;
begin
  select * into v_cb from public.callbacks where id = p_callback_id for update;
  if not found or not public.zella_can_edit(v_cb.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if p_status is not null and p_status not in ('scheduled','in_progress','contacted','reschedule_requested','waiting_on_customer','completed','cancelled','escalated','needs_review') then
    raise exception 'BAD_STATUS';
  end if;
  if v_cb.status in ('completed','cancelled') and p_status is not null then raise exception 'ALREADY_CLOSED'; end if;
  v_status := coalesce(p_status, v_cb.status);
  if p_preferred_at is not null then
    select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = v_cb.business_id;
    v_status := case when p_status is null or p_status = 'reschedule_requested' then 'scheduled' else v_status end;
    update public.callbacks set preferred_at = p_preferred_at, due_at = /* zella_contact_window */ public.zella_contact_window('call', v_cb.business_id, v_cb.customer_id, p_preferred_at) where id = p_callback_id;
  end if;
  update public.callbacks set status = v_status, note = coalesce(nullif(p_note, ''), note),
      assigned_to = coalesce(p_assign_to, assigned_to), locked_at = null,
      completed_at = case when v_status in ('completed','cancelled') then now() else completed_at end,
      outcome = case when v_status in ('completed','cancelled') then coalesce(nullif(p_note, ''), outcome, v_status) else outcome end,
      updated_at = now()
   where id = p_callback_id;
  return v_status;
end $function$;

-- ---- replaced: public.zella_complete_followup_task(uuid,text,text,text,uuid,integer)
CREATE OR REPLACE FUNCTION public.zella_complete_followup_task(p_task_id uuid, p_outcome text, p_notes text DEFAULT NULL::text, p_provider_call_id text DEFAULT NULL::text, p_call_id uuid DEFAULT NULL::uuid, p_retry_in_minutes integer DEFAULT 120)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_task record; v_tz text; v_status text; v_ws time; v_we time;
begin
  select * into v_task from public.followup_tasks where id = p_task_id for update;
  if not found then raise exception 'TASK_NOT_FOUND'; end if;
  if v_task.status in ('done', 'failed', 'cancelled', 'skipped') then return v_task.status; end if;   -- already finished: a late duplicate report
  if p_call_id is not null and not exists (select 1 from public.calls where id = p_call_id and business_id = v_task.business_id) then raise exception 'TENANT_MISMATCH'; end if;
  if p_outcome not in ('rescheduled', 'wants_callback', 'declined', 'no_answer', 'voicemail', 'sms_sent', 'email_sent', 'failed') then
    raise exception 'BAD_OUTCOME';
  end if;

  if p_outcome in ('no_answer', 'voicemail', 'failed') and v_task.attempts < v_task.max_attempts then
    select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = v_task.business_id;
    if v_task.kind = 'no_show_follow_up' then   -- the automation's own window (default 09:00-19:00), on top of the hours
      select coalesce((a.trigger_config ->> 'window_start')::time, '09:00'), coalesce((a.trigger_config ->> 'window_end')::time, '19:00') into v_ws, v_we
        from public.automations a where a.business_id = v_task.business_id and a.trigger_type = 'no_show_follow_up' order by (a.status = 'active') desc limit 1;
    end if;
    update public.followup_tasks
       set status = 'pending', outcome = p_outcome, outcome_notes = p_notes,
           provider_call_id = coalesce(p_provider_call_id, provider_call_id),
           call_id = coalesce(p_call_id, call_id),
           due_at = /* zella_contact_window */ public.zella_contact_window(public.zella_contact_class(v_task.channel, v_task.kind), v_task.business_id, v_task.customer_id,
                      now() + make_interval(mins => greatest(5, coalesce(p_retry_in_minutes, 120))), null, v_ws, v_we),
           updated_at = now()
     where id = p_task_id;
    return 'retry_scheduled';
  end if;

  v_status := case when p_outcome = 'failed' then 'failed' else 'done' end;
  update public.followup_tasks
     set status = v_status, outcome = p_outcome, outcome_notes = p_notes,
         provider_call_id = coalesce(p_provider_call_id, provider_call_id),
         call_id = coalesce(p_call_id, call_id),
         completed_at = now(), updated_at = now()
   where id = p_task_id;

  if p_outcome = 'wants_callback' and coalesce(p_call_id, v_task.call_id) is not null then
    update public.calls
       set needs_human = true,
           escalation_reason = coalesce(nullif(p_notes, ''), 'Asked for a call back after a missed appointment'),
           escalated_at = now(), escalation_resolved_at = null, updated_at = now()
     where id = coalesce(p_call_id, v_task.call_id) and business_id = v_task.business_id;
  end if;
  return v_status;
end $function$;

-- ---- replaced: public.zella_handle_staff_unavailable(uuid,uuid,timestamp with time zone,timestamp with time zone,text)
CREATE OR REPLACE FUNCTION public.zella_handle_staff_unavailable(p_business_id uuid, p_staff_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_reason text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; v_alt text; v_n integer := 0; v_auto record; v_tz text; v_who text; v_staff_name text;
begin
  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = p_business_id;
  select name into v_staff_name from public.staff_members where id = p_staff_id;
  select x.* into v_auto from public.automations x where x.business_id = p_business_id and x.trigger_type = 'staff_unavailable' and x.status = 'active' limit 1;
  for a in select * from public.appointments ap
            where ap.business_id = p_business_id and ap.status in ('scheduled', 'confirmed') and coalesce(ap.booking_state, 'confirmed') = 'confirmed'
              and ap.start_time > now() and ap.start_time < p_to and ap.end_time > p_from
              and (p_staff_id is null or ap.staff_id = p_staff_id) and ap.conflict_note is null loop
    select string_agg(to_char(s.slot_start at time zone v_tz, 'Dy Mon DD HH12:MI AM') || coalesce(' with ' || s.staff_name, ''), '; ' order by s.slot_start) into v_alt
      from public.zella_available_slots(p_business_id, greatest(now(), p_from), greatest(now(), p_from) + interval '7 days',
             greatest(5, (extract(epoch from (a.end_time - a.start_time)) / 60)::int), null, 30, 3, a.id) s
     where s.slot_start >= p_to or s.slot_start + (a.end_time - a.start_time) <= p_from;
    select coalesce(nullif(trim(coalesce(c.first_name,'') || ' ' || coalesce(c.last_name,'')), ''), a.title) into v_who from public.customers c where c.id = a.customer_id;
    v_who := coalesce(v_who, a.title);
    update public.appointments set conflict_note = left(coalesce(v_staff_name, 'The team') || ' is unavailable' || coalesce(' (' || p_reason || ')', '') || '.', 200) where id = a.id;
    perform public.zella_create_task(p_business_id, a.customer_id, 'staff_unavailable', 'Reschedule ' || v_who || ': ' || coalesce(v_staff_name, 'staff') || ' is unavailable',
      'Appointment ' || to_char(a.start_time at time zone v_tz, 'Dy Mon DD HH12:MI AM') || '. ' || case when v_alt is null then 'No alternative found yet.' else 'Possible times: ' || v_alt || '.' end,
      'high', a.start_time - interval '1 day', null, 'automation', a.id);
    -- ask the customer only when the business enabled it; never move them without their confirmation
    if v_auto.id is not null and a.customer_id is not null and exists (select 1 from public.customers c where c.id = a.customer_id and not coalesce(c.do_not_contact, false) and public.zella_digits(c.phone) is not null) then
      insert into public.followup_tasks (business_id, customer_id, appointment_id, kind, channel, due_at, max_attempts)
      values (p_business_id, a.customer_id, a.id, 'reschedule_offer', case when v_auto.trigger_config ->> 'channel' = 'sms' then 'sms' else 'call' end, /* zella_contact_window */ public.zella_contact_window(public.zella_contact_class(case when v_auto.trigger_config ->> 'channel' = 'sms' then 'sms' else 'call' end, 'reschedule_offer'), p_business_id, a.customer_id, now()), 2) on conflict do nothing;
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n > 0 then
    perform public.zella_notify(p_business_id, 'staff_unavailable', v_n || (case when v_n = 1 then ' appointment is' else ' appointments are' end) || ' affected',
      coalesce(v_staff_name, 'Someone') || ' is unavailable. Review the tasks to rebook them.', 'warning', 'tasks', null);
  end if;
  return v_n;
end $function$;

-- ---- replaced: public.zella_appointment_after()
CREATE OR REPLACE FUNCTION public.zella_appointment_after()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}'::jsonb end; v_new jsonb := to_jsonb(new);
        v_time_changed boolean := tg_op = 'UPDATE' and new.start_time is distinct from old.start_time;
        v_status_changed boolean := tg_op = 'UPDATE' and new.status is distinct from old.status;
        v_state_changed boolean := tg_op = 'UPDATE' and coalesce(v_new ->> 'booking_state', '') is distinct from coalesce(v_old ->> 'booking_state', '');
        v_auto record; v_tz text; v_who text;
begin
  select coalesce(nullif(trim(coalesce(c.first_name,'') || ' ' || coalesce(c.last_name,'')), ''), new.title) into v_who from public.customers c where c.id = new.customer_id;
  v_who := coalesce(v_who, new.title);

  if tg_op = 'INSERT' then
    if new.status in ('scheduled', 'confirmed') then perform public.zella_replace_reminders(new.id, true, 'booked'); end if;
    return new;
  end if;

  if new.status in ('cancelled', 'no_show', 'completed') and v_status_changed then
    update public.appointment_reminders set status = 'cancelled', error = 'appointment_' || new.status where appointment_id = new.id and status = 'pending';
  end if;

  if new.status = 'cancelled' and v_status_changed then
    perform public.zella_notify(new.business_id, 'appointment_cancelled', 'Appointment cancelled', v_who || ' cancelled.' || coalesce(' ' || new.cancel_reason, ''), 'info', 'calendar', new.id);
    -- release the slot: offer it to people on the waitlist if the business turned that on
    perform public.zella_offer_slot(new.business_id, new.start_time, new.end_time, new.staff_id, new.customer_id);
  elsif new.status in ('scheduled', 'confirmed') and (v_time_changed or (v_status_changed and old.status in ('cancelled', 'no_show')) or (v_state_changed and new.booking_state = 'confirmed')) then
    perform public.zella_replace_reminders(new.id, v_time_changed or v_state_changed, case when v_time_changed then 'rescheduled' else 'booked' end);
    if v_time_changed then
      perform public.zella_notify(new.business_id, 'appointment_rescheduled', 'Appointment rescheduled', v_who || ' moved to a new time.', 'info', 'calendar', new.id);
      -- the old slot is free again
      if old.start_time > now() then perform public.zella_offer_slot(new.business_id, old.start_time, old.end_time, old.staff_id, new.customer_id); end if;
    end if;
  end if;

  -- post-appointment follow-up (feedback, thank you, maintenance reminder)
  if new.status = 'completed' and v_status_changed and new.customer_id is not null then
    select x.* into v_auto from public.automations x where x.business_id = new.business_id and x.trigger_type = 'post_appointment_follow_up' and x.status = 'active' limit 1;
    if v_auto.id is not null and exists (select 1 from public.customers c where c.id = new.customer_id and not coalesce(c.do_not_contact, false) and public.zella_digits(c.phone) is not null) then
      select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = new.business_id;
      insert into public.followup_tasks (business_id, customer_id, appointment_id, kind, channel, due_at, max_attempts)
      values (new.business_id, new.customer_id, new.id, 'post_appointment_follow_up', case v_auto.trigger_config ->> 'channel' when 'call' then 'call' when 'email' then (case when public.zella_valid_email((select x.email from public.customers x where x.id = new.customer_id)) then 'email' else 'sms' end) else 'sms' end /* zella_message_settings_fix */,
              /* zella_contact_window */ public.zella_contact_window(public.zella_contact_class(v_auto.trigger_config ->> 'channel', 'post_appointment_follow_up'), new.business_id, new.customer_id,
                now() + make_interval(hours => coalesce((v_auto.trigger_config ->> 'hours_after')::integer, 24))), 1) on conflict do nothing;
    end if;
  end if;
  return new;
end $function$;

-- ---- replaced: public.zella_queue_no_show_followup()
CREATE OR REPLACE FUNCTION public.zella_queue_no_show_followup()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_auto record;
  v_tz text;
  v_minutes integer;
  v_channel text;
  v_cust record;
begin
  if new.status is not distinct from old.status then
    return new;
  end if;

  -- No longer a no-show (rescheduled, marked done...): drop any waiting call.
  if old.status = 'no_show' and new.status <> 'no_show' then
    update public.followup_tasks
       set status = 'cancelled', outcome = coalesce(outcome, 'appointment_changed'),
           completed_at = now(), updated_at = now()
     where appointment_id = new.id and kind = 'no_show_follow_up' and status = 'pending';
    return new;
  end if;

  if new.status <> 'no_show' or new.customer_id is null then
    return new;
  end if;

  -- Only for businesses with this automation live ("active").
  select a.* into v_auto
    from public.automations a
   where a.business_id = new.business_id
     and a.trigger_type = 'no_show_follow_up'
     and a.status = 'active'
   limit 1;
  if not found then
    return new;
  end if;

  select c.phone, c.do_not_contact into v_cust from public.customers c where c.id = new.customer_id;
  if not found or coalesce(v_cust.do_not_contact, false) or nullif(trim(coalesce(v_cust.phone, '')), '') is null then
    return new;
  end if;

  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = new.business_id;
  v_minutes := coalesce((v_auto.trigger_config ->> 'minutes_after')::integer, 15);
  v_channel := case when v_auto.trigger_config ->> 'channel' = 'sms' then 'sms' else 'call' end;

  insert into public.followup_tasks (business_id, customer_id, appointment_id, kind, channel, due_at, max_attempts)
  values (
    new.business_id, new.customer_id, new.id, 'no_show_follow_up', v_channel,
    /* zella_contact_window */ public.zella_contact_window(public.zella_contact_class(v_channel, 'no_show_follow_up'), new.business_id, new.customer_id,
      now() + make_interval(mins => v_minutes), null,
      coalesce((v_auto.trigger_config ->> 'window_start')::time, '09:00'),
      coalesce((v_auto.trigger_config ->> 'window_end')::time, '19:00')
    ),
    coalesce((v_auto.trigger_config ->> 'max_attempts')::integer, 2)
  )
  on conflict do nothing;

  return new;
end;
$function$;

-- ---- replaced: public.zella_queue_quote_followups()
CREATE OR REPLACE FUNCTION public.zella_queue_quote_followups()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare q record; v_tz text; n integer := 0; c record; v_auto record;
begin
  for q in select * from public.quotes where status = 'issued' and next_follow_up_at is not null and next_follow_up_at <= now() for update skip locked loop
    if q.expires_at is not null and q.expires_at < now() then
      update public.quotes set status = 'expired', closed_at = now(), next_follow_up_at = null where id = q.id; continue;
    end if;
    select * into c from public.customers where id = q.customer_id;
    select a.* into v_auto from public.automations a where a.business_id = q.business_id and a.trigger_type = 'quote_follow_up' and a.status = 'active' limit 1;
    if c.id is null or coalesce(c.do_not_contact, false) or c.lead_stage in ('won', 'lost') or v_auto.id is null then
      update public.quotes set next_follow_up_at = null where id = q.id; continue;
    end if;
    if q.follow_ups_sent >= q.max_follow_ups then
      update public.quotes set next_follow_up_at = null where id = q.id;
      perform public.zella_create_task(q.business_id, q.customer_id, 'quote_review', 'Quote still open after ' || q.follow_ups_sent || ' follow-ups: ' || q.title, 'Decide whether to close it.', 'normal', now(), c.assigned_to, 'automation', q.id);
      continue;
    end if;
    select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = q.business_id;
    insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref)
    values (q.business_id, q.customer_id, 'quote_follow_up', case v_auto.trigger_config ->> 'channel' when 'call' then 'call' when 'email' then (case when public.zella_valid_email(c.email) then 'email' else 'sms' end) else 'sms' end /* zella_message_settings_fix */, /* zella_contact_window */ public.zella_contact_window(public.zella_contact_class(v_auto.trigger_config ->> 'channel', 'quote_follow_up'), q.business_id, q.customer_id, now()), 1, q.id);
    update public.quotes set follow_ups_sent = follow_ups_sent + 1, next_follow_up_at = now() + make_interval(days => q.follow_up_every_days) where id = q.id;
    n := n + 1;
  end loop;
  return n;
end $function$;

-- ---- replaced: public.zella_queue_lead_reactivation(integer)
CREATE OR REPLACE FUNCTION public.zella_queue_lead_reactivation(p_limit integer DEFAULT 25)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v_auto record; n integer := 0; v_tz text; v_days integer;
begin
  for v_auto in select * from public.automations a where a.trigger_type = 'lead_reactivation' and a.status = 'active' loop
    v_days := coalesce(coalesce((v_auto.trigger_config ->> 'days_inactive')::integer, (v_auto.trigger_config ->> 'inactive_days')::integer), 60);
    select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b
     where b.id = v_auto.business_id and b.suspended_at is null and b.cancelled_at is null;
    if v_tz is null then continue; end if;
    for c in select x.* from public.customers x
              where x.business_id = v_auto.business_id and not coalesce(x.do_not_contact, false) and (public.zella_digits(x.phone) is not null or (v_auto.trigger_config ->> 'channel' = 'email' and public.zella_valid_email(x.email)))
                and ((x.lead_stage = 'lost' and x.reactivate_after is not null and x.reactivate_after <= now())
                  or (x.lead_stage in ('new','contacted','qualified','unqualified') and coalesce(x.last_contacted_at, x.created_at) < now() - make_interval(days => v_days)))
                and not exists (select 1 from public.followup_tasks f where f.customer_id = x.id and f.kind = 'lead_reactivation' and f.created_at > now() - interval '90 days')
              limit greatest(1, least(coalesce(p_limit, 25), 100)) loop
      insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts)
      values (c.business_id, c.id, 'lead_reactivation', case v_auto.trigger_config ->> 'channel' when 'call' then 'call' when 'email' then 'email' else 'sms' end, /* zella_contact_window */ public.zella_contact_window(public.zella_contact_class(v_auto.trigger_config ->> 'channel', 'lead_reactivation'), c.business_id, c.id, now()), 1);
      update public.customers set reactivate_after = null where id = c.id and reactivate_after is not null;
      n := n + 1;
    end loop;
  end loop;
  return n;
end $function$;

-- ---- replaced: public.zella_offer_slot(uuid,timestamp with time zone,timestamp with time zone,uuid,uuid)
CREATE OR REPLACE FUNCTION public.zella_offer_slot(p_business_id uuid, p_start timestamp with time zone, p_end timestamp with time zone, p_staff_id uuid, p_exclude_customer uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_auto record; w record; v_n integer := 0; v_max integer; v_tz text; v_mins integer; v_due timestamptz;
begin
  select a.* into v_auto from public.automations a where a.business_id = p_business_id and a.trigger_type = 'waitlist_offer' and a.status = 'active' limit 1;
  if v_auto.id is null or p_start <= now() then return 0; end if;
  if not public.zella_channel_supported('waitlist_offer', v_auto.trigger_config ->> 'channel') then return 0; end if; /* zella_channel_review */
  v_max := coalesce((v_auto.trigger_config ->> 'offers')::integer, 1);
  v_mins := coalesce((v_auto.trigger_config ->> 'offer_minutes')::integer, 30);
  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = p_business_id and b.suspended_at is null and b.cancelled_at is null;
  if v_tz is null then return 0; end if;
  for w in
    select e.* from public.waitlist_entries e join public.customers c on c.id = e.customer_id
     where e.business_id = p_business_id and e.status = 'waiting'
       and (p_exclude_customer is null or e.customer_id <> p_exclude_customer)
       and (e.earliest_at is null or e.earliest_at <= p_start) and (e.latest_at is null or e.latest_at >= p_end)
       and (e.staff_id is null or p_staff_id is null or e.staff_id = p_staff_id)
       and e.duration_minutes <= extract(epoch from (p_end - p_start)) / 60
       and not coalesce(c.do_not_contact, false) and public.zella_digits(c.phone) is not null
     order by e.created_at for update of e skip locked
  loop
    exit when v_n >= v_max;   -- counted after the check below: an entry that can't be reached in time doesn't use up an offer
    /* zella_contact_window: a slot within 24 hours is offered at once, a later one in 09:00-19:00; the customer's night
       check on top. The time to answer counts from when the text can go; an offer that could only go after the slot
       starts is not made (the entry keeps waiting) */
    v_due := public.zella_contact_window(case when p_start <= now() + interval '24 hours' then 'offer' else 'service' end, p_business_id, w.customer_id, now());
    continue when v_due >= p_start;
    update public.waitlist_entries set status = 'offered', offered_start = p_start, offered_end = p_start + make_interval(mins => w.duration_minutes),
           offered_staff_id = p_staff_id, offer_expires_at = v_due + make_interval(mins => v_mins) where id = w.id;
    -- an earlier offer's text that is still waiting would carry this offer: it is cancelled (one text per offer)
    update public.followup_tasks set status = 'cancelled', outcome = 'offer_replaced', completed_at = now(), updated_at = now()
     where business_id = p_business_id and entity_ref = w.id and kind = 'waitlist_offer' and status = 'pending';
    -- the customer is only asked; nothing is reserved until they say yes
    insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref)
    values (p_business_id, w.customer_id, 'waitlist_offer', 'sms', v_due, 1, w.id);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $function$;

-- ---- replaced: public.zella_prepare_sms(uuid,uuid,text,jsonb,text)
CREATE OR REPLACE FUNCTION public.zella_prepare_sms(p_business_id uuid, p_customer_id uuid, p_template_key text, p_vars jsonb DEFAULT '{}'::jsonb, p_purpose text DEFAULT 'transactional'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  b public.businesses; c public.customers; t public.message_templates;
  v_body text; v_to text; v_digits text; v_raw text; kv record; v_hour int;
  v_live boolean := coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false);
  v_from text := nullif(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', '');
  v_purpose text := case when p_purpose = 'marketing' then 'marketing' else 'transactional' end;
begin
  select * into b from public.businesses where id = p_business_id;
  if not found then return jsonb_build_object('allowed', false, 'reason', 'unknown_business', 'live', v_live); end if;
  if b.suspended_at is not null or b.cancelled_at is not null then
    return jsonb_build_object('allowed', false, 'reason', 'business_not_available', 'live', v_live);
  end if;
  if public.zella_message_only(p_business_id) then return jsonb_build_object('allowed', false, 'reason', 'message_only', 'live', v_live); end if;   /* zella_live_switches */
  if not (public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'allow')::boolean then   /* zella_usage_enforcement */
    return jsonb_build_object('allowed', false, 'live', v_live, 'reason',   /* zella_message_gate_no_plan: say why */
      case when public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'reason' = 'no_active_plan' then 'no_active_plan' else 'allowance_used' end);
  end if;
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;
  if not found then return jsonb_build_object('allowed', false, 'reason', 'unknown_customer', 'live', v_live); end if;
  if not public.zella_can_contact(p_business_id, p_customer_id, 'sms', v_purpose) then
    return jsonb_build_object('allowed', false, 'reason', 'no_consent', 'live', v_live);
  end if;

  v_raw := coalesce(c.phone, '');
  v_digits := regexp_replace(v_raw, '\D', '', 'g');
  if v_raw like '+%' and length(v_digits) between 8 and 15 then v_to := '+' || v_digits;
  elsif length(v_digits) = 10 then v_to := '+1' || v_digits;
  elsif length(v_digits) = 11 and left(v_digits, 1) = '1' then v_to := '+' || v_digits;
  end if;
  if v_to is null then return jsonb_build_object('allowed', false, 'reason', 'no_valid_phone', 'live', v_live); end if;

  if v_purpose = 'marketing' and coalesce(public.zella_setting('sms_marketing_allowed', 'false'::jsonb) = 'true'::jsonb, false) = false then
    return jsonb_build_object('allowed', false, 'reason', 'sms_marketing_off', 'live', v_live);
  end if;
  /* zella_contact_window: marketing goes 09:00-19:00 on the business's clock, the customer's night check on top (COM-3);
     outside it the text is moved by zella_skip_followup_task, never dropped */
  if v_purpose = 'marketing' and public.zella_contact_next('marketing', p_business_id, p_customer_id, now()) is null then   /* AA26 */
    return jsonb_build_object('allowed', false, 'reason', 'no_allowed_time', 'live', v_live);
  end if;
  if v_purpose = 'marketing' and public.zella_contact_window('marketing', p_business_id, p_customer_id, now()) > now() then
    return jsonb_build_object('allowed', false, 'reason', 'outside_contact_hours', 'live', v_live,
      'retry_at', public.zella_contact_window('marketing', p_business_id, p_customer_id, now()));
  end if;

  select * into t from public.zella_resolve_template(p_business_id, p_template_key, 'sms', 'en-US');
  if t.id is null then return jsonb_build_object('allowed', false, 'reason', 'no_template', 'live', v_live); end if;

  v_body := t.body;
  v_body := replace(v_body, '{{first_name}}', coalesce(nullif(trim(c.first_name), ''), 'there'));
  v_body := replace(v_body, '{{business}}', b.name);
  for kv in select key, value from jsonb_each_text(coalesce(p_vars, '{}'::jsonb)) loop
    v_body := replace(v_body, '{{' || kv.key || '}}', left(kv.value, 200));
  end loop;
  /* zella_caller_verification: every booking confirmation and reminder shows the confirmation code */
  v_raw := public.zella_code_sentence(p_template_key, t.body, p_vars);
  if v_raw is not null then
    v_body := case when position(' Reply STOP' in v_body) > 0 then regexp_replace(v_body, ' Reply STOP', ' ' || v_raw || ' Reply STOP') else v_body || ' ' || v_raw end;
  end if;
  if v_body ~ '\{\{[^}]*\}\}' then
    return jsonb_build_object('allowed', false, 'reason', 'unfilled_placeholder', 'live', v_live);
  end if;

  return jsonb_build_object('allowed', true, 'reason', null, 'live', v_live, 'to', v_to, 'from', v_from,
    'body', v_body, 'template_id', t.id, 'template_version', t.version, 'purpose', v_purpose);
end $function$;

-- ---- replaced: public.zella_skip_followup_task(uuid,text)
CREATE OR REPLACE FUNCTION public.zella_skip_followup_task(p_task_id uuid, p_reason text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform 1 from public.followup_tasks t where t.id = p_task_id for update;   -- overlapping reports wait here: one staff task, one outcome
  if p_reason = 'outside_contact_hours' and exists (select 1 from public.followup_tasks t where t.id = p_task_id and t.status = 'in_progress'
       and public.zella_contact_next(public.zella_contact_class(t.channel, t.kind), t.business_id, t.customer_id, now()) is null) then
    p_reason := 'no_allowed_time';   -- no later time would fit either (AA26)
  end if;
  if p_reason = 'no_allowed_time' then   /* AA26: one staff task, then skipped below */
    perform public.zella_contact_no_time(t.business_id, t.customer_id, t.id, replace(t.kind, '_', ' ')) from public.followup_tasks t where t.id = p_task_id and t.status = 'in_progress';
  end if;
  if p_reason = 'outside_contact_hours' then   /* zella_contact_window: moved to its next allowed time, never dropped (AUT-4) */
    update public.followup_tasks t
       set status = 'pending', claimed_at = null, attempts = greatest(t.attempts - 1, 0), updated_at = now(),
           due_at = greatest(now() + interval '1 minute', public.zella_contact_window(public.zella_contact_class(t.channel, t.kind), t.business_id, t.customer_id, now()))
     where t.id = p_task_id and t.status = 'in_progress';
    if not found then return 'not_in_progress'; end if;
    return 'moved';
  end if;
  update public.followup_tasks
     set status = 'skipped', outcome = left(coalesce(p_reason, 'skipped'), 100), completed_at = now(), updated_at = now()
   where id = p_task_id and status = 'in_progress';
  if not found then return 'not_in_progress'; end if;
  return 'skipped';
end $function$;


do $$   -- the planner keeps the owner and the grants it had before it was dropped (a drop loses both)
declare r record; g record; f regprocedure := 'public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)'::regprocedure;
begin
  if to_regclass('pg_temp.zella_plan_acl') is null then return; end if;
  select * into r from pg_temp.zella_plan_acl limit 1;
  if r.owner is null then return; end if;
  execute format('alter function %s owner to %s', f, r.owner);
  execute format('revoke all on function %s from public', f);
  for g in select distinct a.grantee from pg_proc p, aclexplode(p.proacl) a where p.oid = f and a.grantee <> 0 loop
    execute format('revoke all on function %s from %s', f, g.grantee::regrole);
  end loop;
  for g in select a.grantee, a.privilege_type from aclexplode(coalesce(r.acl, acldefault('f', r.ownerid))) a loop
    execute format('grant %s on function %s to %s', g.privilege_type, f, case when g.grantee = 0 then 'public' else g.grantee::regrole::text end);
  end loop;
end $$;
do $$
declare s text;
begin
  for s in select unnest(array['public.zella_subject_time_zone(uuid,uuid)', 'public.zella_contact_class(text,text)', 'public.zella_contact_next(text,uuid,uuid,timestamp with time zone,uuid,time without time zone,time without time zone)', 'public.zella_contact_window(text,uuid,uuid,timestamp with time zone,uuid,time without time zone,time without time zone)', 'public.zella_contact_no_time(uuid,uuid,uuid,text)', 'public.zella_reminder_plan(timestamp with time zone,timestamp with time zone,numeric[],text,text)']) loop
    execute format('revoke all on function %s from public, anon, authenticated', s::regprocedure);
  end loop;
end $$;

do $$   -- owner decision D-258: the two versions kept aside above go in place of the full versions, checked
declare r record;
begin
  for r in select * from zella_contact_window_keep loop
    execute r.def;
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.want then
      raise exception 'VERSION_MISMATCH: % did not become this file''s version; nothing changed', r.sig;
    end if;
  end loop;
end $$;

commit;
