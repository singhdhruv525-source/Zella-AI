-- Zella Voice: American date order in every date a person reads (owner decision AA27, 2 Dec 2026: "Feb 1, 2027",
-- in every email, PDF and screen; BRD-3). The last day-before-month texts in the database, after
-- sql/zella_money_dates.sql changed the billing ones:
--   zella_milestone_save, zella_milestone_done   "(due 15 Mar 2027)" -> "(due Mar 15, 2027)" (a calendar date, no zone)
--   zella_check_business_moments                 "more than on any day since 14 December" -> "since Dec 14, 2026"
--   zella_stripe_dispute_record                  "Respond by March 20" (UTC) -> "Respond by Mar 20, 2027 at 7:59 PM,
--                                                Los Angeles time (UTC-07:00)" (the business's clock, zella_local_words,
--                                                and always its offset (zella_utc_offset), so a time in the repeated
--                                                hour names one instant)
-- Internal keys (dedupe keys, YYYY-MM-DD stamps) are not text a person reads and stay as they are.
-- Replaced (each must be exactly the version of production plus the earlier date files, or this file's; else
-- VERSION_MISMATCH and nothing changes, DB-3). Who: no grant changes. Needs sql/zella_ai_dates.sql. Safe to run twice.
-- Rows already written keep their words (DB-5). Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_american_dates_rollback.sql. Tests: tests/datetime/run.sh.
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
    "public.zella_milestone_save(uuid,uuid,text,date,text,uuid,text)": [
        "5adaddfd409687d7185a71eabc4e73cd",
        "37ade4e67006e984d387d157235f0f72"
    ],
    "public.zella_milestone_done(uuid,boolean,date)": [
        "60b2c02c31976ceeaa908fb29541e9a7",
        "3305b5ceec651630416ccdaf2b996917"
    ],
    "public.zella_check_business_moments(timestamp with time zone)": [
        "665eca7ef72705674ec3f329b3812741",
        "0132af980dcbffe1113dba0e491b4ea3"
    ],
    "public.zella_stripe_dispute_record(billing_events,jsonb)": [
        "76437d76896444c4f72afe8a05966ea9",
        "13cec3701637e80f78b3fb9b9214dc39"
    ]
}';
  added constant jsonb := '{

}';
begin
  if to_regprocedure('public.zella_local_words(timestamp without time zone,text,boolean)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_ai_dates.sql first';
  end if;
  if to_regprocedure('public.zella_utc_offset(timestamp with time zone,text)') is null then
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
  if 4 > 0 and n_before = 4 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 4 > 0 and n_after = 4 and n_added < 0 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;



-- ---- replaced: public.zella_milestone_save(uuid,uuid,text,date,text,uuid,text)
CREATE OR REPLACE FUNCTION public.zella_milestone_save(p_record_id uuid, p_id uuid, p_title text, p_due_on date, p_kind text DEFAULT 'milestone'::text, p_staff_id uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.crm_records; m public.record_milestones; v uuid;
begin
  r := public.zella_workflow_record(p_record_id);
  if p_due_on is null then raise exception 'BAD_DATE'; end if;
  if p_staff_id is not null and not exists (select 1 from public.staff_members s where s.id = p_staff_id and s.business_id = r.business_id) then raise exception 'NOT_VALID'; end if;
  if p_id is null then
    insert into public.record_milestones (business_id, record_id, kind, title, due_on, staff_id, note, created_by)
    values (r.business_id, r.id, coalesce(p_kind, 'milestone'), btrim(p_title), p_due_on, p_staff_id, nullif(btrim(p_note), ''), auth.uid()) returning id into v;
    perform public.zella_workflow_log(r.business_id, r.id, 'milestone', 'Added: ' || btrim(p_title) || ' (due ' || to_char(p_due_on, 'Mon FMDD, YYYY') || ')', 'record_milestone', v, jsonb_build_object('kind', p_kind, 'due_on', p_due_on));
  else
    select * into m from public.record_milestones where id = p_id and record_id = r.id for update;
    if not found then raise exception 'NOT_FOUND'; end if;
    if m.done_at is not null then raise exception 'CHANGED'; end if;
    update public.record_milestones set kind = coalesce(p_kind, kind), title = btrim(p_title), due_on = p_due_on, staff_id = p_staff_id, note = nullif(btrim(p_note), ''), updated_at = now()
     where id = p_id returning id into v;
    perform public.zella_workflow_log(r.business_id, r.id, 'milestone', 'Changed: ' || btrim(p_title) || ' (due ' || to_char(p_due_on, 'Mon FMDD, YYYY') || ')', 'record_milestone', v, jsonb_build_object('due_on', p_due_on, 'was', m.due_on));
  end if;
  return v;
end $function$;

-- ---- replaced: public.zella_milestone_done(uuid,boolean,date)
CREATE OR REPLACE FUNCTION public.zella_milestone_done(p_id uuid, p_done boolean DEFAULT true, p_next_due_on date DEFAULT NULL::date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m public.record_milestones; r public.crm_records; v uuid;
begin
  select * into m from public.record_milestones where id = p_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  r := public.zella_workflow_record(m.record_id);
  select * into m from public.record_milestones where id = p_id for update;
  if p_done then
    if m.done_at is not null then raise exception 'CHANGED'; end if;
    if p_next_due_on is not null and p_next_due_on <= m.due_on then raise exception 'BAD_DATE'; end if;
    update public.record_milestones set done_at = now(), done_by = auth.uid(), updated_at = now() where id = p_id;
    perform public.zella_workflow_log(r.business_id, r.id, 'milestone', 'Done: ' || m.title, 'record_milestone', m.id, jsonb_build_object('done', true));
    if p_next_due_on is not null then
      insert into public.record_milestones (business_id, record_id, kind, title, due_on, staff_id, next_of, created_by)
      values (m.business_id, m.record_id, m.kind, m.title, p_next_due_on, m.staff_id, m.id, auth.uid())
      on conflict (next_of) where next_of is not null do nothing returning id into v;
      if v is not null then
        perform public.zella_workflow_log(r.business_id, r.id, 'milestone', 'Next: ' || m.title || ' (due ' || to_char(p_next_due_on, 'Mon FMDD, YYYY') || ')', 'record_milestone', v, jsonb_build_object('next_of', m.id, 'due_on', p_next_due_on));
      end if;
    end if;
  else
    if m.done_at is null then raise exception 'CHANGED'; end if;
    update public.record_milestones set done_at = null, done_by = null, updated_at = now() where id = p_id;
    perform public.zella_workflow_log(r.business_id, r.id, 'milestone', 'Reopened: ' || m.title, 'record_milestone', m.id, jsonb_build_object('done', false));
  end if;
  return coalesce(v, m.id);
end $function$;

-- ---- replaced: public.zella_check_business_moments(timestamp with time zone)
CREATE OR REPLACE FUNCTION public.zella_check_business_moments(p_now timestamp with time zone DEFAULT now())
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b record; n integer := 0; v_local timestamp; v_day date; v_count integer; v_best integer; v_since date; v_avg numeric;
        v_sat date; v_t timestamptz; v_points integer; v_gaps integer; v_first_gap timestamptz;
begin
  for b in select id, coalesce(timezone, 'America/New_York') as tz from public.businesses
            where suspended_at is null and cancelled_at is null and coalesce(is_active, true) loop
    begin
      v_local := p_now at time zone b.tz;
      v_day := v_local::date;

      -- record day: yesterday's bookings made by the AI receptionist beat every day of the 90 before
      select count(*) into v_count from public.appointments a
       where a.business_id = b.id and coalesce(a.metadata ->> 'source', '') in ('ai', 'phone', 'ai_call')
         and coalesce(a.status, '') not in ('cancelled', 'canceled') and (a.created_at at time zone b.tz)::date = v_day - 1;
      if v_count >= 10 then
        select coalesce(max(c), 0) into v_best from (
          select count(*) c from public.appointments a
           where a.business_id = b.id and coalesce(a.metadata ->> 'source', '') in ('ai', 'phone', 'ai_call')
             and coalesce(a.status, '') not in ('cancelled', 'canceled')
             and (a.created_at at time zone b.tz)::date between v_day - 91 and v_day - 2
           group by (a.created_at at time zone b.tz)::date) d;
        if v_count > v_best and public.zella_milestone_once(b.id, 'best_day_' || (v_day - 1)::text) then
          v_since := v_day - 91;
          perform public.zella_notify(b.id, 'best_day', 'A record day for bookings',
            'Your AI receptionist booked ' || v_count || ' appointments yesterday, more than on any day since ' || public.zella_local_words(v_since::timestamp, b.tz, false) || '.',
            'info', 'calendar');
          n := n + 1;
        end if;
      end if;

      -- call surge: today so far is at least 2.5 times a usual day (the average of the 28 days before)
      if extract(hour from v_local) >= 11 then
        select count(*) into v_count from public.calls c
         where c.business_id = b.id and coalesce(c.direction, 'inbound') = 'inbound' and (c.created_at at time zone b.tz)::date = v_day;
        if v_count >= 20 then
          select count(*)::numeric / 28 into v_avg from public.calls c
           where c.business_id = b.id and coalesce(c.direction, 'inbound') = 'inbound'
             and (c.created_at at time zone b.tz)::date between v_day - 28 and v_day - 1;
          if v_avg > 0 and v_count >= 2.5 * v_avg and public.zella_milestone_once(b.id, 'call_surge_' || v_day::text) then
            perform public.zella_notify(b.id, 'call_surge', 'Calls are pouring in today',
              v_count || ' calls so far today, about ' || to_char(round(v_count / v_avg, 1), 'FM999.0') || ' times a usual day. '
                || 'Your AI receptionist is answering them. Keep an eye on your minutes if it stays this busy.',
              'info', 'calls');
            n := n + 1;
          end if;
        end if;
      end if;

      -- on call gap: Thursday or Friday from 9:00, on call switched on, and part of the weekend has nobody on call
      if extract(isodow from v_local) in (4, 5) and extract(hour from v_local) >= 9
         and exists (select 1 from public.on_call_settings s where s.business_id = b.id and s.enabled) then
        v_sat := v_day + (6 - extract(isodow from v_local)::int);
        v_points := 0; v_gaps := 0; v_first_gap := null;
        -- every two hours from Saturday 00:00 to Sunday 22:00, in the business's time zone
        for i in 0..23 loop
          v_t := ((v_sat::timestamp + make_interval(hours => i * 2)) at time zone b.tz);
          v_points := v_points + 1;
          if coalesce(public.zella_on_call_now(b.id, v_t) ->> 'staff_id', '') = '' then   -- '{}' means nobody
            v_gaps := v_gaps + 1;
            v_first_gap := coalesce(v_first_gap, v_t);
          end if;
        end loop;
        if v_gaps > 0 and public.zella_milestone_once(b.id, 'on_call_gap_' || v_sat::text) then
          if v_gaps = v_points then
            perform public.zella_notify(b.id, 'on_call_gap', 'No one is on call this weekend',
              'Calls that need a person on Saturday and Sunday will go to voicemail until someone is added to the rota.', 'warning', 'on_call');
          else
            perform public.zella_notify(b.id, 'on_call_gap', 'Gaps in this weekend''s on call cover',
              'Nobody is on call from ' || to_char(v_first_gap at time zone b.tz, 'FMDay HH24:MI') || '. Calls that need a person will go to voicemail then.',
              'warning', 'on_call');
          end if;
          n := n + 1;
        end if;
      end if;
    exception when others then null;   -- one business never stops the others; it is tried again next hour
    end;
  end loop;
  return n;
end $function$;

-- ---- replaced: public.zella_stripe_dispute_record(billing_events,jsonb)
CREATE OR REPLACE FUNCTION public.zella_stripe_dispute_record(e billing_events, o jsonb)
 RETURNS billing_disputes
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.payments; d public.billing_disputes; s public.subscriptions;
begin
  if lower(coalesce(o ->> 'currency', 'usd')) <> 'usd' then raise exception 'BINDING: dispute currency is not usd'; end if;
  select * into p from public.payments where provider = 'stripe' and external_payment_id = o ->> 'payment_intent';
  if p.id is null then raise exception 'WAITING: payment % not recorded yet', o ->> 'payment_intent'; end if;
  insert into public.billing_disputes (business_id, payment_id, stripe_dispute_id, amount_minor, reason, stripe_status, respond_by)
  values (p.business_id, p.id, o ->> 'id', (o ->> 'amount')::bigint, left(o ->> 'reason', 80), o ->> 'status', to_timestamp(nullif(o #>> '{evidence_details,due_by}', '')::double precision))
  on conflict (stripe_dispute_id) do nothing returning * into d;
  if d.id is not null then   -- first sight: suspend (REQ-BIL-37), saving the state once
    select * into s from public.subscriptions where business_id = p.business_id for update;
    if s.id is not null and s.status not in ('cancelled', 'expired', 'suspended_dispute') then
      update public.subscriptions set metadata = metadata || jsonb_build_object('saved_status', s.status), status = 'suspended_dispute', updated_at = now() where id = s.id;
    end if;
    perform public.zella_platform_alert('payment_disputed', 'A payment is disputed (chargeback)', 'Respond by ' || coalesce((select public.zella_local_words(d.respond_by at time zone z.tz, z.tz) || ' (UTC' || public.zella_utc_offset(d.respond_by, z.tz) || ')'
                                             from (select public.zella_subject_time_zone(p.business_id, null) tz) z), 'the date in Stripe'),
                                        'urgent', p.business_id, 'dispute:' || d.stripe_dispute_id);
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (p.business_id, 'billing.dispute_opened', 'billing_dispute', d.id, jsonb_build_object('amount_minor', d.amount_minor, 'reason', d.reason));
  end if;
  select * into d from public.billing_disputes where stripe_dispute_id = o ->> 'id' for update;
  update public.billing_disputes set stripe_status = o ->> 'status' where id = d.id;
  update public.billing_events set business_id = d.business_id where id = e.id;
  return d;
end $function$;



commit;
