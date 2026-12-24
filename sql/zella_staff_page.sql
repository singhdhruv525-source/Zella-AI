-- Zella Voice: the Staff page (D-383; REQ-CRM-23, UX-3, TEN-9). A person on the schedule and their sign in are one person, time off is asked for and approved.
-- Rules DB-3 (version guards), NN-1 and TEN-5 (one business only), SEC-6 and SEC-7 (execute rights), NN-6 (the database decides).
--   1. staff_members.user_id: the member of this business the person signs in as (one person each). Written only by this file's functions: a direct change is
--      refused. business_invitations.staff_id: the person an invitation is for; when they join, the two are linked.
--   2. Changed, each kept in zella_function_archive: zella_request_time_off (a team member asks for their own time off only, a manager's is approved at once,
--      never twice for the same days, and only those who decide are told, without the reason: the whole team was told, with it) and zella_decide_time_off (whole days are held as whole days, and the last day is named rightly).
--   3. New: zella_staff_page, zella_staff_schedule, zella_staff_person, zella_time_off_list, zella_time_off_remove, zella_staff_role_set (the owner only),
--      zella_staff_link, zella_staff_invite_person, zella_staff_deactivate, and their helpers.
--   4. Why somebody is off is read by those who decide and the person only: the requests' read policy, and the reason no longer copied to the calendar's block, nor left on the blocks made before.
-- Who: owners, admins and managers read everyone and change hours and time off; owners and admins invite, link and deactivate; the owner changes roles; a team
-- member reads who works when and their own time off, with no phone number, email or customer of another person. Viewers read nothing here.
-- Verify: tests/staff_page/run.sh (isolated database only). Rollback: sql/rollback/zella_staff_page_rollback.sql. Needs the owner's approval (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

create or replace function pg_temp.olds() returns table (sig text, want text, mine text) language sql as $$ values
/*olds*/
  ('public.zella_request_time_off(uuid,uuid,timestamp with time zone,timestamp with time zone,text)', '00cedf824420289f0b0f30bf4de6323c', '19803d8f2c48cc358e75e931906ab841'),
  ('public.zella_decide_time_off(uuid,boolean)', '08598ad6b90bf4eb23f8c7d036979901', 'ea60c060fe06b630f68f0fa38ed2b428')
/*end*/ $$;
create or replace function pg_temp.news() returns text[] language sql as $$ select array['zella_staff_link_guard', 'zella_staff_whose', 'zella_staff_leave_guard', 'zella_staff_joined_link', 'zella_staff_gate', 'zella_staff_mine', 'zella_staff_name', 'zella_staff_page', 'zella_staff_schedule', 'zella_staff_person', 'zella_time_off_affects', 'zella_time_off_reason', 'zella_time_off_list', 'zella_time_off_remove', 'zella_staff_link', 'zella_staff_invite_person', 'zella_staff_role_set', 'zella_staff_deactivate'] $$;
create or replace function pg_temp.newsum() returns text language sql as $$ select count(*) || ' ' || md5(coalesce(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C"), ''))
  from pg_proc where pronamespace = 'public'::regnamespace and proname = any (pg_temp.news()) $$;
do $$
declare r record; v_old integer; v_mine integer; v_new text := pg_temp.newsum();
begin
  for r in select * from (values
/*deps*/
  ('public.zella_calendar_hours(uuid,date[])', '02b2ae22ce0ce49cc7ad48063a90d4a5'),
  ('public.zella_can_manage(uuid)', '3a5ca2b345a16470e6bff8a5f7bd4a28'),
  ('public.zella_can_edit(uuid)', '15313da361cafa0399f81d2c674a9b6d'),
  ('public.zella_mfa_satisfied()', '2a448f1e76356f4cf38478127cc83ce3'),
  ('public.zella_subject_time_zone(uuid,uuid)', '2807ee58552e0d33dd84c1eab7ed3663'),
  ('public.zella_invite_staff(uuid,text,text,text)', '81c3bb25200248554758125556f57ad0'),
  ('public.zella_offboard_member(uuid,uuid,uuid)', '921a37106d55c769148c59a595ff0158'),
  ('public.zella_staff_deactivated()', '3632643764f8f92f9ffbb3c742632789'),
  ('public.zella_handle_staff_unavailable(uuid,uuid,timestamp with time zone,timestamp with time zone,text)', 'ae66404dca1234044bb7d48ba2b88ea1'),
  ('public.zella_accept_staff_invitations_v2()', '3b8b6574c1cfb14b0cd79dfcc13ab5ba')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want), count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = mine) into v_old, v_mine from pg_temp.olds();
  if v_old = 2 and v_new like '0 %' and not exists (select 1 from pg_attribute where attrelid = 'public.staff_members'::regclass and attname = 'user_id' and not attisdropped) then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    select 'zella_staff_page', sig, pg_get_functiondef(to_regprocedure(sig)), want from pg_temp.olds();
  elsif v_mine = 2 and v_new = '18 8263bd2366559b6b591448494ab59cb3' then
    if (select count(*) from pg_temp.olds() o join public.zella_function_archive z on z.migration = 'zella_staff_page' and z.signature = o.sig and z.definition_md5 = o.want and md5(z.definition) = o.want) <> 2 then
      raise exception 'VERSION_MISMATCH: an archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: a function is neither the version this file replaces nor this file''s';
  end if;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 1. One person: their schedule and their sign in
alter table public.staff_members add column if not exists user_id uuid;
comment on column public.staff_members.user_id is 'The member of this business this person signs in as (D-383); null: they have no sign in here. Written only by zella_staff_link and when they join';
alter table public.business_invitations add column if not exists staff_id uuid;
comment on column public.business_invitations.staff_id is 'The person on the schedule this invitation is for (D-383): linked to their sign in when they join';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'staff_members_user_same_biz') then
    alter table public.staff_members add constraint staff_members_user_same_biz foreign key (business_id, user_id) references public.business_members (business_id, user_id) on delete set null (user_id);
    alter table public.business_invitations add constraint business_invitations_staff_same_biz foreign key (business_id, staff_id) references public.staff_members (business_id, id) on delete set null (staff_id);
  end if;
end $$;
create unique index if not exists staff_members_one_person_each on public.staff_members (business_id, user_id) where user_id is not null;
create index if not exists business_invitations_staff_idx on public.business_invitations (business_id, staff_id) where staff_id is not null;

-- the app writes staff_members itself (a manager's hours and names), so the link is kept from it: who somebody signs in as is not a manager's to change
create or replace function public.zella_staff_link_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') and new.user_id is not null and (tg_op = 'INSERT' or new.user_id is distinct from old.user_id)
     or tg_op = 'UPDATE' and current_user in ('authenticated', 'anon') and new.user_id is distinct from old.user_id then
    raise exception 'NOT_ALLOWED' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists zella_staff_link_guard on public.staff_members;
create trigger zella_staff_link_guard before insert or update of user_id on public.staff_members for each row execute function public.zella_staff_link_guard();

-- whose place this is: the sign in it is linked to, or, while nobody linked it yet, the member here who signs in with its email address
create or replace function public.zella_staff_whose(p_business_id uuid, p_user_id uuid, p_email text) returns uuid language sql stable security definer set search_path = public as $$
  select coalesce(p_user_id, (select m.user_id from public.business_members m join auth.users u on u.id = m.user_id
     where m.business_id = p_business_id and m.status = 'active' and lower(u.email) = lower(btrim(p_email)) limit 1))
$$;

-- who may be taken off the schedule: the owner's place is the owner's alone to give up, an Admin's the owner's, and nobody else takes away their own (review of #1011).
-- On the table itself, so the page, the app's own writes and a deletion all meet it. Somebody who isn't a member here is stopped by the policies, not by this.
-- A place is judged by whose it was before the change, and it isn't given to somebody else or its email address changed first to get around that: the same people may
create or replace function public.zella_staff_leave_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare v_me text; v_them text; v_who uuid; v_leaves boolean := old.is_active and (tg_op = 'DELETE' or not new.is_active); v_moved boolean := false; v_renamed boolean := false;
begin
  if auth.uid() is null then return case when tg_op = 'DELETE' then old else new end; end if;
  v_who := public.zella_staff_whose(old.business_id, old.user_id, old.email);
  if tg_op = 'UPDATE' then
    v_moved := new.user_id is distinct from old.user_id and new.user_id is distinct from v_who;   -- linking it to the person it already is, is no move
    v_renamed := lower(btrim(new.email)) is distinct from lower(btrim(old.email));
  end if;
  if v_who is not null and (v_leaves or v_moved or v_renamed) then
    select m.role into v_me from public.business_members m where m.business_id = old.business_id and m.user_id = auth.uid() and m.status = 'active';
    select m.role into v_them from public.business_members m where m.business_id = old.business_id and m.user_id = v_who and m.status = 'active';
    if v_me <> 'owner' then
      if (v_leaves or v_moved) and v_who = auth.uid() then raise exception 'NOT_YOURSELF' using errcode = '42501'; end if;
      if v_them in ('owner', 'admin') and v_who <> auth.uid() then raise exception 'OWNER_ONLY' using errcode = '42501'; end if;
    end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
drop trigger if exists zella_staff_leave_guard on public.staff_members;
create trigger zella_staff_leave_guard before delete or update of is_active, email, user_id on public.staff_members for each row execute function public.zella_staff_leave_guard();

-- they joined: their schedule is theirs. It never stops them joining: somebody linked meanwhile keeps their link
create or replace function public.zella_staff_joined_link() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.staff_members s set user_id = new.auth_user_id, updated_at = now()
   where s.id = new.staff_id and s.business_id = new.business_id
     and not exists (select 1 from public.business_members o where o.business_id = s.business_id and o.user_id = s.user_id and o.status = 'active')
     and exists (select 1 from public.business_members m where m.business_id = new.business_id and m.user_id = new.auth_user_id)
     and not exists (select 1 from public.staff_members x where x.business_id = new.business_id and x.user_id = new.auth_user_id);
  return null;
end $$;
drop trigger if exists zella_staff_joined_link on public.business_invitations;
create trigger zella_staff_joined_link after update of status on public.business_invitations for each row
  when (new.status = 'accepted' and old.status is distinct from 'accepted' and new.staff_id is not null and new.auth_user_id is not null) execute function public.zella_staff_joined_link();

---------------------------------------------------------------------------------------------------------------------
-- 2. Who asks: the caller's role here, or refused. p_need: 'read' (all but viewers), 'manage' (owner, admin, manager), 'access' (owner, admin), 'owner'
create or replace function public.zella_staff_gate(p_business_id uuid, p_need text) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_role text;
begin
  select m.role into v_role from public.business_members m where m.business_id = p_business_id and m.user_id = auth.uid() and m.status = 'active';
  if v_role is null or not (v_role = any (case p_need when 'read' then array['owner', 'admin', 'manager', 'staff'] when 'manage' then array['owner', 'admin', 'manager']
       when 'access' then array['owner', 'admin'] when 'owner' then array['owner'] else '{}'::text[] end)) then
    raise exception 'NOT_ALLOWED' using errcode = '42501';
  end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  return v_role;
end $$;

create or replace function public.zella_staff_mine(p_business_id uuid) returns uuid language sql stable security definer set search_path = public as $$
  select s.id from public.staff_members s where s.business_id = p_business_id and s.user_id = auth.uid() and auth.uid() is not null
$$;

create or replace function public.zella_staff_name(p_user_id uuid) returns text language sql stable security definer set search_path = public as $$
  select nullif(btrim(concat_ws(' ', p.first_name, p.last_name)), '') from public.profiles p where p.id = p_user_id
$$;

---------------------------------------------------------------------------------------------------------------------
-- 3. The page
create or replace function public.zella_staff_page(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_role text := public.zella_staff_gate(p_business_id, 'read'); v_lead boolean := v_role in ('owner', 'admin', 'manager'); v_access boolean := v_role in ('owner', 'admin');
        v_mine uuid := public.zella_staff_mine(p_business_id);
begin
  return jsonb_build_object('role', v_role, 'can_manage', v_lead, 'can_access', v_access, 'can_set_roles', v_role = 'owner', 'me', auth.uid(), 'my_staff_id', v_mine,
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'title', s.title, 'color', s.color, 'is_active', s.is_active, 'working_hours', s.working_hours, 'sort_order', s.sort_order)
          || case when v_lead or s.id = v_mine then jsonb_build_object('phone', s.phone, 'email', s.email) else '{}'::jsonb end
          || case when v_lead then jsonb_build_object('user_id', case when m.status = 'active' then s.user_id end, 'role', case when m.status = 'active' then m.role end,
                'joined_at', coalesce(m.created_at, s.created_at), 'urgent_texts', case when m.status = 'active' then m.sms_alerts end,
                -- the owner's or an Admin's place, or one's own, linked or not: the page doesn't offer what zella_staff_leave_guard refuses
                'kept', v_role <> 'owner' and exists (select 1 from public.business_members k where k.business_id = s.business_id and k.status = 'active' and (k.role in ('owner', 'admin') or k.user_id = auth.uid())
                          and k.user_id = public.zella_staff_whose(s.business_id, s.user_id, s.email))) else '{}'::jsonb end order by s.sort_order, s.name, s.id)
        from public.staff_members s left join public.business_members m on m.business_id = s.business_id and m.user_id = s.user_id
       where s.business_id = p_business_id and (v_lead or s.is_active)), '[]'::jsonb),
    -- members who aren't on the schedule (an owner who takes no appointments)
    'members', case when v_lead then coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', coalesce(public.zella_staff_name(m.user_id), 'Team member'), 'role', m.role, 'joined_at', m.created_at,
          'urgent_texts', m.sms_alerts) order by m.created_at, m.id)
        from public.business_members m where m.business_id = p_business_id and m.status = 'active'
         and not exists (select 1 from public.staff_members s where s.business_id = m.business_id and s.user_id = m.user_id)), '[]'::jsonb) else '[]'::jsonb end,
    'invitations', case when v_access then coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'staff_id', i.staff_id, 'email', i.email, 'name', i.owner_name, 'role', i.role,
          'status', case when i.status in ('pending', 'sent') and i.expires_at <= now() then 'expired' else i.status end, 'invited_at', i.invited_at, 'expires_at', i.expires_at,
          'failed', i.last_error is not null) order by i.invited_at desc, i.id)
        from public.business_invitations i where i.business_id = p_business_id and i.role <> 'owner' and i.status in ('pending', 'sent', 'failed', 'expired')), '[]'::jsonb) else '[]'::jsonb end,
    'time_off_waiting', (select count(*) from public.time_off_requests r where r.business_id = p_business_id and r.status = 'pending' and r.to_at > now() and (v_lead or r.staff_id = v_mine)));
end $$;

-- who works when, up to 8 days: a manager reads every appointment, a team member their own; another person's is only the time that is taken
create or replace function public.zella_staff_schedule(p_business_id uuid, p_from timestamptz, p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_lead boolean := public.zella_staff_gate(p_business_id, 'read') in ('owner', 'admin', 'manager'); v_mine uuid := public.zella_staff_mine(p_business_id); v_tz text := public.zella_subject_time_zone(p_business_id, null);
begin
  if p_from is null or p_to is null or p_to <= p_from or p_to - p_from > interval '8 days 2 hours' then raise exception 'BAD_DATES' using errcode = '22023'; end if;
  return jsonb_build_object(
    'days', (select jsonb_agg(jsonb_build_object('day', h.day, 'closed', h.closed, 'opens', lpad((h.opens / 60)::text, 2, '0') || ':' || lpad((h.opens % 60)::text, 2, '0'),
               'closes', lpad((h.closes / 60)::text, 2, '0') || ':' || lpad((h.closes % 60)::text, 2, '0'), 'label', h.label) order by h.day)
        from public.zella_calendar_hours(p_business_id, (select array_agg(d::date) from generate_series((p_from at time zone v_tz)::date, ((p_to - interval '1 second') at time zone v_tz)::date, interval '1 day') d)) h),
    'bookings', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'staff_id', a.staff_id, 'start', a.start_time, 'end', a.end_time, 'status', a.status, 'arrived', a.checked_in_at is not null)
          || case when v_lead or a.staff_id = v_mine then jsonb_build_object('title', a.title, 'who', nullif(btrim(concat_ws(' ', c.first_name, c.last_name)), '')) else '{}'::jsonb end order by a.start_time, a.id)
        from public.appointments a left join public.customers c on c.id = a.customer_id and c.business_id = a.business_id
       where a.business_id = p_business_id and a.staff_id is not null and a.status not in ('cancelled', 'no_show') and coalesce(a.booking_state, 'confirmed') = 'confirmed' and a.start_time < p_to and a.end_time > p_from), '[]'::jsonb),
    'blocks', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'staff_id', b.staff_id, 'start', b.start_time, 'end', b.end_time, 'all_day', b.all_day, 'time_off', coalesce(b.source, '') = 'time_off' or b.all_day) order by b.start_time, b.id)
        from public.blocked_times b where b.business_id = p_business_id and b.resource_id is null and b.start_time < p_to and b.end_time > p_from), '[]'::jsonb));
end $$;

-- one person: a manager reads anyone, a team member themselves
create or replace function public.zella_staff_person(p_business_id uuid, p_staff_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_lead boolean := public.zella_staff_gate(p_business_id, 'read') in ('owner', 'admin', 'manager'); v_tz text := public.zella_subject_time_zone(p_business_id, null); v_day date; v_week date; v_today timestamptz;
begin
  if not v_lead and p_staff_id is distinct from public.zella_staff_mine(p_business_id) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not exists (select 1 from public.staff_members s where s.id = p_staff_id and s.business_id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  v_day := (now() at time zone v_tz)::date; v_week := date_trunc('week', v_day)::date; v_today := v_day::timestamp at time zone v_tz;
  return (select jsonb_build_object('booked', count(*) filter (where a.start_time >= now() - interval '30 days' and a.start_time < now()),
          'completed', count(*) filter (where a.status = 'completed' and a.start_time >= now() - interval '30 days' and a.start_time < now()),
          'no_shows', count(*) filter (where a.status = 'no_show' and a.start_time >= now() - interval '30 days' and a.start_time < now()))
        from public.appointments a where a.business_id = p_business_id and a.staff_id = p_staff_id and a.status <> 'cancelled' and coalesce(a.booking_state, 'confirmed') = 'confirmed' and a.start_time >= now() - interval '30 days')
    || jsonb_build_object(
      'weeks', (select jsonb_agg(jsonb_build_object('week', w.d, 'count', (select count(*) from public.appointments a where a.business_id = p_business_id and a.staff_id = p_staff_id and a.status <> 'cancelled'
              and coalesce(a.booking_state, 'confirmed') = 'confirmed' and a.start_time >= w.d::timestamp at time zone v_tz and a.start_time < (w.d + 7)::timestamp at time zone v_tz)) order by w.d)
          from (select v_week - 7 * g d from generate_series(0, 6) g) w),
      'today', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'start', a.start_time, 'end', a.end_time, 'status', a.status, 'arrived', a.checked_in_at is not null, 'title', a.title,
              'who', nullif(btrim(concat_ws(' ', c.first_name, c.last_name)), '')) order by a.start_time, a.id)
          from public.appointments a left join public.customers c on c.id = a.customer_id and c.business_id = a.business_id
         where a.business_id = p_business_id and a.staff_id = p_staff_id and a.status <> 'cancelled' and coalesce(a.booking_state, 'confirmed') = 'confirmed'
           and a.start_time >= v_today and a.start_time < (v_day + 1)::timestamp at time zone v_tz), '[]'::jsonb),
      'time_off', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'start', b.start_time, 'end', b.end_time, 'all_day', b.all_day, 'reason', public.zella_time_off_reason(b.business_id, b.id, b.reason)) order by b.start_time)
          from (select * from public.blocked_times b where b.business_id = p_business_id and b.staff_id = p_staff_id and (coalesce(b.source, '') = 'time_off' or b.all_day) and b.connection_id is null and b.end_time > now()
                 order by b.start_time limit 6) b), '[]'::jsonb));
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 4. Time off
-- who reads the requests, and their reasons: owners, admins and managers, and the person. Every member could
drop policy if exists time_off_requests_read on public.time_off_requests;
create policy time_off_requests_read on public.time_off_requests for select to authenticated using (public.zella_can_manage(business_id)
  or exists (select 1 from public.staff_members s where s.id = time_off_requests.staff_id and s.business_id = time_off_requests.business_id and s.user_id = (select auth.uid()) and public.zella_can_edit(s.business_id)));

-- the appointments in these times that would have to move
create or replace function public.zella_time_off_affects(p_business_id uuid, p_staff_id uuid, p_from timestamptz, p_to timestamptz) returns bigint
language sql stable security definer set search_path = public as $$
  select count(*) from public.appointments a where a.business_id = p_business_id and a.staff_id = p_staff_id and a.status in ('scheduled', 'confirmed') and coalesce(a.booking_state, 'confirmed') = 'confirmed'
     and a.start_time > now() and a.start_time < p_to and a.end_time > p_from
$$;

-- time off approved before this file copied its reason to the calendar's block, which the whole team reads. The reason stays on the request; a block no request explains is left alone
update public.blocked_times b set reason = 'Time off' from public.time_off_requests r
 where r.business_id = b.business_id and r.blocked_time_id = b.id and b.source = 'time_off' and b.reason is distinct from 'Time off';

-- why: from the request, or what was typed for a whole day blocked in the calendar
create or replace function public.zella_time_off_reason(p_business_id uuid, p_block_id uuid, p_typed text) returns text
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from public.time_off_requests r where r.business_id = p_business_id and r.blocked_time_id = p_block_id)
    then (select r.reason from public.time_off_requests r where r.business_id = p_business_id and r.blocked_time_id = p_block_id order by r.created_at desc limit 1) else p_typed end
$$;

create or replace function public.zella_time_off_list(p_business_id uuid, p_past boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_lead boolean := public.zella_staff_gate(p_business_id, 'read') in ('owner', 'admin', 'manager'); v_mine uuid := public.zella_staff_mine(p_business_id);
begin
  return jsonb_build_object(
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'staff_id', r.staff_id, 'name', s.name, 'start', r.from_at, 'end', r.to_at, 'reason', r.reason,
          'affects', public.zella_time_off_affects(p_business_id, r.staff_id, r.from_at, r.to_at)) order by r.from_at, r.id)
        from public.time_off_requests r join public.staff_members s on s.id = r.staff_id
       where r.business_id = p_business_id and r.status = 'pending' and r.to_at > now() and (v_lead or r.staff_id = v_mine)), '[]'::jsonb),
    'approved', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'staff_id', b.staff_id, 'name', s.name, 'start', b.start_time, 'end', b.end_time, 'all_day', b.all_day)
          || case when v_lead or b.staff_id = v_mine then jsonb_build_object('reason', public.zella_time_off_reason(b.business_id, b.id, b.reason)) else '{}'::jsonb end order by case when p_past then b.start_time end desc, b.start_time, b.id)
        from (select * from public.blocked_times b where b.business_id = p_business_id and b.staff_id is not null and (coalesce(b.source, '') = 'time_off' or b.all_day) and b.connection_id is null
                 and case when p_past then b.end_time <= now() and b.end_time > now() - interval '1 year' else b.end_time > now() end
               order by case when p_past then b.start_time end desc, b.start_time limit 200) b join public.staff_members s on s.id = b.staff_id), '[]'::jsonb));
end $$;

CREATE OR REPLACE FUNCTION public.zella_decide_time_off(p_request_id uuid, p_approve boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.time_off_requests%rowtype; v_name text; v_block uuid; v_tz text; v_days text;
begin
  select * into r from public.time_off_requests where id = p_request_id for update;
  if not found or not public.zella_can_manage(r.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;   -- zella_staff_page
  if p_approve is null then raise exception 'INVALID_INPUT' using errcode = '22023'; end if;
  if r.status <> 'pending' then raise exception 'ALREADY_DECIDED'; end if;
  select name into v_name from public.staff_members where id = r.staff_id;
  v_tz := public.zella_subject_time_zone(r.business_id, null);
  if p_approve then
    /* zella_staff_page: whole days are held as whole days. The reason stays on the request: the whole team reads the calendar's blocks, and their reason goes into
       the notes of the appointments they move */
    insert into public.blocked_times (business_id, title, reason, start_time, end_time, all_day, staff_id, created_by, source)
    values (r.business_id, 'Time off: ' || coalesce(v_name, 'staff'), 'Time off', r.from_at, r.to_at,
            (r.from_at at time zone v_tz)::time = '00:00' and (r.to_at at time zone v_tz)::time = '00:00', r.staff_id, auth.uid(), 'time_off')
    returning id into v_block;
  end if;
  update public.time_off_requests set status = case when p_approve then 'approved' else 'declined' end, decided_by = auth.uid(), decided_at = now(), blocked_time_id = v_block where id = r.id;
  /* zella_staff_page: the last day is the day it ends in, not the midnight after it; a person who decides on their own isn't told */
  v_days := to_char(r.from_at at time zone v_tz, 'Mon FMDD');
  if v_days <> to_char((r.to_at - interval '1 second') at time zone v_tz, 'Mon FMDD') then v_days := v_days || ' to ' || to_char((r.to_at - interval '1 second') at time zone v_tz, 'Mon FMDD'); end if;
  if r.requested_by is not null and r.requested_by <> auth.uid() then
    perform public.zella_notify(r.business_id, 'time_off_decision', case when p_approve then 'Time off approved' else 'Time off declined' end,
      coalesce(v_name, 'Staff') || ': ' || v_days, 'info', 'team', r.id, r.requested_by);
  end if;
  return case when p_approve then 'approved' else 'declined' end;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_request_time_off(p_business_id uuid, p_staff_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_reason text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_name text; v_user uuid; v_reason text := nullif(left(trim(coalesce(p_reason, '')), 200), ''); v_lead boolean := public.zella_can_manage(p_business_id);
begin
  if not public.zella_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;   -- zella_staff_page
  /* zella_staff_page: the person's row is held, so the same days are never asked for twice at the same moment; a team member asks for themselves only */
  select name, user_id into v_name, v_user from public.staff_members where id = p_staff_id and business_id = p_business_id and is_active for update;
  if not v_lead and v_user is distinct from auth.uid() then raise exception 'NOT_ALLOWED'; end if;
  if v_name is null then raise exception 'UNKNOWN_STAFF'; end if;
  if p_from is null or p_to is null or p_to <= p_from or p_to < now() or p_to - p_from > interval '60 days' then raise exception 'BAD_DATES'; end if;
  if exists (select 1 from public.time_off_requests r where r.business_id = p_business_id and r.staff_id = p_staff_id and r.status = 'pending' and r.from_at < p_to and r.to_at > p_from)
     or exists (select 1 from public.blocked_times b where b.business_id = p_business_id and b.staff_id = p_staff_id and (coalesce(b.source, '') = 'time_off' or b.all_day) and b.connection_id is null
                  and b.start_time < p_to and b.end_time > p_from) then raise exception 'TIME_OFF_OVERLAPS'; end if;
  insert into public.time_off_requests (business_id, staff_id, requested_by, from_at, to_at, reason)
  values (p_business_id, p_staff_id, auth.uid(), p_from, p_to, v_reason) returning id into v_id;
  if v_lead then   -- a manager adds it: approved at once, and the person is told
    perform public.zella_decide_time_off(v_id, true);
    if v_user is not null and v_user <> auth.uid() then
      perform public.zella_notify(p_business_id, 'time_off_decision', 'Time off added', v_name || ': open Time off to see the dates.', 'info', 'team', v_id, v_user);
    end if;
  else
    /* zella_staff_page: told to those who decide, one by one, without the reason; it was told to the whole team with it */
    perform public.zella_notify(p_business_id, 'time_off_request', 'Time off requested: ' || v_name, 'Open Time off to approve or decline.', 'info', 'team', v_id, m.user_id)
       from public.business_members m where m.business_id = p_business_id and m.status = 'active' and m.role in ('owner', 'admin', 'manager');
  end if;
  return v_id;
end $function$;

-- p_id: a request that waits (withdrawn by the person or a manager), or approved time off (a manager's to remove; the time can be booked again)
create or replace function public.zella_time_off_remove(p_business_id uuid, p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare v_lead boolean := public.zella_staff_gate(p_business_id, 'read') in ('owner', 'admin', 'manager'); r public.time_off_requests%rowtype;
begin
  select * into r from public.time_off_requests where id = p_id and business_id = p_business_id for update;
  if found then
    if not v_lead and r.staff_id is distinct from public.zella_staff_mine(p_business_id) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
    if r.status <> 'pending' then raise exception 'ALREADY_DECIDED'; end if;
    update public.time_off_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now() where id = r.id;
    return 'withdrawn';
  end if;
  if not v_lead then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  update public.time_off_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now() where business_id = p_business_id and blocked_time_id = p_id;
  delete from public.blocked_times b where b.id = p_id and b.business_id = p_business_id and b.staff_id is not null and (coalesce(b.source, '') = 'time_off' or b.all_day) and b.connection_id is null;
  if not found then raise exception 'NOT_FOUND'; end if;
  return 'removed';
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 5. Access
create or replace function public.zella_staff_link(p_business_id uuid, p_staff_id uuid, p_user_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_staff_gate(p_business_id, 'access');
  perform 1 from public.staff_members s where s.id = p_staff_id and s.business_id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if p_user_id is not null and not exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = p_user_id and m.status = 'active') then raise exception 'TARGET_NOT_ACTIVE'; end if;
  begin
    update public.staff_members set user_id = p_user_id, updated_at = now() where id = p_staff_id;
  exception when unique_violation then raise exception 'ALREADY_LINKED'; end;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'staff.sign_in_linked', 'staff_member', p_staff_id, jsonb_build_object('user_id', p_user_id));
end $$;

create or replace function public.zella_staff_invite_person(p_business_id uuid, p_staff_id uuid, p_role text) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.staff_members%rowtype; v_id uuid;
begin
  perform public.zella_staff_gate(p_business_id, 'access');
  select * into s from public.staff_members where id = p_staff_id and business_id = p_business_id and is_active for update;
  if not found then raise exception 'UNKNOWN_STAFF'; end if;
  if exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = s.user_id and m.status = 'active') then raise exception 'ALREADY_A_MEMBER'; end if;
  if exists (select 1 from public.business_invitations i where i.business_id = p_business_id and i.staff_id = p_staff_id and i.status in ('pending', 'sent') and (i.expires_at is null or i.expires_at > now())) then raise exception 'ALREADY_INVITED'; end if;
  v_id := public.zella_invite_staff(p_business_id, s.email, s.name, p_role);
  update public.business_invitations set staff_id = p_staff_id where id = v_id;
  return v_id;
end $$;

-- only the owner changes a role (ARCHITECTURE §27), never their own or another owner's (an ownership transfer does that), and only from what the page showed
create or replace function public.zella_staff_role_set(p_business_id uuid, p_user_id uuid, p_role text, p_expected text) returns text
language plpgsql security definer set search_path = public as $$
declare m record;
begin
  perform public.zella_staff_gate(p_business_id, 'owner');
  if p_role is null or p_role not in ('admin', 'manager', 'staff', 'viewer') then raise exception 'BAD_ROLE' using errcode = '22023'; end if;
  perform 1 from public.businesses where id = p_business_id for no key update;   -- one change to this business's members at a time
  select role, status into m from public.business_members where business_id = p_business_id and user_id = p_user_id for update;
  if not found or m.status <> 'active' then raise exception 'TARGET_NOT_ACTIVE'; end if;
  if m.role = 'owner' then raise exception 'ONE_OWNER_ONLY'; end if;
  if m.role is distinct from p_expected then raise exception 'CHANGED_SINCE'; end if;
  if m.role = p_role then return p_role; end if;
  update public.business_members set role = p_role where business_id = p_business_id and user_id = p_user_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, auth.uid(), 'member.role_changed', 'business_member', null, jsonb_build_object('user_id', p_user_id, 'role', m.role), jsonb_build_object('user_id', p_user_id, 'role', p_role));
  perform public.zella_notify(p_business_id, 'member_role_changed', 'Your role changed', 'You are now ' || case when p_role = 'admin' then 'an Admin' when p_role = 'staff' then 'Staff' else 'a ' || initcap(p_role) end || '.', 'info', 'team', null, p_user_id);
  return p_role;
end $$;

-- they no longer work here: no new bookings, their appointments go to Tasks to be rescheduled (zella_staff_deactivated), and their access goes with it when asked
create or replace function public.zella_staff_deactivate(p_business_id uuid, p_staff_id uuid, p_remove_access boolean default false, p_reassign_to uuid default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare s public.staff_members%rowtype; v_n bigint;
begin
  perform public.zella_staff_gate(p_business_id, case when p_remove_access then 'access' else 'manage' end);
  select * into s from public.staff_members where id = p_staff_id and business_id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if not s.is_active then raise exception 'ALREADY_INACTIVE'; end if;
  if p_remove_access and s.user_id = auth.uid() then raise exception 'NOT_YOURSELF'; end if;
  v_n := public.zella_time_off_affects(p_business_id, p_staff_id, now(), now() + interval '365 days');
  if p_remove_access and exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = s.user_id and m.status = 'active') then
    perform public.zella_offboard_member(p_business_id, s.user_id, p_reassign_to);
  end if;
  update public.staff_members set is_active = false, updated_at = now() where id = p_staff_id;   -- zella_staff_leave_guard refuses the owner's, an Admin's or one's own, and then nothing here is done
  update public.time_off_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now() where business_id = p_business_id and staff_id = p_staff_id and status = 'pending';
  return v_n;
end $$;

revoke all on function public.zella_staff_deactivate(uuid,uuid,boolean,uuid), public.zella_staff_gate(uuid,text), public.zella_staff_invite_person(uuid,uuid,text), public.zella_staff_joined_link(), public.zella_staff_leave_guard(), public.zella_staff_link(uuid,uuid,uuid), public.zella_staff_link_guard(), public.zella_staff_mine(uuid), public.zella_staff_name(uuid), public.zella_staff_page(uuid), public.zella_staff_person(uuid,uuid), public.zella_staff_role_set(uuid,uuid,text,text), public.zella_staff_schedule(uuid,timestamptz,timestamptz), public.zella_staff_whose(uuid,uuid,text), public.zella_time_off_affects(uuid,uuid,timestamptz,timestamptz), public.zella_time_off_list(uuid,boolean), public.zella_time_off_reason(uuid,uuid,text), public.zella_time_off_remove(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.zella_staff_deactivate(uuid,uuid,boolean,uuid), public.zella_staff_invite_person(uuid,uuid,text), public.zella_staff_link(uuid,uuid,uuid), public.zella_staff_page(uuid), public.zella_staff_person(uuid,uuid), public.zella_staff_role_set(uuid,uuid,text,text), public.zella_staff_schedule(uuid,timestamptz,timestamptz), public.zella_time_off_list(uuid,boolean), public.zella_time_off_remove(uuid,uuid) to authenticated;
commit;
