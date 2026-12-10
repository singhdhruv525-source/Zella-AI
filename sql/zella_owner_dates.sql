-- Zella Voice: dates the owner and team read, on the business's own clock (date and time zone review of 2 Dec 2026,
-- findings F17, F18 and F19; owner decisions AA20, AA21, AA27; DB-10, UX-1, ARC-7). Before this file:
--   F17 a time-off notice, the note stamped on a new enquiry and a note added by the team carried the UTC date ("Mar 13"
--       for time off from 18:00 PDT on 12 Mar; a note added at 21:00 PST on 1 Dec stamped "2026-12-02" forever);
--   F18 "today's appointments" in the daily report, the team's "Your day" and the restaurant table board ended "today"
--       24 hours after local midnight: on 7 Nov 2027 (25 hours) a 23:30 visit was left out, and on 14 Mar 2027
--       (23 hours) the first visit after midnight on the 15th was counted as today;
--   F19 the order lookup report grouped lookups by the UTC date (from 19:00 EST they counted as the next day).
-- F16 (expiry and due checks) is already done by sql/zella_business_clock.sql (tests/business_clock/run.sh).
-- Replaced (each must be exactly production's version, or this file's; else VERSION_MISMATCH and nothing changes,
-- DB-3):
--   zella_decide_time_off       "Kim: Mar 12 to Mar 14" in the business's zone
--   zella_capture_lead          the enquiry note is stamped with the business's date ("Dec 1, 2026: ..."); "Zella Voice
--                               found more than one possible match" (NN-12)
--   zella_add_lead_note         "Dec 1, 2026 at 9:05 PM, Los Angeles time, Kim: ..." (was "2026-12-02 05:05 UTC, ...")
--   zella_report_build, zella_post_team_summaries, zella_table_board   a local day ends at the next local midnight;
--                               each reads the business's zone through zella_subject_time_zone, so one stored zone
--                               Postgres doesn't know falls back instead of raising
--   zella_order_lookup_report   grouped by the business's own date (its zone read once per call); p_days is the last
--                               p_days calendar days on the business's clock, today included (owner decision, 3 Dec
--                               2026), whatever the session's zone. The first day is worked out once per call (today
--                               from zella_business_local_now, the business clock); a lookup counts when its business
--                               date, the same one it is grouped by, is that day or later, so a midnight that happens
--                               twice (Havana, 7 Nov 2027) loses no lookup. The created_at bound from the midnight before
--                               that day only lets the index narrow the rows
--   zella_post_team_summaries   each business's zone through zella_subject_time_zone, so one stored zone Postgres
--                               doesn't know falls back instead of stopping every business's summary
--   zella_table_board           the reservations list ends at the next local midnight; a table's state still looks 30
--                               minutes ahead across it, inclusive (a 12:10 or 12:20 AM booking reads Reserved at 11:50 PM),
--                               and those bookings past midnight come back in after_midnight, in the same shape, so the
--                               table panel can still seat or move them
-- Every zone through zella_subject_time_zone (the one lookup). Notes already stamped keep their text (DB-5).
-- Who: no grant changes. Needs sql/zella_ai_dates.sql. Safe to run twice. Verify: zella_report_build on 7 Nov 2027
-- counts a 23:30 visit. Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_owner_dates_rollback.sql. Tests: tests/datetime/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_decide_time_off(uuid,boolean)": [
        "2cdb807f2fa95ae26db1b3634265fddd",
        "08598ad6b90bf4eb23f8c7d036979901"
    ],
    "public.zella_capture_lead(uuid,text,text,text,text,text,text,jsonb)": [
        "28b4fdb96a486818eab38e79c04462ca",
        "0d7e7c8b69de4e256a4215a952075c18"
    ],
    "public.zella_add_lead_note(uuid,text)": [
        "c78c9070bba7739aa9b1cf8857889fdb",
        "92d95c61ca200ec5508e986de0abd0a2"
    ],
    "public.zella_report_build(uuid,text,timestamp with time zone)": [
        "d3ee17d0a80bb8fd6874bcf75e76d47d",
        "ae95b974d08f19558b11366b3c0ba804"
    ],
    "public.zella_post_team_summaries()": [
        "4cf5f193c0f98f306e06656f3383e652",
        "bd7caec0580347a594bf56df05743e11"
    ],
    "public.zella_table_board(uuid,timestamp with time zone)": [
        "98ec8c26e251f06aba16b3484a3a0610",
        "d155244e5cffcfd1cbebab9343b143b6"
    ],
    "public.zella_order_lookup_report(uuid,integer)": [
        "880e3e75b6ae9c54810ab2441e22ca1e",
        "21032c358d2269a7e7d091867d083821"
    ]
}';
  added constant jsonb := '{

}';
begin
  if to_regprocedure('public.zella_when_words(timestamptz,text,boolean)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_ai_dates.sql first';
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
  if 7 > 0 and n_before = 7 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 7 > 0 and n_after = 7 and n_added < 0 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;



-- ---- replaced: public.zella_decide_time_off(uuid,boolean)
CREATE OR REPLACE FUNCTION public.zella_decide_time_off(p_request_id uuid, p_approve boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.time_off_requests%rowtype; v_name text; v_block uuid;
begin
  select * into r from public.time_off_requests where id = p_request_id for update;
  if not found or not public.zella_can_manage(r.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if r.status <> 'pending' then raise exception 'ALREADY_DECIDED'; end if;
  select name into v_name from public.staff_members where id = r.staff_id;
  if p_approve then
    insert into public.blocked_times (business_id, title, reason, start_time, end_time, staff_id, created_by, source)
    values (r.business_id, 'Time off: ' || coalesce(v_name, 'staff'), coalesce(r.reason, 'Time off'), r.from_at, r.to_at, r.staff_id, auth.uid(), 'time_off')
    returning id into v_block;
  end if;
  update public.time_off_requests set status = case when p_approve then 'approved' else 'declined' end, decided_by = auth.uid(), decided_at = now(), blocked_time_id = v_block where id = r.id;
  if r.requested_by is not null then
    perform public.zella_notify(r.business_id, 'time_off_decision', case when p_approve then 'Time off approved' else 'Time off declined' end,
      coalesce(v_name, 'Staff') || ': ' || to_char(r.from_at at time zone public.zella_subject_time_zone(r.business_id, null), 'Mon FMDD') || ' to '
        || to_char(r.to_at at time zone public.zella_subject_time_zone(r.business_id, null), 'Mon FMDD'), 'info', 'calendar', r.id, r.requested_by);
  end if;
  return case when p_approve then 'approved' else 'declined' end;
end $function$;

-- ---- replaced: public.zella_capture_lead(uuid,text,text,text,text,text,text,jsonb)
CREATE OR REPLACE FUNCTION public.zella_capture_lead(p_business_id uuid, p_first_name text DEFAULT NULL::text, p_last_name text DEFAULT NULL::text, p_phone text DEFAULT NULL::text, p_email text DEFAULT NULL::text, p_source text DEFAULT 'website'::text, p_notes text DEFAULT NULL::text, p_answers jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m record; v_id uuid; v_auto record; v_minutes integer; v_assigned uuid; v_pri text; v_name text; v_note_add text;
begin
  if not exists (select 1 from public.businesses where id = p_business_id and suspended_at is null and cancelled_at is null) then raise exception 'BUSINESS_NOT_AVAILABLE'; end if;
  -- validate: need some way to reach them, and sane lengths
  if public.zella_digits(p_phone) is null and nullif(trim(coalesce(p_email, '')), '') is null then raise exception 'NO_CONTACT'; end if;
  if p_email is not null and trim(p_email) <> '' and p_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'BAD_EMAIL'; end if;
  v_name := nullif(trim(coalesce(p_first_name, '') || ' ' || coalesce(p_last_name, '')), '');
  select * into v_m from public.zella_match_customer(p_business_id, p_phone, p_email);

  if v_m.certainty = 'uncertain' then
    insert into public.duplicate_reviews (business_id, customer_id, incoming)
    values (p_business_id, v_m.customer_id, jsonb_build_object('first_name', p_first_name, 'last_name', p_last_name, 'phone', p_phone, 'email', p_email, 'source', p_source, 'notes', p_notes, 'answers', p_answers));
    perform public.zella_create_task(p_business_id, v_m.customer_id, 'duplicate_review', 'Possible duplicate: check ' || coalesce(v_name, 'a new enquiry'), 'Zella Voice found more than one possible match, so nothing was created or changed.', 'normal', now() + interval '1 day', null, 'ai');
    perform public.zella_notify(p_business_id, 'duplicate', 'Possible duplicate to review', coalesce(v_name, 'A new enquiry') || ' may already be in your list.', 'info', 'tasks', v_m.customer_id);
    return jsonb_build_object('result', 'needs_review', 'customer_id', v_m.customer_id);
  end if;

  if v_m.certainty = 'exact' then
    v_note_add := nullif(trim(coalesce(p_notes, '')), '');
    update public.customers set notes = case when v_note_add is null then notes else coalesce(notes || E'\n', '') || public.zella_when_words(now(), public.zella_subject_time_zone(p_business_id, null), false) || ': ' || v_note_add end,
           updated_at = now() where id = v_m.customer_id;
    if p_answers is not null then perform public.zella_save_qualification(v_m.customer_id, p_answers); end if;
    return jsonb_build_object('result', 'matched', 'customer_id', v_m.customer_id);
  end if;

  select a.* into v_auto from public.automations a where a.business_id = p_business_id and a.trigger_type = 'new_lead_callback' and a.status = 'active' limit 1;
  v_minutes := coalesce((v_auto.trigger_config ->> 'contact_within_minutes')::integer, 60);
  insert into public.customers (business_id, first_name, last_name, phone, email, source, notes, lead_stage, contact_deadline_at)
  values (p_business_id, nullif(trim(p_first_name), ''), nullif(trim(p_last_name), ''), nullif(trim(p_phone), ''), lower(nullif(trim(p_email), '')), coalesce(nullif(p_source, ''), 'website'),
          case when nullif(trim(coalesce(p_notes, '')), '') is null then left(p_notes, 2000)
               else left(public.zella_when_words(now(), public.zella_subject_time_zone(p_business_id, null), false) || ': ' || trim(p_notes), 2000) end,
          'new', now() + make_interval(mins => v_minutes))
  returning id into v_id;
  if p_answers is not null then perform public.zella_save_qualification(v_id, p_answers); else perform public.zella_apply_lead_rules(v_id); end if;
  select assigned_to, priority into v_assigned, v_pri from public.customers where id = v_id;
  update public.customers set next_follow_up_at = contact_deadline_at where id = v_id;
  perform public.zella_create_task(p_business_id, v_id, 'follow_up', 'Contact ' || coalesce(v_name, 'the new lead'), coalesce(p_notes, ''), coalesce(v_pri, 'normal'), now() + make_interval(mins => v_minutes), v_assigned, 'ai');
  -- the business turned on automatic callbacks for new leads
  if v_auto.id is not null and public.zella_digits(p_phone) is not null then
    perform public.zella_create_callback(p_business_id, p_phone, 'new_lead', coalesce(v_pri, 'normal'), 'New lead: ' || coalesce(p_notes, 'call them back.'), null, v_id, null, null, 'system', 'new_lead_callback');
  end if;
  perform public.zella_notify(p_business_id, 'new_lead', case when v_pri in ('high','urgent') then 'New priority lead' else 'New lead' end,
    coalesce(v_name, 'A new enquiry') || ' came in from ' || coalesce(p_source, 'website') || '.', case when v_pri in ('high','urgent') then 'urgent' else 'info' end, 'leads', v_id, v_assigned);
  return jsonb_build_object('result', 'created', 'customer_id', v_id, 'assigned_to', v_assigned, 'priority', v_pri);
end $function$;

-- ---- replaced: public.zella_add_lead_note(uuid,text)
CREATE OR REPLACE FUNCTION public.zella_add_lead_note(p_customer_id uuid, p_note text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v_name text;
begin
  select * into c from public.customers where id = p_customer_id for update;
  if not found or not public.zella_can_edit(c.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if nullif(trim(coalesce(p_note, '')), '') is null then raise exception 'NOTE_REQUIRED'; end if;
  select coalesce(nullif(trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')), ''), 'Team member')
    into v_name from public.profiles where id = auth.uid();
  update public.customers
     set notes = public.zella_when_words(now(), public.zella_subject_time_zone(c.business_id, null)) || ', ' || coalesce(v_name, 'Team member') || ': ' || trim(p_note)
                 || case when c.notes is null or c.notes = '' then '' else E'\n\n' || c.notes end,
         updated_at = now()
   where id = p_customer_id;
  return true;
end $function$;

-- ---- replaced: public.zella_report_build(uuid,text,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.zella_report_build(p_business_id uuid, p_period text, p_now timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b record; v_tz text; v_from timestamptz; v_to timestamptz; v_day_start timestamptz; t jsonb; v_calls int; v_missed int; v_booked int;
        v_leads int; v_today int; v_overdue int; v_ops text; v_lines text[] := '{}'; v_appt text; v_appts text; v_sched boolean;
begin
  select x.id, x.name, public.zella_subject_time_zone(x.id, null) tz, coalesce(ic.terminology, '{}'::jsonb) term
    into b from businesses x left join industry_configurations ic on ic.industry_id = x.industry_id where x.id = p_business_id;
  v_tz := b.tz; t := b.term;
  v_day_start := date_trunc('day', p_now at time zone v_tz) at time zone v_tz;
  if p_period = 'last_24_hours' then v_from := p_now - interval '24 hours'; v_to := p_now;
  else v_from := v_day_start - interval '1 day'; v_to := v_day_start; end if;   -- yesterday, local calendar day (23 or 25 h across DST)
  -- the local day boundaries are recomputed so a DST change gives the real local day
  if p_period <> 'last_24_hours' then v_from := ((p_now at time zone v_tz)::date - 1)::timestamp at time zone v_tz; v_to := ((p_now at time zone v_tz)::date)::timestamp at time zone v_tz; end if;
  v_appt := lower(coalesce(t ->> 'appointment', 'appointment')); v_appts := lower(coalesce(t ->> 'appointments', v_appt || 's'));
  v_sched := public.zella_capability_on(p_business_id, 'scheduling');
  select count(*), count(*) filter (where c.status in ('missed', 'failed'))
    into v_calls, v_missed from calls c where c.business_id = p_business_id and c.created_at >= v_from and c.created_at < v_to;
  select count(*) into v_booked from appointments a where a.business_id = p_business_id and a.created_at >= v_from and a.created_at < v_to and coalesce(a.booking_state, 'confirmed') <> 'requested';
  select count(*) into v_leads from customers x where x.business_id = p_business_id and x.created_at >= v_from and x.created_at < v_to;
  select count(*) into v_today from appointments a where a.business_id = p_business_id and a.start_time >= v_day_start and a.start_time < (date_trunc('day', p_now at time zone v_tz) + interval '1 day') at time zone v_tz   -- the next local midnight (F18)
     and a.status in ('scheduled', 'confirmed') and coalesce(a.booking_state, 'confirmed') = 'confirmed';
  select count(*) into v_overdue from callbacks cb where cb.business_id = p_business_id and cb.status not in ('completed', 'cancelled', 'needs_review') and cb.due_at < p_now;
  select string_agg(format('%s %s open (%s due today, %s overdue)', (o ->> 'open'), lower(o ->> 'plural'), (o ->> 'due_today'), (o ->> 'overdue')), '; ')
    into v_ops from jsonb_array_elements(public.zella_today_operations(p_business_id)) o where (o ->> 'open')::int > 0;
  v_lines := array[format('%s: %s call(s), %s missed, %s new %s.', case when p_period = 'last_24_hours' then 'Last 24 hours' else 'Yesterday' end,
                          v_calls, v_missed, v_leads, lower(coalesce(t ->> 'customers', 'customers')))];
  if v_sched then v_lines := v_lines || format('%s %s booked; %s today.', v_booked, v_appts, v_today); end if;
  if v_ops is not null then v_lines := v_lines || (v_ops || '.'); end if;
  if v_overdue > 0 then v_lines := v_lines || format('%s callback(s) overdue.', v_overdue); end if;
  return jsonb_build_object('title', 'Your day with Zella Voice - ' || b.name, 'body', array_to_string(v_lines, ' '),
    'has_content', v_calls + v_leads + v_booked + v_today + v_overdue > 0 or v_ops is not null, 'severity', case when v_overdue > 0 or v_missed > 0 then 'warning' else 'info' end,
    'period', jsonb_build_object('from', v_from, 'to', v_to));
end $function$;

-- ---- replaced: public.zella_post_team_summaries()
CREATE OR REPLACE FUNCTION public.zella_post_team_summaries()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m record; v_hour integer := coalesce(nullif(public.zella_setting('team_summary_hour', '8'::jsonb) #>> '{}', '')::integer, 8);
        v_start timestamptz; v_end timestamptz; a integer; c integer; e integer; v_first timestamptz; v_n integer := 0; v_body text;
begin
  for m in select bm.business_id, bm.user_id, public.zella_subject_time_zone(bm.business_id, null) tz from public.business_members bm
            join public.businesses b on b.id = bm.business_id and b.suspended_at is null and b.cancelled_at is null
           where bm.status = 'active' and bm.role in ('owner', 'admin', 'manager', 'staff') and (bm.away_until is null or bm.away_until < now()) loop
    continue when extract(hour from (now() at time zone m.tz))::integer <> v_hour;
    continue when exists (select 1 from public.staff_notifications s where s.user_id = m.user_id and s.business_id = m.business_id and s.kind = 'team_summary' and s.created_at > now() - interval '20 hours');
    v_start := date_trunc('day', now() at time zone m.tz) at time zone m.tz;
    v_end := (date_trunc('day', now() at time zone m.tz) + interval '1 day') at time zone m.tz;   -- the next local midnight: 23 or 25 hours (F18)
    select count(*), min(start_time) into a, v_first from public.appointments where business_id = m.business_id and assigned_to = m.user_id and status in ('scheduled', 'confirmed') and start_time >= v_start and start_time < v_end;
    select count(*) into c from public.callbacks where business_id = m.business_id and assigned_to = m.user_id and status in ('scheduled', 'retry_scheduled', 'due') and due_at < v_end;
    select count(*) into e from public.calls where business_id = m.business_id and assigned_to = m.user_id and needs_human and escalation_resolved_at is null;
    continue when a + c + e = 0;
    v_body := array_to_string(array_remove(array[
      case when a > 0 then a || ' appointment' || case when a = 1 then '' else 's' end || ' today' || case when v_first is not null then ', the first at ' || to_char(v_first at time zone m.tz, 'HH12:MI AM') else '' end end,
      case when c > 0 then c || ' callback' || case when c = 1 then '' else 's' end || ' to make' end,
      case when e > 0 then e || ' call' || case when e = 1 then '' else 's' end || ' waiting for you' end], null), '. ') || '.';
    perform public.zella_notify(m.business_id, 'team_summary', 'Your day', v_body, 'info', 'today', null, m.user_id);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $function$;

-- ---- replaced: public.zella_table_board(uuid,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.zella_table_board(p_business_id uuid, p_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tz text; v_day_start timestamptz; v_day_end timestamptz; v_tables jsonb; v_res jsonb; v_wait jsonb; v_late jsonb;
begin
  if not exists (select 1 from business_members m where m.business_id = p_business_id and m.user_id = auth.uid() and m.status = 'active') then raise exception 'NOT_ALLOWED'; end if;
  v_tz := public.zella_subject_time_zone(p_business_id, null);   -- the one zone lookup (falls back for a zone Postgres doesn't know)
  v_day_start := ((p_at at time zone v_tz)::date)::timestamp at time zone v_tz;
  v_day_end := ((p_at at time zone v_tz)::date + 1)::timestamp at time zone v_tz;   -- the next local midnight (F18)
  with res as (
    select a.*, nullif(trim(concat_ws(' ', c.first_name, c.last_name)), '') guest, c.phone guest_phone
      from appointments a left join customers c on c.id = a.customer_id
     where a.business_id = p_business_id and (a.start_time < v_day_end or a.start_time <= p_at + interval '30 minutes') and a.end_time > v_day_start
       and a.status in ('scheduled', 'confirmed', 'completed', 'no_show')
  ),
  t as (
    select x.*,
      (select jsonb_build_object('reason', bl.reason, 'until', bl.ends_at) from table_blocks bl where bl.table_id = x.id and bl.starts_at <= p_at and bl.ends_at > p_at limit 1) block,
      (select jsonb_build_object('since', s.since) from table_states s where s.table_id = x.id) clearing,
      se.id se_id, se.guest se_guest, se.party_size se_party, se.in_service_at se_since, se.end_time se_end,
      he.id he_id,
      nx.id nx_id, nx.guest nx_guest, nx.party_size nx_party, nx.start_time nx_at, nx.arrived_at nx_arrived
    from restaurant_tables x
    left join lateral (select r.* from res r where x.id = any (r.table_ids) and r.in_service_at is not null and r.status not in ('completed', 'no_show', 'cancelled') order by r.in_service_at desc limit 1) se on true
    left join lateral (select r.id from res r where x.id = any (r.table_ids) and r.booking_state = 'tentative' and r.hold_expires_at > p_at and r.start_time <= p_at + interval '30 minutes' order by r.start_time limit 1) he on true
    left join lateral (select r.* from res r where x.id = any (r.table_ids) and r.in_service_at is null and r.status in ('scheduled', 'confirmed') and coalesce(r.booking_state, 'confirmed') = 'confirmed'
                         and r.end_time > p_at order by r.start_time limit 1) nx on true
    where x.business_id = p_business_id and x.active
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'section', t.section, 'seats', t.max_party, 'min_party', t.min_party, 'attributes', to_jsonb(t.attributes),
           'x', t.pos_x, 'y', t.pos_y, 'shape', t.shape, 'position', t.position,
           'state', case when t.block is not null then 'unavailable' when t.clearing is not null then 'needs_clearing' when t.se_id is not null then 'seated'
                         when t.he_id is not null then 'held' when t.nx_id is not null and t.nx_at <= p_at + interval '30 minutes' then 'reserved' else 'available' end,
           'block', t.block, 'clearing_since', t.clearing -> 'since',
           'current', case when t.se_id is not null then jsonb_build_object('appointment_id', t.se_id, 'guest', t.se_guest, 'party', t.se_party, 'since', t.se_since, 'expected_end', t.se_end) end,
           'next', case when t.nx_id is not null then jsonb_build_object('appointment_id', t.nx_id, 'guest', t.nx_guest, 'party', t.nx_party, 'at', t.nx_at, 'arrived', t.nx_arrived is not null) end,
           'available_until', case when t.block is null and t.clearing is null and t.se_id is null then t.nx_at end)
         order by t.section, t.position, t.name), '[]'::jsonb) into v_tables from t;
  select coalesce(jsonb_agg(j.o order by r.start_time) filter (where r.start_time < v_day_end), '[]'::jsonb),
         coalesce(jsonb_agg(j.o order by r.start_time) filter (where r.start_time >= v_day_end), '[]'::jsonb)
    into v_res, v_late from (select a.*, nullif(trim(concat_ws(' ', c.first_name, c.last_name)), '') guest, c.phone guest_phone
                       from appointments a left join customers c on c.id = a.customer_id
                      where a.business_id = p_business_id and (a.start_time < v_day_end or a.start_time <= p_at + interval '30 minutes') and a.end_time > v_day_start
                        and a.status in ('scheduled', 'confirmed', 'completed', 'no_show')) r
   cross join lateral (select jsonb_build_object('id', r.id, 'at', r.start_time, 'until', r.end_time, 'guest', r.guest, 'phone', r.guest_phone, 'party', r.party_size,
           'tables', (select coalesce(jsonb_agg(x.name order by x.name), '[]'::jsonb) from restaurant_tables x where x.id = any (r.table_ids)),
           'status', case when r.status in ('completed', 'no_show') then r.status when r.in_service_at is not null then 'seated' when r.arrived_at is not null then 'arrived'
                          when r.booking_state = 'requested' then 'requested' when r.booking_state = 'tentative' then 'held' else 'confirmed' end,
           'source', coalesce(r.metadata ->> 'source', case when r.attendance_source is not null then 'staff' end, 'staff'),
           'preferences', r.metadata ->> 'seating', 'notes', r.internal_notes, 'requests', r.description) o) j;
  select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'guest', nullif(trim(concat_ws(' ', c.first_name, c.last_name)), ''), 'party', w.party_size, 'joined', w.created_at,
           'preferences', w.preferences, 'contact_ok', w.contact_ok, 'status', w.status, 'offer_expires_at', w.offer_expires_at,
           'fits_now', case when w.party_size is not null then (select coalesce(jsonb_agg(x.name order by x.name), '[]'::jsonb) from restaurant_tables x
                             where x.id = any (public.zella_pick_tables(p_business_id, w.party_size, p_at, p_at + make_interval(mins => coalesce(w.duration_minutes, 90))))) end)
         order by w.created_at), '[]'::jsonb)
    into v_wait from waitlist_entries w join customers c on c.id = w.customer_id
   where w.business_id = p_business_id and w.status in ('waiting', 'offered') and w.created_at > v_day_start - interval '1 day';
  return jsonb_build_object('at', p_at, 'timezone', v_tz,
    'summary', (select jsonb_object_agg(s, (select count(*) from jsonb_array_elements(v_tables) e where e ->> 'state' = s))
                  from unnest(array['available', 'held', 'reserved', 'seated', 'needs_clearing', 'unavailable']) s),
    'sections', (select coalesce(jsonb_agg(distinct e ->> 'section'), '[]'::jsonb) from jsonb_array_elements(v_tables) e),
    'tables', v_tables, 'reservations', v_res, 'after_midnight', v_late, 'waitlist', v_wait);
end $function$;

-- ---- replaced: public.zella_order_lookup_report(uuid,integer)
CREATE OR REPLACE FUNCTION public.zella_order_lookup_report(p_business_id uuid, p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tz text; v_first date;
begin
  if auth.role() <> 'service_role' and not exists (select 1 from public.business_members m where m.business_id = p_business_id
       and m.user_id = auth.uid() and m.status = 'active' and m.role in ('owner', 'admin')) then
    raise exception 'NOT_ALLOWED';
  end if;
  v_tz := public.zella_subject_time_zone(p_business_id, null);   -- once per call
  -- the first of the last p_days calendar days on the business's clock, today included, worked out once per call
  v_first := public.zella_business_local_now(p_business_id)::date - (least(greatest(coalesce(p_days, 30), 1), 366) - 1);
  return coalesce((select jsonb_agg(d order by d ->> 'day' desc) from (
    select jsonb_build_object('day', (created_at at time zone v_tz)::date,   -- the business's date (F19)
      'given_two_factor', count(*) filter (where result_status = 'found_two_factor'),
      'given_one_factor', count(*) filter (where result_status in ('found_one_factor', 'found_caller_id', 'found_email')),
      'given_recipient', count(*) filter (where result_status = 'found_recipient'),
      'given_before_levels', count(*) filter (where result_status = 'found'),
      'not_matched', count(*) filter (where result_status in ('unverified', 'not_found')),
      'stopped_by_limit', count(*) filter (where result_status = 'limited'),
      'store_problem', count(*) filter (where result_status in ('store_error', 'store_unauthorized'))) d
      from public.ai_tool_calls where business_id = p_business_id and tool = 'lookup_order'
       and created_at >= (v_first - 1)::timestamp at time zone v_tz and (created_at at time zone v_tz)::date >= v_first
     group by (created_at at time zone v_tz)::date) x), '[]'::jsonb);
end $function$;



commit;
