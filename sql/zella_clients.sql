-- Zella Voice: the CRM's Clients page (REQ-CRM-05, REQ-CRM-07; the page the owner approved on 24 Dec 2026).
-- Rules DB-3 (version guards), NN-1 and TEN-5 (every link stays inside its business), NN-6 (the database decides), PRV-5 (erasure),
-- PRV-7 (no words in the audit trail), D-363 (a business sees "Zella Voice", never who at Zella Voice), SCL-1 (the server pages).
-- Purpose: what the page shows, in one round trip each, by rules kept in one place (zella_client_rows):
--   a VISIT is a day with a booking that happened: completed, or confirmed and over (not cancelled, a no-show, a request or a hold). Two
--     bookings on one day are one visit. The usual gap is the average days between visits, from the third visit on.
--   a CLIENT is anyone not archived who has no lead stage (added as a client, a walk-in), was won, or has visited. Everyone else with a
--     stage is a lead: new, talking (contacted), fit (qualified, quote sent) or lost (unqualified too). So nobody is on both sides of the page.
--   the GROUPS: new (a client since this month), regular (3 or more visits in 12 months, and not away), away (2 or more visits, the last
--     one longer ago than 90 days and than twice their usual gap, nothing booked), birthday (today or the 6 days after; 29 February is kept
--     on the 28th in other years). Days are the business's own.
--   1. zella_clients_groups, zella_clients_list, zella_client_card, zella_client_story, zella_client_files, zella_leads_board: read only.
--   2. customer_notes, new: the team's notes on a person, written only by zella_client_note and removed by zella_client_note_remove. They
--      follow a merge (zella_merge_customers moves every table with customer_id), go with an erasure (zella_client_notes_erased), a deleted
--      customer or business, are in both exports, and stop with a failed payment like other business data.
--   3. Replaced (each kept in zella_function_archive): zella_export_tables and zella_export_customer_data, which now name the notes.
-- Money is shown only to those customer_charges shows it to (zella_can_edit). A call shows only as calls_view shows it. The read functions
-- are security definer with their own checks, because row security on 200,000 bookings asks the same question for every row.
-- Order: after zella_task_board (its zella_task_person names people) and before the web app.
-- Verify: tests/clients_page/run.sh (isolated database only). Rollback: sql/rollback/zella_clients_rollback.sql.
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

create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
/*mine*/
  ('public.zella_export_tables()', 'e455022d5985aaa5afd8b9423b3f2e22'),
  ('public.zella_export_customer_data(uuid,uuid)', 'a99efaea8b3089bfacdee3276594eb2d'),
  ('public.zella_client_notes_erased()', '719c700246a7da1ecb2a7bff71c45492'),
  ('public.zella_clients_gate(uuid)', 'a0ea02c09ed13b8c40edc66458d78310'),
  ('public.zella_client_words(text,integer)', '9ad495f9e65820b0e425215dd0f5badd'),
  ('public.zella_client_rows(uuid,text,uuid[])', 'de1e0f3c9882ac1ad3e4894fda3d1c4a'),
  ('public.zella_client_extras(uuid,text,uuid[])', '90707cee144b6f19680f43f174877f97'),
  ('public.zella_clients_groups(uuid)', 'fc495a8919eb313b351f1b8a37ea4d82'),
  ('public.zella_clients_list(uuid,text,text,text,text,uuid,text,text,jsonb,integer)', '84d11c1d4df41c74cca61c73de12891f'),
  ('public.zella_client_one(uuid,uuid)', '9fcdda4a8d6742522a89a0fcb0f7c335'),
  ('public.zella_client_card(uuid,uuid)', '4a898850bc40aa396259140b459c0268'),
  ('public.zella_client_files(uuid,uuid)', '04127732408a7d7eafbfd70e9eef614c'),
  ('public.zella_client_story(uuid,uuid,text,jsonb,integer)', '209f37306c4e86c29a2808f71e9570af'),
  ('public.zella_client_note(uuid,text)', 'b260c133589c23f787595d68f8f28490'),
  ('public.zella_client_note_remove(uuid)', '01c6fb53dc533690459376cffc509c75'),
  ('public.zella_leads_board(uuid,integer)', '252693f019e879e2852699e4870bab60')
/*end*/ $$;
create function pg_temp.olds() returns table (sig text, want text) language sql as $$ values
/*olds*/
  ('public.zella_export_tables()', '46ff4df534dcf7c13563687da657d0cd'),
  ('public.zella_export_customer_data(uuid,uuid)', '7a8465080a749ac93b98bfbe361a3cd7')
/*end*/ $$;

do $$
declare v_mine integer; v_old integer; v_there integer; v_table boolean := to_regclass('public.customer_notes') is not null; r record;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for r in select * from (values
/*deps*/
  ('public.zella_is_member(uuid)', '3d91698198afb2f7f2d222825e891f8a'),
  ('public.zella_can_edit(uuid)', '15313da361cafa0399f81d2c674a9b6d'),
  ('public.zella_mfa_satisfied()', '2a448f1e76356f4cf38478127cc83ce3'),
  ('public.zella_subject_time_zone(uuid,uuid)', '2807ee58552e0d33dd84c1eab7ed3663'),
  ('public.zella_sort_cursor(jsonb)', 'd9d31b3064d6eb7acdfcb920e4b8fcfd'),
  ('public.zella_b3_like(text)', 'ff5ac58cda56318ce1716b9b5eebdda9'),
  ('public.zella_task_person(uuid,uuid,text)', 'f95d090fd1fcc9f7f8f03b7403f63065'),
  ('public.zella_mask_booking_codes(text)', '17a155436fe200aa38e027c2cc234942'),
  ('public.zella_erased_customer_link_guard()', '7785935bceb1a106b93a402a9d4a4f26')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_mine from pg_temp.mine();
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_old from pg_temp.olds();
  select count(*) into v_there from pg_temp.mine() m where to_regprocedure(m.sig) is not null and not exists (select 1 from pg_temp.olds() o where o.sig = m.sig);
  if v_old = 2 and v_there = 0 and not v_table then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    select 'zella_clients', sig, pg_get_functiondef(to_regprocedure(sig)), want from pg_temp.olds();
  elsif v_mine = (select count(*) from pg_temp.mine()) and v_table then
    if (select count(*) from pg_temp.olds() o join public.zella_function_archive z on z.migration = 'zella_clients' and z.signature = o.sig and z.definition_md5 = o.want) <> 2 then
      raise exception 'VERSION_MISMATCH: an archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: a function or table is neither the version this file replaces nor this file''s';
  end if;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 0. The team's notes on a person, and the index the visits are read by
create table if not exists public.customer_notes (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  customer_id uuid not null,
  body text not null constraint customer_notes_body_check check (length(btrim(body)) between 1 and 2000),
  created_by uuid,
  created_at timestamptz not null default now(),
  constraint customer_notes_customer_same_biz foreign key (business_id, customer_id) references public.customers (business_id, id) on delete cascade
);
comment on table public.customer_notes is 'The team''s notes on a person (REQ-CRM-07): written and removed only by zella_client_note and zella_client_note_remove; every member reads them.';
create index if not exists customer_notes_customer_idx on public.customer_notes (business_id, customer_id, created_at desc, id desc);
alter table public.customer_notes enable row level security;
revoke all on public.customer_notes from public, anon, authenticated, service_role;
grant select on public.customer_notes to authenticated;
grant all on public.customer_notes to service_role;
drop policy if exists customer_notes_read on public.customer_notes;
create policy customer_notes_read on public.customer_notes for select to authenticated using (public.zella_is_member(business_id));
drop policy if exists zella_mfa_required on public.customer_notes;
create policy zella_mfa_required on public.customer_notes as restrictive for all to authenticated
  using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
create or replace trigger zella_payment_stop_guard before insert or update or delete on public.customer_notes for each row execute function public.zella_payment_stop_guard();
create or replace trigger zella_erased_customer_link_guard before insert or update of customer_id on public.customer_notes for each row execute function public.zella_erased_customer_link_guard();
insert into public.payment_stop_tables (table_name, guarded, why) values ('customer_notes', true, 'business data') on conflict (table_name) do nothing;
-- read in order, without the table itself: a business's visits per person
create index if not exists appointments_visits_idx on public.appointments (business_id, customer_id, start_time) include (end_time, status, booking_state, staff_id) where customer_id is not null;

-- an erasure's own audit row (only zella_erase_customer writes it, last) takes the notes with it, so that function stays as it is
create or replace function public.zella_client_notes_erased() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from public.customer_notes where business_id = new.business_id and customer_id = new.entity_id;
  return null;
end $$;
create or replace trigger zella_client_notes_erased after insert on public.audit_logs for each row
  when (new.action = 'customer_erased' and new.entity_type = 'customer') execute function public.zella_client_notes_erased();

---------------------------------------------------------------------------------------------------------------------
-- 1. What the functions below share
-- who may read: an active member with their second step done. Answers the business's own time zone
create or replace function public.zella_clients_gate(p_business_id uuid) returns text
language plpgsql stable security definer set search_path = public as $$
begin
  if p_business_id is null or not public.zella_is_member(p_business_id) then raise exception 'NOT_A_MEMBER' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  return public.zella_subject_time_zone(p_business_id, null);
end $$;

-- words a list may show: one line, no phone number, cut short
create or replace function public.zella_client_words(p_text text, p_max integer) returns text
language sql immutable set search_path = public as $$
  select nullif(btrim(left(btrim(regexp_replace(regexp_replace(coalesce(p_text, ''), '\+?\(?\d(?:[\s().-]{0,3}\d){6,}', '', 'g'), '\s+', ' ', 'g')), p_max)), '')
$$;

-- every person of a business who isn't archived (p_ids: only these), with their visits, whether they are a client, and their groups
create or replace function public.zella_client_rows(p_business_id uuid, p_tz text, p_ids uuid[] default null)
returns table (id uuid, client boolean, step text, since timestamptz, visits integer, visits_year integer, first_visit timestamptz, last_visit timestamptz, gap_days integer, ahead boolean, birthday date, groups text[])
language plpgsql stable security definer set search_path = public as $$
declare v_today date := (now() at time zone p_tz)::date; v_month timestamptz := date_trunc('month', now() at time zone p_tz) at time zone p_tz;
begin
  -- the two shapes are written apart, so the planner knows whether it reads a few people or everyone
  return query execute $q$
  with day as (
    select a.customer_id, (a.start_time at time zone $2)::date d,
           min(a.start_time) filter (where k.visit) s, max(a.start_time) filter (where k.visit) e, bool_or(k.visit) v, bool_or(k.ahead) n
      from public.appointments a
     cross join lateral (select a.start_time <= now() and (a.status = 'completed' or (a.status in ('scheduled', 'confirmed') and a.booking_state = 'confirmed' and coalesce(a.end_time, a.start_time) < now())) visit,
                                a.status in ('scheduled', 'confirmed') and a.booking_state <> 'tentative' and coalesce(a.end_time, a.start_time) >= now() ahead) k
     where a.business_id = $1 and a.customer_id is not null $q$ || case when p_ids is null then '' else 'and a.customer_id = any ($3)' end || $q$
     group by 1, 2
  ), per as (
    select customer_id, count(*) filter (where v)::integer visits, count(*) filter (where v and d > $4 - interval '1 year')::integer visits_year, min(s) first_visit, max(e) last_visit,
           case when count(*) filter (where v) >= 3 then round((max(d) filter (where v) - min(d) filter (where v)) / (count(*) filter (where v) - 1.0))::integer end gap, bool_or(n) ahead
      from day group by customer_id
  ), who as (
    select c.id, c.lead_stage stage, c.lead_stage is null or c.lead_stage = 'won' or c.converted_at is not null or coalesce(p.visits, 0) > 0 client, coalesce(c.converted_at, c.created_at) since,
           coalesce(p.visits, 0) visits, coalesce(p.visits_year, 0) visits_year, p.first_visit, p.last_visit, p.gap, coalesce(p.ahead, false) ahead, b.next birthday,
           coalesce(p.visits, 0) >= 2 and not coalesce(p.ahead, false) and p.last_visit < now() - make_interval(days => greatest(90, 2 * coalesce(p.gap, 0))) away
      from public.customers c
      left join per p on p.customer_id = c.id
     cross join lateral (select (c.date_of_birth + make_interval(years => extract(year from $4)::integer - extract(year from c.date_of_birth)::integer))::date this) t
     cross join lateral (select case when t.this >= $4 then t.this else (c.date_of_birth + make_interval(years => extract(year from $4)::integer + 1 - extract(year from c.date_of_birth)::integer))::date end next) b
     where c.business_id = $1 and c.status <> 'archived' $q$ || case when p_ids is null then '' else 'and c.id = any ($3)' end || $q$
  )
  select w.id, w.client, case when not w.client then case w.stage when 'new' then 'new' when 'contacted' then 'talking' when 'qualified' then 'fit' when 'quote_sent' then 'fit' else 'lost' end end, w.since, w.visits, w.visits_year, w.first_visit, w.last_visit, w.gap, w.ahead, w.birthday,
         case when not w.client then '{}'::text[] else array_remove(array[
           case when w.since >= $5 then 'new' end, case when w.visits_year >= 3 and not w.away then 'regular' end,
           case when w.away then 'away' end, case when w.birthday < $4 + 7 then 'birthday' end], null) end
    from who w $q$ using p_business_id, p_tz, p_ids, v_today, v_month;
end $$;

-- the next booking, who they see most, and the last 12 months, for the few people on screen
create or replace function public.zella_client_extras(p_business_id uuid, p_tz text, p_ids uuid[])
returns table (id uuid, next_visit jsonb, usual_staff jsonb, months text)
language sql stable security definer set search_path = public as $$
  select i.id,
    (select jsonb_build_object('id', a.id, 'at', a.start_time, 'title', a.title) from public.appointments a
      where a.business_id = p_business_id and a.customer_id = i.id and a.status in ('scheduled', 'confirmed') and a.booking_state = 'confirmed' and coalesce(a.end_time, a.start_time) >= now()
      order by a.start_time, a.id limit 1),
    (select jsonb_build_object('id', s.id, 'name', s.name) from public.appointments a join public.staff_members s on s.id = a.staff_id and s.business_id = a.business_id
      where a.business_id = p_business_id and a.customer_id = i.id and a.start_time <= now()
        and (a.status = 'completed' or (a.status in ('scheduled', 'confirmed') and a.booking_state = 'confirmed' and coalesce(a.end_time, a.start_time) < now()))
      group by s.id, s.name order by count(*) desc, max(a.start_time) desc, s.id limit 1),
    (select string_agg(case when exists (select 1 from public.appointments a where a.business_id = p_business_id and a.customer_id = i.id and a.start_time <= now()
               and a.start_time >= m.f at time zone p_tz and a.start_time < (m.f + interval '1 month') at time zone p_tz
               and (a.status = 'completed' or (a.status in ('scheduled', 'confirmed') and a.booking_state = 'confirmed' and coalesce(a.end_time, a.start_time) < now()))) then '1' else '0' end, '' order by m.f)
       from generate_series(date_trunc('month', now() at time zone p_tz) - interval '11 months', date_trunc('month', now() at time zone p_tz), interval '1 month') m(f))
  from unnest(p_ids) i(id)
$$;

---------------------------------------------------------------------------------------------------------------------
-- 2. The page's top: how many, and who to look after
create or replace function public.zella_clients_groups(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); v_out jsonb;
begin
  with r as materialized (
    select x.*, public.zella_client_words(c.first_name, 40) nick
      from public.zella_client_rows(p_business_id, v_tz) x join public.customers c on c.id = x.id
  ), g as (
    -- the order each group is worth looking at: the newest, the most faithful, the longest away, the first birthday
    select u.name grp, r.nick, r.birthday, row_number() over (partition by u.name, r.nick is null order by
             case when u.name = 'regular' then -r.visits_year end, case when u.name = 'new' then r.since end desc, case when u.name = 'away' then r.last_visit end,
             case when u.name = 'birthday' then r.birthday end, r.id) n
      from r cross join lateral unnest(r.groups) u(name)
  )
  select jsonb_build_object(
    'total', (select count(*) from r where client),
    'leads', jsonb_build_object('open', (select count(*) from r where step in ('new', 'talking', 'fit')),
                                'waiting', (select count(*) from r where step = 'new')),
    'groups', (select jsonb_object_agg(k.name, jsonb_build_object('n', (select count(*) from g where g.grp = k.name),
                 'names', (select coalesce(jsonb_agg(g.nick order by g.n), '[]') from g where g.grp = k.name and g.nick is not null and g.n <= 3))
                 || case when k.name = 'birthday' then jsonb_build_object('first', (select jsonb_build_object('name', g.nick, 'date', g.birthday) from g where g.grp = 'birthday' and g.nick is not null and g.n = 1)) else '{}' end)
                 from unnest(array['new', 'regular', 'away', 'birthday']) k(name)))
  into v_out;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 3. The clients, a page at a time. Search is zella_clients_page's, word for word; a source is its plain value
create or replace function public.zella_clients_list(p_business_id uuid, p_group text default null, p_query text default null, p_source text default null, p_tag text default null,
  p_assigned uuid default null, p_sort text default 'name', p_dir text default 'asc', p_after jsonb default null, p_limit integer default 24) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_tz text := public.zella_clients_gate(p_business_id);
  v_limit integer := least(greatest(coalesce(p_limit, 24), 1), 100);
  v_like text := public.zella_b3_like(p_query);
  v_digits text := case when trim(coalesce(p_query, '')) ~ '^[0-9[:space:]+().\-/]+$' then nullif(regexp_replace(left(p_query, 100), '\D', '', 'g'), '') end;
  v_national text; v_desc boolean := coalesce(p_dir, '') = 'desc'; c record; v_out jsonb;
begin
  if coalesce(p_group, 'new') not in ('new', 'regular', 'away', 'birthday') or coalesce(p_sort, '') not in ('name', 'added', 'last_visit', 'next_visit') or coalesce(p_dir, '') not in ('asc', 'desc')
     or length(p_source) > 1000 or length(p_tag) > 1000 then raise exception 'BAD_FILTER' using errcode = '22023'; end if;
  if length(coalesce(v_digits, '')) < 3 then v_digits := null; end if;
  v_national := case when length(v_digits) = 11 and v_digits like '1%' then substr(v_digits, 2) else v_digits end;
  select * into c from public.zella_sort_cursor(p_after);

  with st as materialized (
    select * from public.zella_client_rows(p_business_id, v_tz) x where x.client
  ), nx as (
    select a.customer_id, min(a.start_time) at from public.appointments a
     where p_sort = 'next_visit' and a.business_id = p_business_id and a.customer_id is not null and a.status in ('scheduled', 'confirmed') and a.booking_state = 'confirmed' and coalesce(a.end_time, a.start_time) >= now()
     group by 1
  ), base as (
    select p.id, p.source src, p.tags, st.groups, p.assigned_to,
           (v_like is null or concat_ws(' ', p.first_name, p.last_name) ilike v_like or p.company_name ilike v_like or p.phone ilike v_like or p.email ilike v_like
              or (v_digits is not null and (d.digits like '%' || v_digits || '%'
                    or (case when length(d.digits) = 11 and d.digits like '1%' then substr(d.digits, 2) else d.digits end) like '%' || v_national || '%'))) hit,
           k.n, k.t, k.x
      from st join public.customers p on p.id = st.id
      left join nx on nx.customer_id = p.id
     cross join lateral (select case when v_digits is not null then regexp_replace(coalesce(p.phone, ''), '\D', '', 'g') end digits) d
     cross join lateral (select case p_sort when 'added' then st.since when 'last_visit' then st.last_visit when 'next_visit' then nx.at end ts,
                                case when p_sort = 'name' then nullif(trim(coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), p.company_name, '')), '') end txt) v
     cross join lateral (select coalesce(v.ts::text, v.txt) is null n, coalesce(v.ts, '-infinity'::timestamptz) t, coalesce(left(lower(v.txt), 300), '') x) k
  ), hits as (
    select * from base where hit and (p_source is null or src = p_source) and (p_group is null or p_group = any (groups)) and (p_tag is null or p_tag = any (tags))
       and (p_assigned is null or assigned_to = p_assigned)
  ), page as (
    select id, n, t, x from hits
     where c.id is null or n > c.n or (n = c.n and case when v_desc then (t, x, id) < (c.t, c.x, c.id) else (t, x, id) > (c.t, c.x, c.id) end)
     order by n, case when v_desc then t end desc, case when v_desc then x end desc, case when v_desc then id end desc, t, x, id
     limit v_limit + 1
  ), ranked as (
    select page.*, row_number() over (order by n, case when v_desc then t end desc, case when v_desc then x end desc, case when v_desc then id end desc, t, x, id) rn from page
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'first_name', p.first_name, 'last_name', p.last_name, 'company_name', p.company_name, 'phone', p.phone, 'email', p.email,
                'tags', to_jsonb(p.tags), 'source', p.source, 'created_at', p.created_at, 'since', s.since, 'do_not_contact', p.do_not_contact, 'do_not_call', p.do_not_call, 'do_not_sms', p.do_not_sms,
                'do_not_email', p.do_not_email, 'visits', s.visits, 'months', e.months, 'last_visit', s.last_visit, 'next_visit', e.next_visit, 'gap_days', s.gap_days, 'usual_staff', e.usual_staff,
                'assigned_to', p.assigned_to, 'birthday_soon', case when 'birthday' = any (s.groups) then s.birthday end, 'groups', to_jsonb(s.groups)) order by r.rn), '[]')
               from ranked r join public.customers p on p.id = r.id join st s on s.id = r.id
               join public.zella_client_extras(p_business_id, v_tz, (select array_agg(q.id) from ranked q where q.rn <= v_limit)) e on e.id = r.id where r.rn <= v_limit),
    'next', case when (select count(*) from page) > v_limit then (select jsonb_build_object('n', n, 't', t, 'x', x, 'id', id) from ranked where rn = v_limit) end,
    'total', (select count(*) from hits),
    -- everything the business has to filter by, not only this page's
    'sources', (select coalesce(jsonb_agg(src order by src), '[]') from (select distinct src from base where length(src) between 1 and 1000) q),
    'tags', (select coalesce(jsonb_agg(tag order by tag), '[]') from (select distinct tag from base cross join lateral unnest(base.tags) u(tag) where length(tag) between 1 and 1000 order by tag limit 500) q))
  into v_out;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 4. One person
-- the person, in this business: an archived one too (merged or erased, their page says so)
create or replace function public.zella_client_one(p_business_id uuid, p_customer_id uuid) returns public.customers
language plpgsql stable security definer set search_path = public as $$
declare v public.customers;
begin
  select * into v from public.customers where id = p_customer_id and business_id = p_business_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  return v;
end $$;

-- paid: money in less money given back (a gift card counts once, when it is sold); owed: what is left on invoices, deposits and no-show
-- fees that are open or partly paid. Null when the caller may not see money
create or replace function public.zella_client_card(p_business_id uuid, p_customer_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); v public.customers := public.zella_client_one(p_business_id, p_customer_id); s record; e record;
begin
  select * into s from public.zella_client_rows(p_business_id, v_tz, array[p_customer_id]);
  select * into e from public.zella_client_extras(p_business_id, v_tz, array[p_customer_id]);
  return jsonb_build_object('client', coalesce(s.client, false), 'lead', case when s.step is not null then jsonb_build_object('step', s.step, 'since', v.created_at) end, 'since', coalesce(s.since, v.converted_at, v.created_at), 'visits', coalesce(s.visits, 0), 'first_visit', s.first_visit, 'last_visit', s.last_visit,
    'next_visit', e.next_visit, 'gap_days', s.gap_days, 'usual_staff', e.usual_staff, 'months', e.months, 'groups', to_jsonb(coalesce(s.groups, '{}')),
    'birthday_soon', case when 'birthday' = any (s.groups) then s.birthday end,
    'no_shows', (select count(*) from public.appointments a where a.business_id = p_business_id and a.customer_id = p_customer_id and a.status = 'no_show'),
    'money', case when public.zella_can_edit(p_business_id) then coalesce((
      select jsonb_agg(jsonb_build_object('currency', m.currency, 'paid_minor', m.paid, 'owed_minor', m.owed) order by m.currency) from (
        select c.currency, sum(p.took - p.gave)::bigint paid,
               sum(case when c.kind in ('invoice', 'deposit', 'no_show_fee') and c.status in ('open', 'partially_paid') then greatest(c.amount_minor - p.took + p.gave, 0) else 0 end)::bigint owed
          from public.customer_charges c
         cross join lateral (select coalesce(sum(x.amount_minor) filter (where x.kind = 'payment'), 0) took, coalesce(sum(x.amount_minor) filter (where x.kind = 'refund'), 0) gave
                               from public.customer_charge_payments x where x.charge_id = c.id and x.business_id = c.business_id) p
         where c.business_id = p_business_id and c.customer_id = p_customer_id and c.kind <> 'estimate' group by c.currency) m
       where m.paid <> 0 or m.owed <> 0), '[]') end);
end $$;

-- the files on their records that are ready to open, for whoever the record shows them to (zella_can_see_record_file). They are opened from
-- the private bucket record-files, whose own rule asks the same question again
create or replace function public.zella_client_files(p_business_id uuid, p_customer_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_clients_gate(p_business_id); perform public.zella_client_one(p_business_id, p_customer_id);
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'file_name', f.file_name, 'mime_type', f.mime_type, 'kind', f.kind, 'caption', f.caption, 'private', f.private,
             'created_at', f.created_at, 'uploaded_by', f.uploaded_by, 'record', jsonb_build_object('id', r.id, 'title', r.title, 'type_key', r.type_key)) order by f.created_at desc, f.id)
    from public.crm_records r join public.crm_record_files f on f.record_id = r.id and f.business_id = r.business_id
   where r.business_id = p_business_id and r.customer_id = p_customer_id and r.archived_at is null and f.status = 'ready' and public.zella_can_see_record_file(f)), '[]');
end $$;

-- everything that happened, newest first. at and key place a row, so no row repeats or is skipped. who: them or us. Texts and emails are one
-- row for each conversation and day (the last one, and how many); automatic ones outside a conversation one a day each way. What is still
-- open (tasks, call backs, follow ups) is not here: the page shows it as coming up. Codes stay masked as in zella_customer_timeline
create or replace function public.zella_client_story(p_business_id uuid, p_customer_id uuid, p_kind text default null, p_before jsonb default null, p_limit integer default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); v public.customers := public.zella_client_one(p_business_id, p_customer_id);
  n integer := least(greatest(coalesce(p_limit, 30), 1), 100); v_at timestamptz := 'infinity'; v_key text := ''; v_money boolean := public.zella_can_edit(p_business_id); v_ai text; v_by text; v_out jsonb;
begin
  if coalesce(p_kind, 'notes') not in ('visits', 'calls', 'messages', 'money', 'notes') then raise exception 'BAD_FILTER' using errcode = '22023'; end if;
  if p_before is not null and p_before <> 'null' then
    begin
      v_at := (p_before ->> 'at')::timestamptz; v_key := p_before ->> 'key';
      if v_at is null or v_key is null or length(v_key) > 100 then raise exception 'x'; end if;
    exception when others then raise exception 'BAD_CURSOR' using errcode = '22023'; end;
  end if;
  -- the receptionist's own name, as it introduces itself (zella_call_greeting)
  select nullif(btrim(a.name), '') into v_ai from public.ai_agents a where a.business_id = p_business_id and a.status = 'active' order by a.is_default desc, (a.agent_type = 'receptionist') desc, a.created_at limit 1;
  if lower(coalesce(v_ai, '')) in ('', 'ai receptionist', 'receptionist', 'ai assistant', 'assistant', 'virtual receptionist') then v_ai := 'the AI receptionist'; end if;
  select public.zella_task_person(p_business_id, a.user_id, a.action) into v_by from public.audit_logs a where a.entity_type = 'customer' and a.entity_id = p_customer_id and a.business_id = p_business_id and a.action = 'customer.added' order by a.created_at limit 1;
  with said as (
    -- a conversation's day: its last words, how many
    select distinct on (c.id, (m.created_at at time zone v_tz)::date) m.id, m.created_at at, c.id link, c.channel, m.sender_type, m.content,
           count(*) over (partition by c.id, (m.created_at at time zone v_tz)::date) many
      from public.conversations c join public.conversation_messages m on m.conversation_id = c.id
     where (p_kind is null or p_kind = 'messages') and c.business_id = p_business_id and c.customer_id = p_customer_id and c.channel <> 'call' and c.spam is distinct from 'spam' and m.sender_type <> 'system'
     order by c.id, (m.created_at at time zone v_tz)::date, m.created_at desc, m.id desc
  ), auto as (
    select distinct on (s.channel, s.direction, (s.created_at at time zone v_tz)::date) s.id, s.created_at at, s.channel, s.direction, s.words, s.status,
           count(*) over (partition by s.channel, s.direction, (s.created_at at time zone v_tz)::date) many
      from (select x.id, x.created_at, 'sms' channel, x.direction, x.message_body words, x.status, x.metadata from public.sms_messages x
             where x.business_id = p_business_id and x.customer_id = p_customer_id and x.conversation_id is null
            union all
            select x.id, x.created_at, 'email', x.direction, x.subject, x.status, x.metadata from public.email_messages x
             where x.business_id = p_business_id and x.customer_id = p_customer_id and x.conversation_id is null) s
     -- a follow up's own text or email is that follow up's row
     where (p_kind is null or p_kind = 'messages') and s.status not in ('blocked', 'dry_run') and s.metadata ->> 'task_id' is null
     order by s.channel, s.direction, (s.created_at at time zone v_tz)::date, s.created_at desc, s.id desc
  ), e as (
    (select 'visit' kind, a.id, a.start_time at, coalesce(nullif(btrim(a.title), ''), 'Appointment') title, coalesce(nullif(a.attendance_note, ''), a.cancel_reason) detail,
            case when a.booking_state in ('requested', 'tentative') and a.status in ('scheduled', 'confirmed') then a.booking_state else a.status end status, a.id link_id, null::text who, null::integer seconds,
            null::integer many, null::bigint amount_minor, null::text currency, s.name by_name, null::text by_action, null::uuid by_user
       from public.appointments a left join public.staff_members s on s.id = a.staff_id and s.business_id = a.business_id
      where (p_kind is null or p_kind = 'visits') and a.business_id = p_business_id and a.customer_id = p_customer_id
        and (a.start_time, ('visit:' || a.id) collate "C") < (v_at, v_key) order by a.start_time desc, a.id desc limit n + 1)
    union all
    (select 'call', c.id, coalesce(c.started_at, c.created_at), case when c.direction <> 'inbound' then 'Outbound call' when not c.answered then 'Missed call' when c.ai_handled then 'Call with ' || v_ai else 'Incoming call' end, left(nullif(coalesce(c.summary, c.outcome_note), ''), 300),
            case when not c.answered and c.direction = 'inbound' then 'missed' else coalesce(c.outcome, c.status) end, c.id, case when c.direction = 'inbound' then 'them' else 'us' end, c.duration_seconds,
            null, null, null, null, null, null
       from public.calls_view c
      where (p_kind is null or p_kind = 'calls') and c.business_id = p_business_id and c.customer_id = p_customer_id
        and (coalesce(c.started_at, c.created_at), ('call:' || c.id) collate "C") < (v_at, v_key) order by 3 desc, 2 desc limit n + 1)
    union all
    (select 'callback', b.id, coalesce(b.completed_at, b.updated_at), case b.reason when 'missed_call' then 'Missed call' when 'new_lead' then 'New lead' when 'requested' then 'Callback requested'
              when 'needs_human' then 'Staff assistance requested' when 'transfer_failed' then 'Transfer not completed' when 'appointment_request' then 'Appointment request' when 'booking_failed' then 'Booking not completed'
              when 'after_hours' then 'After hours call' else 'Callback' end, left(nullif(b.summary, ''), 200), b.status, b.call_id, null, null, null, null, null, null, null, null
       from public.callbacks b
      where (p_kind is null or p_kind = 'calls') and b.business_id = p_business_id and b.customer_id = p_customer_id and b.status in ('completed', 'cancelled')
        and (coalesce(b.completed_at, b.updated_at), ('callback:' || b.id) collate "C") < (v_at, v_key) order by 3 desc, 2 desc limit n + 1)
    union all
    (select 'followup', f.id, coalesce(f.completed_at, f.updated_at), case when f.status = 'unknown' then case f.channel when 'sms' then 'Follow up text, delivery not confirmed' when 'email' then 'Follow up email, delivery not confirmed' else 'Follow up call, not confirmed' end
              when f.status = 'failed' then case f.channel when 'sms' then 'Follow up text failed' when 'email' then 'Follow up email failed' else 'Follow up call failed' end
              else case f.channel when 'sms' then 'Follow up text sent' when 'email' then 'Follow up email sent' else 'Follow up call completed' end end,
            case f.outcome when 'rescheduled' then 'Appointment rebooked' when 'wants_callback' then 'Callback requested' when 'declined' then 'New time declined' when 'no_answer' then 'No answer' when 'voicemail' then 'Voicemail' end,
            f.status, f.call_id, 'us', null, null, null, null, null, null, null
       from public.followup_tasks f
      where (p_kind is null or p_kind = case when f.channel = 'call' then 'calls' else 'messages' end) and f.business_id = p_business_id and f.customer_id = p_customer_id and f.status in ('done', 'failed', 'unknown')
        and (coalesce(f.completed_at, f.updated_at), ('followup:' || f.id) collate "C") < (v_at, v_key) order by 3 desc, 2 desc limit n + 1)
    union all
    (select 'message', m.id, m.at, case m.channel when 'sms' then 'Text messages' when 'email' then 'Email' else 'Messages' end, left(public.zella_mask_booking_codes(regexp_replace(coalesce(m.content, ''), '\s+', ' ', 'g')), 200),
            m.channel, m.link, case when m.sender_type = 'customer' then 'them' else 'us' end, null, m.many::integer, null, null, null, null, null
       from said m where (m.at, ('message:' || m.id) collate "C") < (v_at, v_key) order by m.at desc, m.id desc limit n + 1)
    union all
    (select 'message', m.id, m.at, case m.channel when 'sms' then 'Text messages' else 'Email' end, left(public.zella_mask_booking_codes(regexp_replace(coalesce(m.words, ''), '\s+', ' ', 'g')), 200),
            case when m.status = 'failed' then 'failed' else m.channel end, null, case when m.direction = 'inbound' then 'them' else 'us' end, null, m.many::integer, null, null, null, null, null
       from auto m where (m.at, ('message:' || m.id) collate "C") < (v_at, v_key) order by m.at desc, m.id desc limit n + 1)
    union all
    (select 'charge', c.id, c.created_at, case c.kind when 'estimate' then 'Estimate' when 'invoice' then 'Invoice' when 'deposit' then 'Deposit' when 'no_show_fee' then 'No show fee' else 'Gift card' end,
            c.description, c.status, c.id, null, null, null, c.amount_minor, c.currency, null, 'charge.created', c.created_by
       from public.customer_charges c
      where v_money and (p_kind is null or p_kind = 'money') and c.business_id = p_business_id and c.customer_id = p_customer_id
        and (c.created_at, ('charge:' || c.id) collate "C") < (v_at, v_key) order by c.created_at desc, c.id desc limit n + 1)
    union all
    (select p.kind, p.id, p.created_at, case p.kind when 'payment' then 'Payment received' when 'refund' then 'Refund' else 'Gift card redeemed' end, c.description, p.method, c.id, null, null, null, p.amount_minor, c.currency, null,
            'charge.payment', p.recorded_by
       from public.customer_charges c join public.customer_charge_payments p on p.charge_id = c.id and p.business_id = c.business_id
      where v_money and (p_kind is null or p_kind = 'money') and c.business_id = p_business_id and c.customer_id = p_customer_id
        and (p.created_at, (p.kind || ':' || p.id) collate "C") < (v_at, v_key) order by p.created_at desc, (p.kind || ':' || p.id) collate "C" desc limit n + 1)
    union all
    (select 'note', x.id, x.created_at, 'Note', x.body, null, null, 'us', null, null, null, null, null, 'customer.note_added', x.created_by
       from public.customer_notes x
      where (p_kind is null or p_kind = 'notes') and x.business_id = p_business_id and x.customer_id = p_customer_id
        and (x.created_at, ('note:' || x.id) collate "C") < (v_at, v_key) order by x.created_at desc, x.id desc limit n + 1)
    union all
    (select 'task', t.id, coalesce(t.completed_at, t.created_at), case when t.status = 'done' then 'Task completed: ' else 'Task canceled: ' end || t.title, null, t.status, t.id, null, null, null, null, null, null, 'task.completed', t.completed_by
       from public.crm_tasks t
      where p_kind is null and t.business_id = p_business_id and t.customer_id = p_customer_id and t.status <> 'open'
        and (coalesce(t.completed_at, t.created_at), ('task:' || t.id) collate "C") < (v_at, v_key) order by 3 desc, 2 desc limit n + 1)
    union all
    (select 'file', (f ->> 'id')::uuid, (f ->> 'created_at')::timestamptz, case f ->> 'kind' when 'photo' then 'Photo added' else 'File added' end, coalesce(f ->> 'caption', f ->> 'file_name'), null, (f -> 'record' ->> 'id')::uuid,
            'us', null, null, null, null, null, 'record.file_added', (f ->> 'uploaded_by')::uuid
       from jsonb_array_elements(case when p_kind is null then public.zella_client_files(p_business_id, p_customer_id) else '[]' end) f
      where ((f ->> 'created_at')::timestamptz, ('file:' || (f ->> 'id')) collate "C") < (v_at, v_key) order by 3 desc, 2 desc limit n + 1)
    union all
    (select 'change', a.id, a.created_at, case a.action when 'customer.merged' then 'Records merged' when 'customer_data_exported' then 'Data exported' when 'customer_erased' then 'Data deleted'
              when 'customer.contact_change_approved' then 'Contact change approved' when 'customer.contact_change_rejected' then 'Contact change rejected' else 'Details updated' end,
            (select string_agg(distinct case x when 'first_name' then 'Name' when 'last_name' then 'Name' when 'phone' then 'Phone' when 'email' then 'Email' when 'status' then 'Status' else 'Contact preferences' end, ', ')
               from jsonb_array_elements_text(case when jsonb_typeof(a.new_data -> 'fields') = 'array' then a.new_data -> 'fields' else '[]' end) x),
            null, null, null, null, null, null, null, null, a.action, a.user_id
       from public.audit_logs a
      where p_kind is null and a.business_id = p_business_id and a.entity_type = 'customer' and a.entity_id = p_customer_id and a.action <> 'customer.added'
        and (a.created_at, ('change:' || a.id) collate "C") < (v_at, v_key) order by a.created_at desc, a.id desc limit n + 1)
    union all
    (select 'added', v.id, v.created_at, case when v_by is null then 'Created' else 'Created by ' || v_by end, v.source, null, null, null, null, null, null, null, v_by, null, null
      where p_kind is null and (v.created_at, ('added:' || v.id) collate "C") < (v_at, v_key))
  ), top as (
    select *, row_number() over (order by at desc, (kind || ':' || id) collate "C" desc) rn from (select * from e order by at desc, (kind || ':' || id) collate "C" desc limit n + 1) q
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'id', id, 'at', at, 'title', title, 'detail', detail, 'status', status, 'link_id', link_id, 'who', who, 'seconds', seconds, 'many', many,
                'amount_minor', amount_minor, 'currency', currency, 'by_name', coalesce(by_name, public.zella_task_person(p_business_id, by_user, by_action)),
                'mine', by_user is not null and by_user = auth.uid()) order by rn), '[]') from top where rn <= n),
    'next', case when (select count(*) from top) > n then (select jsonb_build_object('at', at, 'key', kind || ':' || id) from top where rn = n) end)
  into v_out;
  return v_out;
end $$;

-- a note. The person's own row is held while it is written, so a note never lands on someone being erased (zella_erased_customer_link_guard)
create or replace function public.zella_client_note(p_customer_id uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_b uuid; v text := btrim(coalesce(p_body, ''), E' \t\r\n'); n public.customer_notes;
begin
  select business_id into v_b from public.customers where id = p_customer_id;
  if not found or not public.zella_can_edit(v_b) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(v) not between 1 and 2000 then raise exception 'BAD_INPUT'; end if;
  insert into public.customer_notes (business_id, customer_id, body, created_by) values (v_b, p_customer_id, v, auth.uid()) returning * into n;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data) values (v_b, auth.uid(), 'customer.note_added', 'customer_note', n.id, jsonb_build_object('customer_id', p_customer_id));
  return jsonb_build_object('id', n.id, 'at', n.created_at, 'detail', n.body, 'by_name', public.zella_task_person(v_b, auth.uid(), 'customer.note_added'));
end $$;

-- their own; an owner, admin or manager anyone's. False: it was gone already
create or replace function public.zella_client_note_remove(p_id uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare n public.customer_notes;
begin
  select * into n from public.customer_notes where id = p_id for update;
  if not found then return false; end if;
  if not public.zella_can_edit(n.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if n.created_by is distinct from auth.uid() and not public.zella_has_role(n.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_YOURS'; end if;
  delete from public.customer_notes where id = n.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data) values (n.business_id, auth.uid(), 'customer.note_removed', 'customer_note', n.id, jsonb_build_object('customer_id', n.customer_id));
  return true;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 5. The leads, along their path. Moving one stays zella_set_lead_stage
create or replace function public.zella_leads_board(p_business_id uuid, p_limit integer default 20) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text := public.zella_clients_gate(p_business_id); n integer := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_month timestamptz := date_trunc('month', now() at time zone v_tz) at time zone v_tz; v_out jsonb;
begin
  with staged as materialized (
    -- someone with a stage who has visited is a client now, so they leave the path
    select c.*, case when c.lead_stage = 'won' then 'booked' when r.client then 'client' else r.step end col
      from public.zella_client_rows(p_business_id, v_tz, (select coalesce(array_agg(q.id), '{}') from public.customers q where q.business_id = p_business_id and q.status <> 'archived' and q.lead_stage is not null)) r
      join public.customers c on c.id = r.id
  ), shown as (
    -- New: who waits longest first. The others: the latest first
    select l.*, row_number() over (partition by l.col order by case when l.col = 'new' then l.created_at end, case when l.col = 'booked' then l.converted_at else l.updated_at end desc, l.id) rn
      from staged l where l.col in ('new', 'talking', 'fit') or (l.col = 'booked' and l.converted_at >= now() - interval '7 days')
  ), rows as (
    select s.col, s.rn, jsonb_build_object('id', s.id, 'first_name', s.first_name, 'last_name', s.last_name, 'company_name', s.company_name, 'phone', s.phone, 'email', s.email, 'do_not_contact', s.do_not_contact,
             'do_not_call', s.do_not_call, 'do_not_sms', s.do_not_sms, 'do_not_email', s.do_not_email, 'source', s.source, 'stage', s.lead_stage, 'created_at', s.created_at, 'assigned_to', s.assigned_to,
             'wants', w.wants, 'since', case when s.col = 'new' then s.created_at when s.col = 'booked' then s.converted_at when t.who = 'them' then t.at end,
             'last_touch', case when t.at is not null then jsonb_build_object('who', t.who, 'how', t.how, 'at', t.at) end, 'conversation_id', v.id,
             'next_visit', (select x.next_visit from public.zella_client_extras(p_business_id, v_tz, array[s.id]) x)) row
      from shown s
      left join lateral (select c.id from public.conversations c where c.business_id = p_business_id and c.customer_id = s.id and c.channel <> 'call' and c.spam is null
                          order by (c.status = 'closed'), c.last_message_at desc nulls last, c.id limit 1) v on true
      left join lateral (
        select q.who, q.how, q.at from (
          (select case when c.direction = 'inbound' then 'them' else 'us' end who, 'call' how, coalesce(c.started_at, c.created_at) at from public.calls_view c
            where c.business_id = p_business_id and c.customer_id = s.id order by 3 desc limit 1)
          union all
          (select case when m.sender_type = 'customer' then 'them' else 'us' end, c.channel, m.created_at from public.conversations c join public.conversation_messages m on m.conversation_id = c.id
            where c.business_id = p_business_id and c.customer_id = s.id and c.channel <> 'call' and m.sender_type <> 'system' order by m.created_at desc limit 1)
          union all
          (select 'them', 'form', l.created_at from public.lead_submissions l where l.business_id = p_business_id and l.customer_id = s.id order by l.created_at desc limit 1)) q
        order by q.at desc limit 1) t on true
      -- what they asked for: their own answer, then what they sent, said or wrote first
      left join lateral (select coalesce(public.zella_client_words(s.qualification ->> 'need', 120),
        public.zella_client_words((select l.summary from public.lead_submissions l where l.business_id = p_business_id and l.customer_id = s.id and l.summary is not null order by l.created_at desc limit 1), 120),
        public.zella_client_words((select c.summary from public.calls_view c where c.business_id = p_business_id and c.customer_id = s.id and nullif(c.summary, '') is not null order by c.created_at desc limit 1), 120),
        public.zella_client_words((select m.content from public.conversations c join public.conversation_messages m on m.conversation_id = c.id
           where c.business_id = p_business_id and c.customer_id = s.id and m.sender_type = 'customer' order by m.created_at limit 1), 120)) wants) w on true
     where s.rn <= n
  ), gone as (
    select case when l.lead_stage = 'unqualified' then 'unqualified' else coalesce(lower(public.zella_client_words(l.lost_reason, 80)), 'other') end reason,
           case when l.lead_stage = 'lost' then coalesce(l.lost_at, l.updated_at) else l.updated_at end at from staged l where l.col = 'lost'
  ), asked as (
    select s.id, s.source, s.created_at from staged s where s.created_at >= v_month
  ), answer as (
    -- the first time someone, or the receptionist, answered: a call of theirs that was picked up, a call to them, a written answer
    select extract(epoch from (greatest(f.at, a.created_at) - a.created_at)) / 60 minutes
      from (select * from asked order by created_at desc, id limit 1000) a
     cross join lateral (select least(
        (select min(coalesce(c.started_at, c.created_at)) from public.calls_view c where c.business_id = p_business_id and c.customer_id = a.id
            and ((c.direction = 'inbound' and c.answered) or (c.direction <> 'inbound' and coalesce(c.started_at, c.created_at) >= a.created_at))),
        (select min(m.created_at) from public.conversations c join public.conversation_messages m on m.conversation_id = c.id
          where c.business_id = p_business_id and c.customer_id = a.id and m.sender_type in ('ai', 'agent') and m.created_at >= a.created_at)) at) f
     where f.at is not null
  )
  select jsonb_build_object(
    'columns', (select jsonb_object_agg(k.col, jsonb_build_object('n', (select count(*) from shown s where s.col = k.col), 'rows', (select coalesce(jsonb_agg(r.row order by r.rn), '[]') from rows r where r.col = k.col)))
                  from unnest(array['new', 'talking', 'fit', 'booked']) k(col)),
    'lost', jsonb_build_object('n', (select count(*) from gone where at >= v_month),
              'reasons', (select coalesce(jsonb_agg(jsonb_build_object('reason', q.reason, 'n', q.c) order by q.c desc, q.reason), '[]') from (select reason, count(*) c from gone where at >= v_month group by reason order by 2 desc, 1 limit 8) q)),
    'facts', jsonb_build_object(
      'first_answer_minutes', (select case when count(*) >= 5 then round(percentile_cont(0.5) within group (order by minutes))::integer end from answer),
      'won', (select count(*) from staged where col = 'booked' and converted_at >= now() - interval '30 days'),
      'closed', (select count(*) from staged where col = 'booked' and converted_at >= now() - interval '30 days') + (select count(*) from gone where at >= now() - interval '30 days'),
      'top_source', (select jsonb_build_object('source', q.source, 'n', q.c, 'of', q.total) from (select coalesce(nullif(source, ''), 'other') source, count(*) c, sum(count(*)) over () total from asked group by 1 order by 2 desc, 1 limit 1) q)))
  into v_out;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 6. Both exports name the notes
do $$ declare e record; d text; begin
  for e in select * from (values
    ('public.zella_export_tables()', '''customer_consents'',', '''customer_consents'', ''customer_notes'','),
    ('public.zella_export_customer_data(uuid,uuid)', '    ''requests'', coalesce((',
     E'    ''notes'', coalesce((select jsonb_agg(jsonb_build_object(''body'', n.body, ''at'', n.created_at) order by n.created_at) from public.customer_notes n where n.customer_id = p_customer_id and n.business_id = p_business_id), ''[]''),\n    ''requests'', coalesce((')
  ) x(sig, was, now) loop
    d := pg_get_functiondef(e.sig::regprocedure);
    continue when position(e.now in d) > 0;
    if length(d) - length(replace(d, e.was, '')) <> length(e.was) then raise exception 'PATCH_FAILED: %', e.sig; end if;
    execute replace(d, e.was, e.now);
  end loop;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 7. Execute rights (SEC-6, SEC-7), and the result is exactly this file's
do $$ declare r record; v_open constant text[] := array['zella_clients_groups', 'zella_clients_list', 'zella_client_card', 'zella_client_story', 'zella_client_files', 'zella_client_note', 'zella_client_note_remove', 'zella_leads_board']; begin
  for r in select m.sig, p.proname::text name from pg_temp.mine() m join pg_proc p on p.oid = to_regprocedure(m.sig) where not exists (select 1 from pg_temp.olds() o where o.sig = m.sig) loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', r.sig);
    execute format('grant execute on function %s to service_role', r.sig);
    if r.name = any (v_open) then execute format('grant execute on function %s to authenticated', r.sig); end if;
  end loop;
  for r in select * from pg_temp.mine() loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then raise exception 'VERSION_MISMATCH: % is not this file''s version (%)', r.sig, md5(pg_get_functiondef(to_regprocedure(r.sig))); end if;
  end loop;
end $$;
commit;
