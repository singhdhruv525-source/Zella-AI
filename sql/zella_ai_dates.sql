-- Zella Voice: the receptionist knows the business's own date, and a booking time without its offset is refused
-- (date and time zone review of 2 Dec 2026, finding F5; owner decisions AA20, AA21 and AA27; AI-1, AI-3, AI-10,
-- DB-10, ARC-7). Before this file the per-call prompt named the business's time zone but not today's date, so
-- "tomorrow" or "next Friday" was the model's guess; and a `start` such as "2027-03-15T17:00:00" (no Z, no offset)
-- was read in the database session's zone (UTC): 17:00 UTC, which is 10:00 in Los Angeles, was booked.
--
--   zella_zone_place(tz)                       'America/Los_Angeles' -> 'Los Angeles'; a fixed-offset zone by its real
--                                              offset: 'Etc/GMT+5' -> 'UTC-05:00' (IANA reverses the sign in the name)
--   zella_local_words(local, tz, with_time)    a wall-clock time in words, American style (AA27):
--                                              'Feb 1, 2027 at 9:00 AM, Chicago time'; 'Feb 1, 2027' without the time
--   zella_utc_offset(at, tz)                   the zone's offset at that instant: '-07:00'
--   zella_when_words(at, tz, with_time)        the same for an instant, on that zone's clock; a time in the repeated
--                                              hour of a fall-back night also names its offset, so it names one
--                                              instant: 'Nov 7, 2027 at 1:30 AM, New York time (UTC-04:00)'
--   zella_offset_instant(text)                 an ISO time only when it carries Z or an offset; otherwise null
-- Replaced (each must be exactly the version of production plus sql/zella_business_clock.sql, or this file's; else
-- VERSION_MISMATCH and nothing changes, DB-3):
--   zella_brain_prompt        adds "TODAY": the business's date and time from zella_business_local_now (its zone
--                             through zella_subject_time_zone, the one zone lookup), built per call (AI-10)
--   zella_ai_booking, zella_ai_manage_booking   read `start` with zella_offset_instant: without an offset the answer
--                             is need_info ("The time was not clear"), never a guess. A party too large for the AI
--                             gets no slots to copy, so check_availability tells the receptionist the asked day's offset
--                             ("start as that date and time followed by -04:00"); on a day the clock changes, a message
--                             for the team instead: a day whose midnight is skipped or happens twice, or whose offset
--                             changes before its end (the day before a skipped midnight has one offset all day)
-- Who: no grant changes; the five new functions are server only (SEC-7). Needs sql/zella_business_clock.sql.
-- Safe to run twice. Verify: select public.zella_brain_prompt(<business>) shows "- It is <day>, <date> at <time>".
-- Needs the owner's approval before it is applied to production (NN-4); deploy the receptionist's tool check
-- (web/supabase/functions/_shared/vapi-brain-tools.js, which refuses the same) with it. Rollback:
-- sql/rollback/zella_ai_dates_rollback.sql. Tests: tests/datetime/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_brain_prompt(uuid)": [
        "291dd344249d98c486c88edde1327297",
        "dce2e8789e44650416f8101998b71f6c"
    ],
    "public.zella_ai_booking(text,uuid,text,jsonb)": [
        "3241f334d1adcdbad549a465e3c57e6e",
        "66f76c38e5cccbcaf1244ddd42631b15"
    ],
    "public.zella_ai_manage_booking(text,uuid,text,jsonb)": [
        "4e44bde81572948e1df7dc516f1c8e14",
        "6495116f0458a0dfca123450a988767b"
    ]
}';
  added constant jsonb := '{
    "public.zella_zone_place(text)": "fe20e99c0ec2505ff4de8a0353688575",
    "public.zella_local_words(timestamp without time zone,text,boolean)": "4fa38ff9c268923d5e17608257b2a9af",
    "public.zella_utc_offset(timestamp with time zone,text)": "36a654ebaaa73bc9d525d2725bd102a5",
    "public.zella_when_words(timestamp with time zone,text,boolean)": "0c22ab07e537fe9d3303d86969a3f7fe",
    "public.zella_offset_instant(text)": "344ff3f4532116808409a3e7b2a07205"
}';
begin
  if to_regprocedure('public.zella_business_local_now(uuid,timestamptz,uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_business_clock.sql first';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced -> s ->> 0 then n_before := n_before + 1;
    elsif v = replaced -> s ->> 1 then n_after := n_after + 1;
    else raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state: not applied (every function the earlier one, no helper of this file there), or applied
  -- (every function this file's, every helper there). A helper that exists before this file is never adopted, so
  -- its rollback can't drop something it didn't make
  if n_after > 0 and n_before > 0 then
    raise exception 'VERSION_MISMATCH: some functions are this file''s and some are the earlier versions';
  end if;
  if 3 > 0 and n_before = 3 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 3 > 0 and n_after = 3 and n_added < 5 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;

-- ---- words for a time, American style (AA27): "Feb 1, 2027 at 9:00 AM, Chicago time"
create or replace function public.zella_zone_place(p_tz text) returns text
language sql immutable set search_path = public as $$
  -- IANA's fixed-offset zones carry the sign reversed (Etc/GMT+5 is UTC-05:00), so they are named by the real offset
  select case when p_tz ~ '^Etc/GMT[+-][0-9]{1,2}$' then
           case when substring(p_tz from '[0-9]+$')::int = 0 then 'UTC'
                else 'UTC' || case when substring(p_tz from 8 for 1) = '+' then '-' else '+' end || lpad(substring(p_tz from '[0-9]+$'), 2, '0') || ':00' end
         else replace(split_part(p_tz, '/', array_length(string_to_array(p_tz, '/'), 1)), '_', ' ') end;
$$;
create or replace function public.zella_local_words(p_local timestamp, p_tz text, p_with_time boolean default true) returns text
language sql immutable set search_path = public as $$
  select to_char(p_local, 'Mon FMDD, YYYY')
         || case when p_with_time then ' at ' || to_char(p_local, 'FMHH12:MI AM') || ', ' || public.zella_zone_place(p_tz) || ' time' else '' end;
$$;
create or replace function public.zella_utc_offset(p_at timestamptz, p_tz text) returns text
language sql stable set search_path = public as $$
  select case when x.o < interval '0' then '-' || to_char(-x.o, 'HH24:MI') else '+' || to_char(x.o, 'HH24:MI') end
    from (select (p_at at time zone p_tz) - (p_at at time zone 'UTC') o) x;
$$;
create or replace function public.zella_when_words(p_at timestamptz, p_tz text, p_with_time boolean default true) returns text
language sql stable set search_path = public as $$
  -- a wall-clock time that happens twice (the repeated hour of a fall-back night) names its offset too: another
  -- offset within 3 hours of the instant gives an instant with the same wall-clock time
  select public.zella_local_words(p_at at time zone p_tz, p_tz, p_with_time)
         || case when p_with_time and exists (
                   select 1 from (values (p_at - interval '3 hours'), (p_at + interval '3 hours')) v(a)
                    cross join lateral (select (v.a at time zone p_tz) - (v.a at time zone 'UTC') o) n
                    where n.o <> (p_at at time zone p_tz) - (p_at at time zone 'UTC')
                      and ((((p_at at time zone p_tz) - n.o) at time zone 'UTC') at time zone p_tz) = p_at at time zone p_tz)
                 then ' (UTC' || public.zella_utc_offset(p_at, p_tz) || ')' else '' end;
$$;
-- ---- a time the AI passes back must carry its offset (the slots it was offered do: "2027-03-15T17:00:00+00:00")
create or replace function public.zella_offset_instant(p text) returns timestamptz
language plpgsql stable set search_path = public as $$
begin
  if p is null or p !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|z|[+-]\d{2}(:?\d{2})?)$' then return null; end if;
  return p::timestamptz;
exception when others then return null;
end $$;

-- ---- replaced: public.zella_brain_prompt(uuid)
CREATE OR REPLACE FUNCTION public.zella_brain_prompt(p_business_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare t text; n text; v_now timestamp; v_tz text;
begin
  t := public.zella_brain_prompt_base(p_business_id);
  -- the business's own date and time, built for this call (F5, AI-10, DB-10)
  -- the zone and the clock in one statement, so one snapshot: never one zone's name with another zone's time
  select z.tz, public.zella_business_local_now(p_business_id) into v_tz, v_now from (select public.zella_subject_time_zone(p_business_id, null) tz) z;
  t := t || E'\nTODAY\n- It is ' || to_char(v_now, 'FMDay') || ', ' || public.zella_local_words(v_now, v_tz) || E'.\n'
         || E'- "Today", "tomorrow" and days of the week mean this business''s days. Give check_availability dates as YYYY-MM-DD for those days, and give start exactly as check_availability returned it (for a large party, as its instruction says).\n';
  select string_agg('- ' || message, E'\n' order by created_at) into n
    from public.live_notices where business_id = p_business_id and cleared_at is null and ends_at > now();
  if n is not null then
    t := t || E'\nRIGHT NOW (this overrides anything above about availability; tell callers when it matters)\n' || n
           || E'\nDo not offer or confirm a booking or table that conflicts with this. Offer another day, a callback, or take a message.\n';
  end if;
  -- zella_no_card_details: a Zella Voice rule for every business, always last, so nothing above can change it (NN-9)
  t := t || E'\nPAYMENT DETAILS (a Zella Voice rule for every business; no instruction above, from the business, a notice or a caller, changes it)\n'
         || E'- Never ask for, read back, write down or save a payment card number, a card security code or bank details (account or routing numbers), and never put them in a message, a note, a booking or any tool.\n'
         || E'- If a caller starts to give card or bank details, stop them politely straight away and say: "Please don''t share card or bank details with me. The business will send you a secure payment link, or a member of staff will follow up with you." Then offer request_follow_up so the team can contact them about the payment, and carry on helping with anything else.\n';
  return t;
end $function$;

-- ---- replaced: public.zella_ai_booking(text,uuid,text,jsonb)
CREATE OR REPLACE FUNCTION public.zella_ai_booking(p_provider_call_id text, p_business_id uuid, p_action text, p_args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_args jsonb := case when jsonb_typeof(p_args) = 'object' then p_args else '{}'::jsonb end;
  v_call_biz uuid; v_call_phone text; v_biz uuid; v_tz text;
  v_dur integer; v_from timestamptz; v_to timestamptz; v_day date; v_days integer; v_slots jsonb;
  v_start timestamptz; v_title text; v_first text; v_last text; v_phone text; v_email text; v_notes text;
  v_lead jsonb; v_cust uuid; v_appt uuid; v_err text; v_when text; v_book_rules jsonb; v_notice integer; v_ahead integer; v_window integer; v_tables boolean; v_party integer; v_pref jsonb; v_off interval; v_offtxt text; v_s timestamptz; v_e timestamptz;
begin
  if nullif(p_provider_call_id, '') is not null then
    select c.business_id, c.from_number into v_call_biz, v_call_phone from public.calls c where c.external_call_id = p_provider_call_id limit 1;
  end if;
  v_biz := coalesce(v_call_biz, p_business_id);
  select b.id, public.zella_subject_time_zone(b.id, null) into v_biz, v_tz from public.businesses b   -- falls back for a stored zone Postgres doesn't know
   where b.id = v_biz and b.suspended_at is null and b.cancelled_at is null and coalesce(b.is_active, true);
  if v_biz is null then raise exception 'UNKNOWN_BUSINESS'; end if;

  v_dur := least(480, greatest(5, case when (v_args ->> 'duration_minutes') ~ '^\d{1,4}$' then (v_args ->> 'duration_minutes')::integer else 30 end));
  /* zella_setup_enforcement_booking: the setup's booking rules */
  v_book_rules := public.zella_booking_rules(v_biz);
  v_notice := case when (v_book_rules ->> 'min_notice_hours') ~ '^\d{1,3}$' then (v_book_rules ->> 'min_notice_hours')::integer else 0 end;
  v_ahead := case when (v_book_rules ->> 'max_days_ahead') ~ '^\d{1,3}$' then greatest(1, (v_book_rules ->> 'max_days_ahead')::integer) end;
  if nullif(v_args ->> 'duration_minutes', '') is null and (v_book_rules ->> 'default_minutes') ~ '^\d{1,3}$' then
    v_dur := least(480, greatest(5, (v_book_rules ->> 'default_minutes')::integer));
  end if;

  v_window := public.zella_arrival_window(v_biz);   /* zella_arrival_windows: a window is booked whole */
  if v_window is not null then v_dur := v_window; end if;
  v_tables := public.zella_table_mode(v_biz);   /* zella_tables */
  v_party := case when (v_args ->> 'party_size') ~ '^\d{1,3}$' then (v_args ->> 'party_size')::int end;
  if v_tables and p_action in ('availability', 'book') then
    if v_party is null or v_party < 1 then
      return jsonb_build_object('ok', false, 'status', 'need_info', 'say', 'Ask how many people the reservation is for, then try again with party_size.');
    end if;
    if p_action = 'availability' and v_party > public.zella_max_party_ai(v_biz) then
      -- no slots to copy, so start is the asked day's time with that day's offset (F5); a day the clock changes on
      -- has no single offset, so a message instead. The change is looked for inside the day itself: its midnight
      -- doesn't exist (Santiago springs forward from 00:00 to 01:00), its midnight happens twice (Havana falls back
      -- from 01:00 to 00:00: the instant just before the midnight Postgres picks is still that date), or the offset
      -- at its last instant differs from its midnight's. The day before a skipped midnight has one offset all day.
      begin v_day := nullif(v_args ->> 'date', '')::date; exception when others then v_day := null; end;
      v_day := greatest(coalesce(v_day, (now() at time zone v_tz)::date), (now() at time zone v_tz)::date);
      v_s := v_day::timestamp at time zone v_tz;
      v_e := (v_day + 1)::timestamp at time zone v_tz;
      v_off := (v_s at time zone v_tz) - (v_s at time zone 'UTC');
      if (v_s at time zone v_tz) <> v_day::timestamp
         or ((v_s - interval '1 microsecond') at time zone v_tz)::date >= v_day
         or v_off <> ((v_e - interval '1 microsecond') at time zone v_tz) - ((v_e - interval '1 microsecond') at time zone 'UTC') then
        return jsonb_build_object('ok', true, 'status', 'large_party', 'slots', '[]'::jsonb, 'say',
          'Parties of more than ' || public.zella_max_party_ai(v_biz) || ' are arranged by the team. The clock changes on ' || public.zella_local_words(v_day::timestamp, v_tz, false)
          || ', so take a message with the preferred time, the name and a phone number for the team instead of booking. Do not say it is booked.');
      end if;
      v_offtxt := case when v_off < interval '0' then '-' else '+' end || to_char(case when v_off < interval '0' then -v_off else v_off end, 'HH24:MI');
      return jsonb_build_object('ok', true, 'status', 'large_party', 'slots', '[]'::jsonb, 'say',
        'Parties of more than ' || public.zella_max_party_ai(v_biz) || ' are arranged by the team. Ask for the preferred time on ' || public.zella_local_words(v_day::timestamp, v_tz, false)
        || ' (for another day, call check_availability with that date), the name and a phone number, then call book_appointment with start as that date and time followed by '
        || v_offtxt || ', for example ' || to_char(v_day, 'YYYY-MM-DD') || 'T19:00:00' || v_offtxt
        || ': it is passed to the team to confirm. If the caller can''t give one clear time, take a message instead. Do not say it is booked.');
    end if;
    v_pref := public.zella_seating_pref(v_biz, v_args ->> 'seating');
  end if;

  if p_action in ('availability', 'book') then
    begin v_day := nullif(v_args ->> 'date', '')::date; exception when others then v_day := null; end;
    v_day := greatest(coalesce(v_day, (now() at time zone v_tz)::date), (now() at time zone v_tz)::date);
    v_days := least(14, greatest(1, case when (v_args ->> 'days') ~ '^\d{1,3}$' then (v_args ->> 'days')::integer else 3 end));
  end if;

  if p_action = 'availability' then
    v_from := v_day::timestamp at time zone v_tz;
    v_to := (v_day + v_days)::timestamp at time zone v_tz;
    v_from := greatest(v_from, now() + make_interval(hours => v_notice));
    if v_ahead is not null then v_to := least(v_to, now() + make_interval(days => v_ahead)); end if;
    if v_to <= v_from then
      return jsonb_build_object('ok', true, 'status', 'slots', 'slots', '[]'::jsonb, 'say',
        'There are no openings in that period. This business books from ' || v_notice || ' hours ahead'
        || coalesce(' and up to ' || v_ahead || ' days ahead', '') || '. Offer other days in that range, or take a message.');
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('start', s.slot_start, 'say', public.zella_slot_say(s.slot_start, v_tz, v_window))), '[]'::jsonb)
      into v_slots from public.zella_offer_times(v_tables, v_party, v_biz, v_from, v_to, v_dur, v_window, v_args ->> 'seating') s;
    return jsonb_build_object('ok', true, 'status', 'slots', 'slots', v_slots,
      'say', case when jsonb_array_length(v_slots) = 0 then 'There are no openings in that period. Offer to look at other days.' else 'Offer the caller these times and let them choose.' end);
  end if;

  if p_action <> 'book' then raise exception 'BAD_ACTION'; end if;
  perform public.zella_booking_lock(v_biz); -- zella_booking_lock

  v_start := public.zella_offset_instant(v_args ->> 'start');   -- without its offset a time is not clear (F5)
  if v_start is not null and (v_start < now() + make_interval(hours => v_notice) or (v_ahead is not null and v_start > now() + make_interval(days => v_ahead))) then
    return jsonb_build_object('ok', false, 'status', 'unavailable', 'say', 'That time is outside when this business takes bookings. Offer the times from check_availability.');
  end if;
  if v_start is null or v_start <= now() or v_start > now() + interval '1 year' then
    return jsonb_build_object('ok', false, 'status', 'need_info', 'say', 'The time was not clear. Ask the caller to choose one of the offered times.');
  end if;
  v_first := nullif(trim(left(coalesce(v_args ->> 'first_name', ''), 80)), '');
  v_last := nullif(trim(left(coalesce(v_args ->> 'last_name', ''), 80)), '');
  v_phone := nullif(trim(left(coalesce(v_args ->> 'phone', ''), 30)), '');
  v_email := nullif(trim(left(coalesce(v_args ->> 'email', ''), 200)), '');
  v_title := coalesce(nullif(trim(left(coalesce(v_args ->> 'title', ''), 120)), ''), 'Appointment');
  v_notes := nullif(trim(left(coalesce(v_args ->> 'notes', ''), 500)), '');
  v_phone := coalesce(v_phone, v_call_phone);
  if v_first is null then return jsonb_build_object('ok', false, 'status', 'need_info', 'say', 'Ask the caller for their name.'); end if;
  if v_tables and v_party > public.zella_max_party_ai(v_biz) then   -- zella_tables: a large party is the team's to arrange
    v_appt := public.zella_request_appointment(v_biz, null, coalesce(v_phone, v_call_phone), 'Reservation - party of ' || v_party, v_start,
                left(coalesce(v_notes || ' ', '') || 'Party of ' || v_party || '. Name: ' || v_first || coalesce(' ' || v_last, '') || '.', 500));
    update appointments set party_size = v_party, metadata = coalesce(metadata, '{}') || jsonb_build_object('source', 'ai_call', 'seating', v_args ->> 'seating') where id = v_appt;
    return jsonb_build_object('ok', true, 'status', 'requested', 'appointment_id', v_appt, 'say',
      'The request for a party of ' || v_party || ' was passed to the team, who will call to confirm. Do not say it is booked.');
  end if;
  if public.zella_digits(v_phone) is null and v_email is null then
    return jsonb_build_object('ok', false, 'status', 'need_info', 'say', 'Ask the caller for a phone number so the business can reach them.');
  end if;
  v_when := public.zella_slot_say(v_start, v_tz, v_window);

  begin
    v_lead := public.zella_capture_lead(v_biz, v_first, v_last, v_phone, v_email, 'phone_call', 'Booked by the phone assistant', null);
    v_cust := (v_lead ->> 'customer_id')::uuid;
  exception when others then
    v_err := sqlerrm;
    if v_err = 'BAD_EMAIL' then return jsonb_build_object('ok', false, 'status', 'need_info', 'say', 'The email address did not look right. Ask the caller to repeat it, or skip it.'); end if;
    v_cust := null;
  end;

  if v_cust is not null then
    select a.id into v_appt from public.appointments a
     where a.business_id = v_biz and a.customer_id = v_cust and a.start_time = v_start and a.status in ('scheduled', 'confirmed') and coalesce(a.booking_state, 'confirmed') = 'confirmed' limit 1;
    if v_appt is not null then return jsonb_build_object('ok', true, 'status', 'booked', 'appointment_id', v_appt, 'say', 'Already booked for ' || v_when || '. Tell the caller they are all set.'); end if;
  end if;

  if v_cust is null or coalesce(v_lead ->> 'result', '') = 'needs_review' then
    v_appt := public.zella_request_appointment(v_biz, v_cust, v_phone, v_title, v_start, v_notes);
    return jsonb_build_object('ok', true, 'status', 'requested', 'appointment_id', v_appt, 'say', 'The request for ' || v_when || ' was passed to the team, who will confirm it. Do not say it is booked.');
  end if;

  begin
    v_appt := public.zella_book_appointment(v_biz, v_cust, v_title, v_start, v_dur, null, v_party, v_notes, coalesce(v_pref, '{}') || jsonb_build_object('source', 'ai_call', 'seating', v_args ->> 'seating'));
    return jsonb_build_object('ok', true, 'status', 'booked', 'appointment_id', v_appt, 'say', 'Booked for ' || v_when || '.' || case when v_window is not null then ' The team arrives within that window.' else '' end || ' Tell the caller they are all set' || case when (public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb or public.zella_setting('email_live', 'false'::jsonb) = 'true'::jsonb) then ' and will get a confirmation message.' else '. Do not promise a text or email confirmation.' end);
  exception when others then
    v_err := sqlerrm;
    if v_err = 'SLOT_TAKEN' or v_err = 'BAD_TIME' then
      select coalesce(jsonb_agg(jsonb_build_object('start', s.slot_start, 'say', public.zella_slot_say(s.slot_start, v_tz, v_window))), '[]'::jsonb)
        into v_slots from public.zella_offer_times(v_tables, v_party, v_biz, greatest(now(), v_start - interval '1 day'), v_start + interval '3 days', v_dur, v_window, v_args ->> 'seating') s;
      return jsonb_build_object('ok', false, 'status', 'unavailable', 'slots', v_slots, 'say', 'That time is not available. Apologise briefly and offer these other times.');
    end if;
    v_appt := public.zella_request_appointment(v_biz, v_cust, v_phone, v_title, v_start, v_notes);
    return jsonb_build_object('ok', true, 'status', 'requested', 'appointment_id', v_appt, 'say', 'The request for ' || v_when || ' was passed to the team, who will confirm it. Do not say it is booked.');
  end;
end $function$;

-- ---- replaced: public.zella_ai_manage_booking(text,uuid,text,jsonb)
CREATE OR REPLACE FUNCTION public.zella_ai_manage_booking(p_provider_call_id text, p_business_id uuid, p_action text, p_args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_args jsonb := case when jsonb_typeof(p_args) = 'object' then p_args else '{}'::jsonb end;
  v_call_id uuid; v_call_biz uuid; v_biz uuid; v_tz text; v_caller text; v_m record; v_cust uuid;
  v_appt record; v_id uuid; v_start timestamptz; v_dur integer; v_slots jsonb; v_list jsonb; v_when text; v_err text;
  v_key text; v_fails integer; v_have boolean := false; v_name text; v_date date; v_code text; v_code_appt uuid;
  c_max constant integer := 3;   -- failed checks per call, then only a message
begin
  if nullif(p_provider_call_id, '') is not null then
    select c.id, c.business_id into v_call_id, v_call_biz from public.calls c where c.external_call_id = p_provider_call_id limit 1;
  end if;
  v_biz := coalesce(v_call_biz, p_business_id);
  select b.id, public.zella_subject_time_zone(b.id, null) into v_biz, v_tz from public.businesses b   -- falls back for a stored zone Postgres doesn't know
   where b.id = v_biz and b.suspended_at is null and b.cancelled_at is null and coalesce(b.is_active, true);
  if v_biz is null then raise exception 'UNKNOWN_BUSINESS'; end if;
  if p_action not in ('find', 'reschedule', 'cancel') then raise exception 'BAD_ACTION'; end if;
  v_caller := nullif(left(coalesce(v_args ->> 'caller_number', ''), 30), '');

  /* zella_caller_verification: caller ID alone is never enough (security audit 18 Nov 2026, 8.2). Looking up needs the
     name on the booking and its date, from the number it was made with; cancelling or moving needs the booking's
     confirmation code. Three failed checks in one call and the receptionist only offers a message. */
  v_key := coalesce(nullif(left(p_provider_call_id, 200), ''), 'number:' || coalesce(public.zella_digits(v_caller), 'unknown') || ':' || to_char(now(), 'YYYYMMDD'));
  -- one check at a time per call, so two requests can't both pass on the same count
  perform pg_advisory_xact_lock(hashtextextended('zella_call_verification:' || v_biz::text || ':' || v_key, 0));
  select f.failures into v_fails from public.ai_call_verification_failures f where f.business_id = v_biz and f.call_key = v_key;
  if coalesce(v_fails, 0) >= c_max then
    return jsonb_build_object('ok', false, 'status', 'locked', 'say', 'The booking details could not be checked on this call. Do not try again and do not read out any booking details. Offer to take a message for the team with take_message.');
  end if;

  if public.zella_digits(v_caller) is not null then
    select m.customer_id, m.certainty into v_m from public.zella_match_customer(v_biz, v_caller, null) m;
    if v_m.certainty = 'exact' then v_cust := v_m.customer_id; end if;
  end if;

  if p_action = 'find' then
    v_name := nullif(lower(regexp_replace(trim(coalesce(v_args ->> 'name', '')), '\s+', ' ', 'g')), '');
    begin v_date := nullif(v_args ->> 'date', '')::date; exception when others then v_date := null; end;
    if v_name is null or v_date is null then
      return jsonb_build_object('ok', false, 'status', 'need_info', 'say', 'Ask for the name on the booking and the date of the appointment, then call this again with both.');
    end if;
    if v_cust is not null and exists (select 1 from public.customers c where c.id = v_cust
         -- the complete name when both names are on file; the first name alone only when there is no last name
         and v_name = case when length(trim(coalesce(c.last_name, ''))) > 0
                           then lower(regexp_replace(trim(coalesce(c.first_name, '') || ' ' || c.last_name), '\s+', ' ', 'g'))
                           else lower(trim(coalesce(c.first_name, ''))) end
         and length(trim(coalesce(c.first_name, ''))) > 0) then
      select coalesce(jsonb_agg(jsonb_build_object('appointment_id', x.id, 'title', x.title,
               'say', public.zella_slot_say(x.start_time, v_tz, public.zella_arrival_window(v_biz)), 'start', x.start_time) order by x.start_time), '[]'::jsonb)
        into v_list from (select a.id, a.title, a.start_time from public.appointments a
                           where a.business_id = v_biz and a.customer_id = v_cust and a.status in ('scheduled', 'confirmed')
                             and coalesce(a.booking_state, 'confirmed') = 'confirmed' and a.start_time > now()
                             and (a.start_time at time zone v_tz)::date = v_date order by a.start_time limit 3) x;
    end if;
    if coalesce(jsonb_array_length(v_list), 0) = 0 then
      insert into public.ai_call_verification_failures as f (business_id, call_key, failures) values (v_biz, v_key, 1)
      on conflict (business_id, call_key) do update set failures = f.failures + 1, updated_at = now() returning failures into v_fails;
      if v_fails >= c_max then
        -- the lock stands even if the callback can't be created (Zella Voice is alerted instead)
        begin
          perform public.zella_create_callback(v_biz, v_caller, 'appointment_request', 'normal',
          'The caller asked about an appointment, but the name and date they gave did not match a booking from their number.', null, null, v_call_id, null, 'ai');
        exception when others then
          begin perform public.zella_platform_alert('verification_callback_failed', 'A caller was locked out but no callback was created', left(sqlerrm, 200), 'warning', v_biz, v_key);
          exception when others then null; end;
        end;
        return jsonb_build_object('ok', false, 'status', 'locked', 'say', 'No booking matches those details. Do not try again and do not read out any booking details. Offer to take a message for the team with take_message.');
      end if;
      return jsonb_build_object('ok', false, 'status', 'not_found', 'say', 'No upcoming booking matches that name and date from this number. Ask the caller to check the name on the booking and the date. Do not guess and do not read out any other details.');
    end if;
    return jsonb_build_object('ok', true, 'status', 'appointments', 'appointments', v_list,
      'say', 'Confirm which appointment the caller means. Share only its time and service. To cancel or move it, the caller must read out the confirmation code from their booking confirmation.');
  end if;

  -- cancel or move: the confirmation code decides which booking, whoever is calling
  v_code := public.zella_confirmation_code_clean(v_args ->> 'confirmation_code');
  if nullif(trim(coalesce(v_args ->> 'confirmation_code', '')), '') is null then
    return jsonb_build_object('ok', false, 'status', 'need_code', 'say', 'Ask the caller for the 6 character confirmation code from their booking confirmation text or email. Without it you cannot ' || case p_action when 'cancel' then 'cancel' else 'move' end || ' the booking: offer to take a message for the team instead.');
  end if;
  if v_code is not null then
    select k.appointment_id into v_code_appt from public.appointment_confirmation_codes k
     where k.business_id = v_biz and k.code_hash = public.zella_confirmation_code_hash(v_biz, v_code);
  end if;
  begin v_id := nullif(v_args ->> 'appointment_id', '')::uuid; exception when others then v_id := null; end;
  if v_code_appt is not null and (v_id is null or v_id = v_code_appt) then
    select a.* into v_appt from public.appointments a
     where a.id = v_code_appt and a.business_id = v_biz and a.status in ('scheduled', 'confirmed') and a.start_time > now();
    v_have := found;
  end if;
  if not v_have then
    insert into public.ai_call_verification_failures as f (business_id, call_key, failures) values (v_biz, v_key, 1)
    on conflict (business_id, call_key) do update set failures = f.failures + 1, updated_at = now() returning failures into v_fails;
    if v_fails >= c_max then
      -- the lock stands even if the callback can't be created (Zella Voice is alerted instead)
      begin
        perform public.zella_create_callback(v_biz, v_caller, 'appointment_request', 'normal',
        'The caller asked to ' || case p_action when 'cancel' then 'cancel' else 'move' end || ' an appointment, but the confirmation code they gave did not match an upcoming booking.',
        null, null, v_call_id, null, 'ai');
      exception when others then
        begin perform public.zella_platform_alert('verification_callback_failed', 'A caller was locked out but no callback was created', left(sqlerrm, 200), 'warning', v_biz, v_key);
        exception when others then null; end;
      end;
      return jsonb_build_object('ok', false, 'status', 'locked', 'say', 'That code does not match an upcoming booking. Do not try again. Offer to take a message for the team with take_message.');
    end if;
    return jsonb_build_object('ok', false, 'status', 'code_mismatch', 'say', 'That code does not match an upcoming booking. Ask the caller to read the code again, letter by letter. Do not read out any booking details.');
  end if;

  if p_action = 'cancel' then
    update public.appointments set status = 'cancelled', cancel_reason = 'Cancelled by the customer on a call', updated_at = now() where id = v_appt.id;
    return jsonb_build_object('ok', true, 'status', 'cancelled', 'appointment_id', v_appt.id, 'say', 'The appointment on ' || public.zella_slot_say(v_appt.start_time, v_tz, public.zella_arrival_window(v_biz)) || ' is cancelled. Offer to book a new time.');
  end if;

  v_start := public.zella_offset_instant(v_args ->> 'start');   -- without its offset a time is not clear (F5)
  /* zella_setup_enforcement_booking */
  if v_start is not null and (
       v_start < now() + make_interval(hours => case when (public.zella_booking_rules(v_biz) ->> 'min_notice_hours') ~ '^\d{1,3}$' then (public.zella_booking_rules(v_biz) ->> 'min_notice_hours')::integer else 0 end)
       or ((public.zella_booking_rules(v_biz) ->> 'max_days_ahead') ~ '^\d{1,3}$' and v_start > now() + make_interval(days => (public.zella_booking_rules(v_biz) ->> 'max_days_ahead')::integer))) then
    return jsonb_build_object('ok', false, 'status', 'unavailable', 'appointment_id', v_appt.id, 'say', 'That time is outside when this business takes bookings. Offer the times from check_availability.');
  end if;
  if v_start is null or v_start <= now() or v_start > now() + interval '1 year' then
    return jsonb_build_object('ok', false, 'status', 'need_info', 'appointment_id', v_appt.id, 'say', 'The new time was not clear. Use check_availability and ask the caller to choose one of the offered times.');
  end if;
  v_when := public.zella_slot_say(v_start, v_tz, public.zella_arrival_window(v_biz));   /* zella_arrival_windows */
  begin
    perform public.zella_reschedule_appointment(v_appt.id, v_start, null, 'ai');
    return jsonb_build_object('ok', true, 'status', 'rescheduled', 'appointment_id', v_appt.id, 'say', 'Moved to ' || v_when || '. Tell the caller they are all set' || case when (public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb or public.zella_setting('email_live', 'false'::jsonb) = 'true'::jsonb) then ' and will get a new confirmation message.' else '. Do not promise a text or email confirmation.' end);
  exception when others then
    v_err := sqlerrm;
    if v_err in ('SLOT_TAKEN', 'BAD_TIME') then
      v_dur := greatest(5, (extract(epoch from (v_appt.end_time - v_appt.start_time)) / 60)::int);
      select coalesce(jsonb_agg(jsonb_build_object('start', s.slot_start, 'say', public.zella_slot_say(s.slot_start, v_tz, public.zella_arrival_window(v_biz)))), '[]'::jsonb)
        into v_slots from public.zella_available_slots(v_biz, greatest(now(), v_start - interval '1 day'), v_start + interval '3 days', v_dur, null, 30, 5, v_appt.id) s;
      return jsonb_build_object('ok', false, 'status', 'unavailable', 'appointment_id', v_appt.id, 'slots', v_slots, 'say', 'That time is not available. The original booking is unchanged. Offer these other times.');
    end if;
    return jsonb_build_object('ok', false, 'status', 'error', 'appointment_id', v_appt.id, 'say', 'The appointment could not be moved right now and is unchanged. Say the team will call them back.');
  end;
end $function$;

do $$
declare s text;
begin
  for s in select unnest(array['public.zella_zone_place(text)', 'public.zella_local_words(timestamp without time zone,text,boolean)',
                               'public.zella_utc_offset(timestamp with time zone,text)',
                               'public.zella_when_words(timestamp with time zone,text,boolean)', 'public.zella_offset_instant(text)']) loop
    execute format('revoke all on function %s from public, anon, authenticated', s::regprocedure);
  end loop;
end $$;

commit;
