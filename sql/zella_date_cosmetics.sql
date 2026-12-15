-- Zella Voice: the small date and time zone fixes (date and time zone review of 2 Dec 2026, findings F21, F22, F23;
-- owner decisions AA20, AA21, AA27; DB-10, ARC-7). Before this file:
--   F21 appointments.timezone was copied at booking (default New York) and never followed the business when it moved
--       zone, and the "moved" notice (zella_appointment_moved_trg) reads that copy first;
--   F22 "Booked over another appointment by the team (2026-12-02 19:05 UTC)" was shown to staff; the trial_ended alert
--       was keyed on the UTC date;
--   F23 the 60 invitations a day limit restarted at UTC midnight (19:00 EST).
--
--   zella_appointment_timezone_trg (trigger zella_appointment_timezone, before insert on appointments and before an
--     update of start_time): a new or moved appointment carries its business's current zone (zella_subject_time_zone,
--     the one lookup), so the "moved" notice never reads a zone the business has left
--   zella_business_timezone_follow_trg (trigger zella_business_timezone_follow, after its time zone changes): the
--     business's appointments from now on carry the new zone; past ones keep the zone they happened in
--   zella_rate_limit_day(key, max, business): a limit per business day, from local midnight to local midnight (23 and
--     25 hour days exact); one counter per business day, whatever the zone: a zone change during the day keeps the
--     day's count. Its row is stamped two UTC days after the date, after that day has ended in every zone, so
--     zella_rate_limit's clean-up (rows a day old) keeps it until a day after
-- Replaced (each must be exactly the version of production plus sql/zella_business_clock.sql, or this file's; else
-- VERSION_MISMATCH and nothing changes, DB-3):
--   zella_appointment_conflict_guard   "(Dec 2, 2026 at 11:05 AM, Los Angeles time)"
--   zella_check_trials                 the trial_ended alert key is the business's date
--   zella_invite_staff, zella_resend_invitation   60 a day on the business's day (20 an hour unchanged)
-- Who: no grant changes; the new functions are server only (SEC-7). Needs sql/zella_ai_dates.sql. Safe to run twice.
-- No existing row is rewritten (DB-5). Verify: insert an appointment on an isolated copy; its timezone is the
-- business's. Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_date_cosmetics_rollback.sql. Tests: tests/datetime/run.sh.
begin;
-- one schema change at a time (the project's convention, docs/admin/DEPLOY_ORDER.md): the schema change lock is taken
-- before any version check, so this file sees what an earlier change (here also
-- zella_invitation_resend_authorization.sql or zella_date_cosmetics.sql and their rollbacks) committed
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_appointment_conflict_guard()": [
        "a3765b572fdccfa54a30e144253d3795",
        "cc0e58d273ac2e0506e68cbd85e8ef03"
    ],
    "public.zella_check_trials()": [
        "1efa5063ca7fb33990eaab928f4ffad3",
        "cabbbb4dcc522561cc6666758d0fef6d"
    ],
    "public.zella_invite_staff(uuid,text,text,text)": [
        "cab03bae58b60089f19b480b7f6f58ee",
        "8b480d541fd8029546b18ce828bdd688"
    ],
    "public.zella_resend_invitation(uuid)": [
        "72d8d381ea0a50575411dcd0ad8bbc22",
        "4046c1e0284549bc77c61efcb594df12"
    ]
}';
  added constant jsonb := '{
    "public.zella_appointment_timezone_trg()": "d8f120b378dc216440bf052d9d32dc42",
    "public.zella_business_timezone_follow_trg()": "2bdf349e2d91a8dc91a2268c0bb54546",
    "public.zella_rate_limit_day(text,integer,uuid)": "4825b695bb666296f765286fce590d02"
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
  if 4 > 0 and n_before = 4 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 4 > 0 and n_after = 4 and n_added < 3 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;

-- ---- F21: an appointment carries its business's current zone
create or replace function public.zella_appointment_timezone_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.start_time is not distinct from old.start_time then return new; end if;
  new.timezone := coalesce(public.zella_subject_time_zone(new.business_id, null), new.timezone);
  return new;
end $$;
drop trigger if exists zella_appointment_timezone on public.appointments;
create trigger zella_appointment_timezone before insert or update of start_time on public.appointments
  for each row execute function public.zella_appointment_timezone_trg();

create or replace function public.zella_business_timezone_follow_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_tz text := public.zella_subject_time_zone(new.id, null);
begin
  update public.appointments set timezone = v_tz
   where business_id = new.id and start_time >= now() and timezone is distinct from v_tz;
  return null;
end $$;
drop trigger if exists zella_business_timezone_follow on public.businesses;
create trigger zella_business_timezone_follow after update of timezone on public.businesses
  for each row when (new.timezone is distinct from old.timezone) execute function public.zella_business_timezone_follow_trg();

-- ---- F23: a limit per business day (local midnight to local midnight)
create or replace function public.zella_rate_limit_day(p_key text, p_max integer, p_business uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_day date := public.zella_business_today(p_business); h integer;
begin
  -- one counter per business date: the stamp comes from the date alone (two UTC days on, after the day has ended in
  -- every zone), so a zone change keeps the count and zella_rate_limit's clean-up (rows a day old) keeps the row
  insert into public.rate_limits as r (key, window_start, hits) values (left(p_key || ':' || v_day::text, 200), (v_day + 2)::timestamp at time zone 'UTC', 1)
    on conflict (key, window_start) do update set hits = r.hits + 1 returning hits into h;
  return h <= p_max;
end $$;

-- ---- replaced: public.zella_appointment_conflict_guard()
CREATE OR REPLACE FUNCTION public.zella_appointment_conflict_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_buf interval; v_has_staff boolean; v_override boolean; v_clash uuid;
begin
  if not public.zella_appointment_holds_time(new.status, new.booking_state, new.hold_expires_at) then return new; end if;
  if new.end_time <= now() then return new; end if;   -- recording a visit that is already over (history, imports) never clashes
  if tg_op = 'UPDATE' and new.start_time = old.start_time and new.end_time = old.end_time and new.staff_id is not distinct from old.staff_id and new.table_ids is not distinct from old.table_ids and new.party_size is not distinct from old.party_size
     and public.zella_appointment_holds_time(old.status, old.booking_state, old.hold_expires_at) then
    return new;   -- nothing about its time changed
  end if;
  v_override := coalesce((new.metadata ->> 'allow_overlap')::boolean, false);
  if v_override then
    new.metadata := new.metadata - 'allow_overlap';
    if auth.uid() is not null and public.zella_can_edit(new.business_id) then
      new.conflict_note := left(coalesce(new.conflict_note || ' ', '') || 'Booked over another appointment by the team (' || public.zella_when_words(now(), public.zella_subject_time_zone(new.business_id, null)) || ').', 500);
      return new;
    end if;   -- anyone else: the flag is ignored
  end if;
  perform public.zella_booking_lock(new.business_id);   -- the same lock the booking functions hold: concurrent writes queue here
  v_buf := make_interval(mins => public.zella_booking_buffer(new.business_id));
  if public.zella_table_mode(new.business_id) then   /* zella_tables */
    if new.party_size is null or new.party_size < 1 then
      raise exception 'PARTY_SIZE_REQUIRED' using hint = 'Enter how many people the reservation is for.';
    end if;
    if new.table_ids is not null and cardinality(new.table_ids) > 0 then
      if public.zella_tables_fit(new.business_id, new.table_ids, new.party_size) and public.zella_tables_free(new.table_ids, new.start_time, new.end_time, new.id) then
        return new;   -- the chosen (or current) tables are free and seat the party
      end if;
      if tg_op = 'UPDATE' and new.table_ids is not distinct from old.table_ids then new.table_ids := null;   -- moved or resized: seat it again
      else raise exception 'SLOT_TAKEN' using detail = 'those tables are taken then, or do not seat the party', hint = 'Pick other tables or another time, or book anyway on purpose.';
      end if;
    end if;
    new.table_ids := public.zella_pick_tables(new.business_id, new.party_size, new.start_time, new.end_time, new.id, new.metadata ->> 'section',
                                              array(select jsonb_array_elements_text(case when jsonb_typeof(new.metadata -> 'needs') = 'array' then new.metadata -> 'needs' else '[]' end)));
    if new.table_ids is null then
      raise exception 'SLOT_TAKEN' using detail = 'no table for ' || new.party_size || ' is free then', hint = 'Pick another time, or book anyway on purpose.';
    end if;
    return new;
  end if;
  v_has_staff := exists (select 1 from public.staff_members s where s.business_id = new.business_id and s.is_active);
  if v_has_staff and new.staff_id is null then return new; end if;   -- an unassigned booking claims no one
  select a.id into v_clash from public.appointments a
   where a.business_id = new.business_id and a.id <> new.id
     and public.zella_appointment_holds_time(a.status, a.booking_state, a.hold_expires_at)
     and (not v_has_staff or a.staff_id = new.staff_id)
     and a.start_time < new.end_time + v_buf and a.end_time + v_buf > new.start_time
   limit 1;
  if v_clash is not null then
    raise exception 'SLOT_TAKEN' using detail = 'overlaps another booking' || case when v_buf > interval '0' then ' or its ' || extract(epoch from v_buf)::int / 60 || '-minute gap' else '' end,
      hint = 'Pick another time, or book anyway on purpose.';
  end if;
  return new;
end $function$;

-- ---- replaced: public.zella_check_trials()
CREATE OR REPLACE FUNCTION public.zella_check_trials()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s record; v_days jsonb := public.zella_setting('trial_notice_days', '[7, 3, 1]'); d integer; v_left numeric; n integer := 0;
begin
  for s in select * from public.subscriptions where status = 'trial' and trial_end_at is not null
            and extract(hour from public.zella_business_local_now(business_id)) = 8 for update skip locked loop   /* zella_business_clock */ 
    v_left := extract(epoch from (s.trial_end_at - now())) / 86400.0;
    if v_left <= 0 then
      perform public.zella_platform_alert('trial_ended', 'A trial has ended', null, 'warning', s.business_id, to_char(public.zella_business_local_now(s.business_id, s.trial_end_at), 'YYYY-MM-DD'));
      perform public.zella_notify_owners(s.business_id, 'trial_ended', 'Your trial has ended', 'Choose a plan to keep using Zella Voice.', 'urgent', 'settings');
      n := n + 1; continue;
    end if;
    select min(x::integer) into d from jsonb_array_elements_text(v_days) x where v_left <= x::integer;
    if d is not null and not (d = any (s.trial_notice_days)) then
      -- remember every threshold already passed so only one notice goes out
      update public.subscriptions set trial_notice_days = array(select distinct unnest(trial_notice_days || array(select x::integer from jsonb_array_elements_text(v_days) x where x::integer >= d))) where id = s.id;
      perform public.zella_notify_owners(s.business_id, 'trial_ending', 'Your trial ends in ' || ceil(v_left)::int || ' day(s)', 'Choose a plan to keep your AI receptionist running.', 'warning', 'settings');
      n := n + 1;
    end if;
  end loop;
  return n;
end $function$;

-- ---- replaced: public.zella_invite_staff(uuid,text,text,text)
CREATE OR REPLACE FUNCTION public.zella_invite_staff(p_business_id uuid, p_email text, p_name text, p_role text DEFAULT 'staff'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_email text := lower(trim(coalesce(p_email, ''))); v_id uuid;
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  if p_role not in ('admin', 'manager', 'staff', 'viewer') then raise exception 'BAD_ROLE'; end if;
  if p_role = 'admin' and not public.zella_has_role(p_business_id, array['owner']) then raise exception 'ONLY_OWNER_CAN_INVITE_ADMIN'; end if;
  /* zella_invitation_limits: 20 an hour and 60 a day per business, shared with zella_resend_invitation */
  if not public.zella_rate_limit('invite:business:' || p_business_id::text || ':h', 20, 3600)
     or not public.zella_rate_limit_day('invite:business:' || p_business_id::text || ':d', 60, p_business_id) then
    raise exception 'TOO_MANY_INVITES';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'BAD_EMAIL'; end if;
  if exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id where m.business_id = p_business_id and lower(u.email) = v_email and m.status = 'active') then raise exception 'ALREADY_A_MEMBER'; end if;
  if exists (select 1 from public.business_invitations where business_id = p_business_id and lower(email) = v_email and status in ('pending', 'sent')) then raise exception 'ALREADY_INVITED'; end if;
  insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at)
  values (p_business_id, v_email, left(coalesce(nullif(trim(p_name), ''), v_email), 100), auth.uid(), 'pending', p_role, now(), now() + interval '14 days') returning id into v_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data) values (p_business_id, auth.uid(), 'staff_invited', 'business_invitation', v_id, jsonb_build_object('email', v_email, 'role', p_role));
  return v_id;
end $function$;

-- ---- replaced: public.zella_resend_invitation(uuid)
CREATE OR REPLACE FUNCTION public.zella_resend_invitation(p_invitation_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare i public.business_invitations;
begin
  select * into i from public.business_invitations where id = p_invitation_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if not public.zella_has_role(i.business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_invite_email_gate (D-187): while invitation emails are off, Send again changes nothing. The switch's own lock,
     shared: a switch change waits for this resend, and this read sees one that committed first (CodeAnt on #704) */
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:auth_invite_emails_live:', 0));
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'auth_invite_emails_live'), false) is not true then raise exception 'INVITE_EMAILS_OFF'; end if;
  /* D-199: Send again's limits and re-dating moved to zella_staff_invite_resend, which staff-invite runs right before the
     email; this call changes and counts nothing */
  return;
  if i.status not in ('pending', 'sent', 'failed', 'expired') then raise exception 'CANNOT_RESEND'; end if;
  /* zella_invitation_limits: once every 10 minutes per invitation, and the business's invitation limits */
  -- only after an email actually went out (status sent): a resend that sent nothing can be tried again at once
  if i.status = 'sent' and i.invited_at is not null and i.invited_at > now() - interval '10 minutes' then raise exception 'RESEND_TOO_SOON'; end if;
  if not public.zella_rate_limit('invite:business:' || i.business_id::text || ':h', 20, 3600)
     or not public.zella_rate_limit_day('invite:business:' || i.business_id::text || ':d', 60, i.business_id) then
    raise exception 'TOO_MANY_INVITES';
  end if;
  update public.business_invitations set status = 'pending', reminder_count = 0, last_reminded_at = null, last_error = null, invited_at = now(), expires_at = now() + interval '14 days', updated_at = now() where id = i.id;
end $function$;

do $$
declare s text;
begin
  for s in select unnest(array['public.zella_appointment_timezone_trg()', 'public.zella_business_timezone_follow_trg()', 'public.zella_rate_limit_day(text,integer,uuid)']) loop
    execute format('revoke all on function %s from public, anon, authenticated', s::regprocedure);
  end loop;
end $$;

commit;
