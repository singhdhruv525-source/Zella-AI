-- Zella Voice: sign-up drafts in the admin dashboard (D-348; owner, 21 Dec 2026: "every business which starts signing
-- up should show on admin dashboard business draft so we can continue doing it from our side"; the mock-ups approved
-- with the Help chat the same day; ARCHITECTURE §10.21.16). Rules NN-3 (no switch turned on), NN-9, TEN-2, PRV-6,
-- SEC-4 (no phone numbers in lists), DB-3 (version guards).
-- Purpose, in order:
--   1. The draft's activity clock: signup_applications.active_at moves whenever the business or the Zella Voice team
--      changes the draft's content (its answers, consents, state, business details or phone choice), and last_edit_by
--      says who. A trigger keeps both (zella_signup_draft_activity_trg). It is also the draft's version: a team save
--      names the version it was opened at, and a change in between refuses with CHANGED_BY_BUSINESS or
--      CHANGED_BY_TEAM (checked again under the applicant's own locks, so a save racing the business is refused too).
--   2. The team's marks (staff_marks): every step a team member fills is marked "Filled in by Zella Voice" until the
--      business confirms it (zella_signup_draft_confirm). The trigger refuses Submit while any mark is left
--      (CONFIRM_ZELLA_VOICE_STEPS): the business checks everything before review.
--   3. Admin functions (support.manage, D-348: Zella Voice owners and support staff): the Drafts list (no phone numbers,
--      the email masked, open chats first), one draft with each step's state and who did it, the content to edit, the
--      Help chat and an activity log; revealing the contact details (audited); a team save; the finish link; removing a
--      draft with a reason.
--   4. A team save goes through the business's own step functions, run as the business (the same rules, sizes, limits,
--      locks and audit; nothing is checked twice in two places). Only these steps: business details, Teach Ava (the
--      quick questions and the seven cards, hours and services among them), the receptionist's voice, the plan (before
--      payment), the phone choice (nothing is bought until approval) and notifications. Terms and consent, the review,
--      the payment, the ID photo, the test call and Submit are the business's only: BUSINESS_ONLY.
--   5. The draft timer (D-348): an unpaid draft gets a reminder 1 day and 3 days after its last change and is removed
--      30 days after it; any change by the business or the team starts the 30 days again (and the reminders with it).
--      zella_signup_draft_sweep, hourly through pg_cron. Reminders are recorded as in-app notifications and emails (sent
--      only while email_live is on); a draft without a business yet (before the Business step) gets none.
--   6. Removing a draft (by a team member, with a reason: spam, duplicate or business_asked; or by the timer: inactive):
--      the application is closed as abandoned, its answers are cleared and its open Help chat closed. A card hold is
--      released first through the hold's own path (zella_signup_hold_release); a draft that was charged can't be
--      removed (DRAFT_PAID: decline it instead, so it is refunded). The draft business record is left as it is
--      (inactive, never live): cancelling it would start the business lifecycle's own steps.
--   7. Staff notes on a signup (owner, 21 Dec 2026: "finish this"): signup_staff_notes, append only, never the
--      business's (no applicant access at all: RLS on, no policy, no grant). Reading needs businesses.view; adding
--      needs support.manage, as a team save does. A card number is masked with the help chat's rule (D-347) and a key is
--      refused (NO_KEYS). Each note is audited without its words. A removed signup's notes are deleted with its answers.
-- What it adds: the table signup_staff_notes, columns on signup_applications (active_at, last_edit_by, staff_marks, the reminder and finish link
-- markers, the removal), the trigger, the cron job zella_signup_draft_sweep, and the functions listed in "owned" below.
-- Replaces nothing.
-- Version guard (DB-3): every function this file owns is absent or exactly this file's version; otherwise
-- VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_self_signup.sql to sql/zella_signup_hold.sql and sql/zella_support_chat.sql.
-- Verify: tests/signup_drafts/run.sh (isolated database only). Rollback: sql/rollback/zella_signup_drafts_rollback.sql.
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
declare d text; f record;
  owned constant jsonb := '{
    "public.zella_signup_draft_activity_trg()": "d9c4085f2fb49322fedac1f2c9dd09d5",
    "public.zella_signup_draft_step(public.signup_applications)": "a8fc8cebc3f60d0eac334232826c3fd7",
    "public.zella_signup_is_draft(public.signup_applications)": "dc73a8249bf9b50f4c88100bc51ea58b",
    "public.zella_admin_signup_draft_row(public.signup_applications)": "a508afe7f00630f04a301a77df1db599",
    "public.zella_admin_signup_drafts(text,text,integer)": "32564cd55f7e68133ae85a194e694166",
    "public.zella_admin_signup_draft_get(uuid)": "30c885dafc9c53e31aeeea3bcac61722",
    "public.zella_admin_signup_draft_contact(uuid)": "abc539581480e339a662c73364064bb9",
    "public.zella_admin_signup_draft_save(uuid,text,jsonb,timestamp with time zone)": "cb07cee11d44d6adf2ea3396610196ed",
    "public.zella_admin_signup_draft_finish_link(uuid)": "4251dd2f70cc94d65edff0fe7004ec9a",
    "public.zella_admin_signup_draft_remove(uuid,text,timestamp with time zone)": "60e3808c7fcb56f3dc481a9ec59c681a",
    "public.zella_signup_draft_purge(uuid,text,uuid)": "5e701fca08fcf15ae76cfe4823b25df7",
    "public.zella_signup_draft_notice(uuid,text)": "8163283a08408e56bc5e7ae15615e421",
    "public.zella_signup_draft_sweep()": "b6ed7c527ceedc709d04b15c7d322a83",
    "public.zella_signup_draft_marks()": "7e2ba99e4cfd5ad58c7468125e3fc712",
    "public.zella_signup_draft_confirm(text)": "d5f5f342fa41d70c989616a1bf1099a6",
    "public.zella_signup_bucket(public.signup_applications)": "bcec524c560481f12ff34d939c28310e",
    "public.zella_admin_signups(text,text,integer,integer)": "cb93b588f698006dc263a9b9aa824333",
    "public.zella_signup_staff_notes_append_only()": "3b2752288f88b3ce2c03723562a23299",
    "public.zella_admin_signup_notes(uuid)": "cf324026f44273699cb53b234b727ba6",
    "public.zella_admin_signup_note_add(uuid,text)": "a8b608ca77b7569c3b524d6a510719cf"
  }';
begin
  foreach d in array array['public.zella_signup_gate(text,integer)', 'public.zella_signup_business_save(jsonb,uuid)',
      'public.zella_signup_teach_save(text,jsonb,boolean)', 'public.zella_signup_voice_save(text,text[],text,text)',
      'public.zella_signup_plan_choose(text,text,text[])', 'public.zella_signup_number_reserve(text,jsonb)',
      'public.zella_signup_notifications_save(jsonb)', 'public.zella_signup_hold_release(uuid,text)',
      'public.zella_signup_hold_state(public.signup_applications)', 'public.zella_signup_mask_email(text)',
      'public.zella_support_admin_name(uuid)', 'public.zella_admin_can(text)', 'public.zella_rate_limit(text,integer,integer)',
      'public.zella_queue_platform_email(uuid,text,text,text,text,text,text,boolean,uuid,text[])', 'public.zella_signup_html(text)',
      'public.zella_voice_choices()', 'public.zella_support_mask_cards(text)'] loop
    if to_regprocedure(d) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply the sign-up files and sql/zella_support_chat.sql first)', d;
    end if;
  end loop;
  if to_regclass('public.signup_applications') is null or to_regclass('public.support_chats') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'signup_applications' and column_name = 'hold_payment_intent') then
    raise exception 'VERSION_MISMATCH: the sign-up hold or the Help chat is missing (apply sql/zella_signup_hold.sql and sql/zella_support_chat.sql first)';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
end $$;

-- 0. staff notes (server only: read and added through the admin functions below)
create table if not exists public.signup_staff_notes (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.signup_applications(id) on delete cascade,
  author_id uuid not null,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index if not exists signup_staff_notes_app on public.signup_staff_notes (application_id, created_at desc);
alter table public.signup_staff_notes enable row level security;
revoke all on public.signup_staff_notes from public, anon, authenticated;
grant all on public.signup_staff_notes to service_role;

create or replace function public.zella_signup_staff_notes_append_only() returns trigger
language plpgsql set search_path = public as $$
begin
  -- only the removal of a signup's data may delete its notes (zella_signup_draft_purge sets this for its transaction)
  if tg_op = 'DELETE' and current_setting('zella.signup_notes_purge', true) = 'on' then return old; end if;
  raise exception 'APPEND_ONLY';
end $$;
drop trigger if exists zella_signup_staff_notes_append_only on public.signup_staff_notes;
create trigger zella_signup_staff_notes_append_only before update or delete on public.signup_staff_notes
  for each row execute function public.zella_signup_staff_notes_append_only();

-- 1. the columns (server only: the applicant reads the marks through zella_signup_draft_marks)
alter table public.signup_applications
  add column if not exists active_at timestamptz,
  add column if not exists last_edit_by text check (last_edit_by is null or last_edit_by in ('business', 'zella_voice')),
  add column if not exists staff_marks jsonb not null default '{}'::jsonb check (jsonb_typeof(staff_marks) = 'object' and pg_column_size(staff_marks) <= 8192),
  add column if not exists draft_reminded_1_at timestamptz,
  add column if not exists draft_reminded_2_at timestamptz,
  add column if not exists finish_link_sent_at timestamptz,
  add column if not exists finish_link_sent_by uuid references auth.users (id) on delete set null,
  add column if not exists removed_at timestamptz,
  add column if not exists removed_reason text check (removed_reason is null or removed_reason in ('spam', 'duplicate', 'business_asked', 'inactive')),
  add column if not exists removed_by uuid references auth.users (id) on delete set null;
update public.signup_applications set active_at = coalesce(updated_at, started_at) where active_at is null;
alter table public.signup_applications alter column active_at set default now();
alter table public.signup_applications alter column active_at set not null;
create index if not exists signup_applications_drafts on public.signup_applications (active_at desc)
  where status in ('started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed', 'held', 'hold_released', 'paid', 'checklist_done');

-- 2. the activity clock, the version check and the Submit guard
create or replace function public.zella_signup_draft_activity_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_expect text := coalesce(current_setting('zella.signup_expect', true), ''); v_staff text := coalesce(current_setting('zella.signup_staff', true), '');
begin
  -- a team save's version, checked under the business's own locks: the first change to this row must start from it
  if v_expect <> '' and split_part(v_expect, '|', 1) = new.id::text then
    if old.active_at is distinct from split_part(v_expect, '|', 2)::timestamptz then
      raise exception '%', case when old.last_edit_by = 'zella_voice' then 'CHANGED_BY_TEAM' else 'CHANGED_BY_BUSINESS' end;
    end if;
    perform set_config('zella.signup_expect', '', true);
  end if;
  -- Submit waits until the business has checked every step the team filled in
  if new.status = 'submitted' and old.status is distinct from 'submitted' and new.staff_marks <> '{}'::jsonb then
    raise exception 'CONFIRM_ZELLA_VOICE_STEPS';
  end if;
  if (new.draft, new.consents, new.status, new.norm_name, new.norm_domain, new.norm_phone, new.norm_address, new.phone_choice,
      new.forward_number_e164, new.reserved_area_code, new.review)
     is distinct from
     (old.draft, old.consents, old.status, old.norm_name, old.norm_domain, old.norm_phone, old.norm_address, old.phone_choice,
      old.forward_number_e164, old.reserved_area_code, old.review) then
    new.active_at := greatest(clock_timestamp(), old.active_at + interval '1 microsecond');
    new.last_edit_by := case when v_staff = new.id::text then 'zella_voice' else 'business' end;
    new.draft_reminded_1_at := null;   -- a change starts the 30 days again, and the reminders with them
    new.draft_reminded_2_at := null;
  end if;
  return new;
end $$;
drop trigger if exists zella_signup_draft_activity on public.signup_applications;
create trigger zella_signup_draft_activity before update on public.signup_applications
  for each row execute function public.zella_signup_draft_activity_trg();

-- 3. helpers
-- a draft: an open application the business is still filling in (sent for review or changes asked are the review's)
create or replace function public.zella_signup_is_draft(a public.signup_applications) returns boolean
language sql stable set search_path = public as $$
  select a.status in ('started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed',
                      'held', 'hold_released', 'paid', 'checklist_done')
$$;
-- the step reached, as the sign-up screens number them (1 Account to 9 Setup)
create or replace function public.zella_signup_draft_step(a public.signup_applications) returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object('n', n, 'of', 9, 'key', k) from (
    select case a.status when 'started' then 2 when 'consented' then 3 when 'business_saved' then 4 when 'teach_saved' then 5
             when 'receptionist_saved' then 6 when 'plan_chosen' then 7 when 'reviewed' then 8 when 'hold_released' then 8 else 9 end n,
           case a.status when 'started' then 'consent' when 'consented' then 'business' when 'business_saved' then 'teach'
             when 'teach_saved' then 'voice' when 'receptionist_saved' then 'plan' when 'plan_chosen' then 'review'
             when 'reviewed' then 'payment' when 'hold_released' then 'payment' else 'setup' end k) x
$$;

-- the status tab a signup is under in Businesses, Signups (D-348 layout, owner 21 Dec 2026)
create or replace function public.zella_signup_bucket(a public.signup_applications) returns text
language sql stable set search_path = public as $$
  select case when public.zella_signup_is_draft(a) then 'progress' when a.status = 'submitted' then 'waiting'
              when a.status = 'changes_requested' then 'changes' when a.status in ('approved', 'live') then 'approved'
              when a.status in ('declined', 'refunded') then 'declined' when a.status = 'abandoned' then 'removed' else 'progress' end
$$;

-- 4. one row of the Drafts list: never a phone number; the email masked
create or replace function public.zella_admin_signup_draft_row(a public.signup_applications) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', a.id, 'business_name', b.name, 'industry', i.name, 'status', a.status,
    'bucket', public.zella_signup_bucket(a), 'business_id', a.business_id,
    'email_masked', public.zella_signup_mask_email(u.email),
    'submitted_at', a.submitted_at, 'decided_at', a.decided_at, 'automatic', a.decision_source = 'auto',
    'decided_by_name', case when a.decided_by is not null then public.zella_support_admin_name(a.decided_by) end,
    -- an approved signup is a business now (in All businesses): its stage there
    'stage', case when a.status in ('approved', 'live') then case when b.onboarding_status = 'active' then 'live' else 'setting_up' end end,
    'removed_at', a.removed_at, 'removed_reason', a.removed_reason,
    'step', public.zella_signup_draft_step(a), 'last_active_at', a.active_at, 'last_edit_by', a.last_edit_by,
    'started_at', a.started_at,
    'plan', jsonb_build_object('tier', a.draft #>> '{plan,tier}', 'interval', a.draft #>> '{plan,interval}'),
    'not_paid', a.hold_payment_intent is null and a.status not in ('paid', 'checklist_done')
                or public.zella_signup_hold_state(a) = 'released',
    'hold', case when a.hold_payment_intent is not null then jsonb_build_object('state', public.zella_signup_hold_state(a),
      'deadline', a.hold_deadline) end,
    'reminder_sent_at', nullif(greatest(coalesce(a.draft_reminded_1_at, '-infinity'), coalesce(a.draft_reminded_2_at, '-infinity'),
                                        coalesce(a.hold_reminded_at, '-infinity')), '-infinity'::timestamptz),
    'finish_link_sent_at', a.finish_link_sent_at,
    'team_steps', (select count(*) from jsonb_object_keys(a.staff_marks)),
    'removal_at', case when a.hold_payment_intent is null and a.status not in ('paid', 'checklist_done') then a.active_at + interval '30 days' end,
    'chat', (select jsonb_build_object('id', c.id, 'status', c.status, 'reason', c.escalation_reason, 'critical', c.critical,
               'with', c.assigned_name, 'waiting_minutes', case when c.status = 'waiting' then floor(extract(epoch from now() - c.escalated_at) / 60)::int end)
               from public.support_chats c where c.application_id = a.id and c.status <> 'closed' order by c.created_at desc limit 1))
    from (select 1) one
    left join public.businesses b on b.id = a.business_id
    left join public.industries i on i.id = b.industry_id
    left join auth.users u on u.id = a.user_id
$$;

-- 5. the Drafts list. p_filter: all | chat (an open Help chat) | not_paid | held. Open chats first (waiting for a person
-- and critical first), then the most recently active.
create or replace function public.zella_admin_signup_drafts(p_filter text default 'all', p_search text default null, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_limit int := greatest(1, least(coalesce(p_limit, 50), 100)); v_q text := nullif(btrim(coalesce(p_search, '')), ''); v_rows jsonb; n int;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if coalesce(p_filter, 'all') not in ('all', 'chat', 'not_paid', 'held') or length(coalesce(v_q, '')) > 80 then raise exception 'INVALID_INPUT'; end if;
  with d as (
    select a, c.status as chat_status, c.critical,
           (a.hold_payment_intent is null and a.status not in ('paid', 'checklist_done')) or public.zella_signup_hold_state(a) = 'released' as not_paid,
           public.zella_signup_hold_state(a) in ('held', 'ending') as held
      from public.signup_applications a
      left join lateral (select x.status, x.critical from public.support_chats x
                          where x.application_id = a.id and x.status <> 'closed' order by x.created_at desc limit 1) c on true
      left join public.businesses b on b.id = a.business_id
     where public.zella_signup_is_draft(a)
       and (v_q is null or b.name ilike '%' || replace(replace(v_q, '%', ''), '_', '') || '%')
  ), f as (
    select * from d where case coalesce(p_filter, 'all') when 'chat' then chat_status is not null when 'not_paid' then not_paid
                                                         when 'held' then held else true end
  )
  select coalesce(jsonb_agg(public.zella_admin_signup_draft_row(x.a) order by x.o1, x.o2, (x.a).active_at desc, (x.a).id), '[]'::jsonb), count(*)
    into v_rows, n
    from (select f.a, case when f.chat_status = 'waiting' then 0 when f.chat_status is not null then 1 else 2 end o1,
                 case when f.critical then 0 else 1 end o2
            from f order by 2, 3, (f.a).active_at desc, (f.a).id limit v_limit + 1) x;
  if n > v_limit then
    v_rows := v_rows - v_limit;
  end if;
  return jsonb_build_object('filter', coalesce(p_filter, 'all'), 'rows', v_rows, 'more', n > v_limit,
    'counts', (select jsonb_build_object('all', count(*), 'chat', count(*) filter (where chat_status is not null),
                 'not_paid', count(*) filter (where not_paid), 'held', count(*) filter (where held)) from (
                 select c.status as chat_status,
                        (a.hold_payment_intent is null and a.status not in ('paid', 'checklist_done')) or public.zella_signup_hold_state(a) = 'released' as not_paid,
                        public.zella_signup_hold_state(a) in ('held', 'ending') as held
                   from public.signup_applications a
                   left join lateral (select x.status from public.support_chats x where x.application_id = a.id and x.status <> 'closed' limit 1) c on true
                  where public.zella_signup_is_draft(a)) s));
end $$;

-- 5b. Businesses, Signups (D-348 layout, owner 21 Dec 2026): one list of everyone who started signing up, in every state.
-- p_status: all | progress | waiting | changes | approved | declined | removed. Search by business name or email (the
-- email is matched, never shown: it is masked in the row). Waiting for review first (strong risk first, then the oldest),
-- then the most recently active or decided. businesses.view, like All businesses; no phone numbers.
create or replace function public.zella_admin_signups(p_status text default 'all', p_search text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_limit int := greatest(1, least(coalesce(p_limit, 50), 100)); v_offset int := greatest(0, least(coalesce(p_offset, 0), 10000));
        v_q text := nullif(btrim(coalesce(p_search, '')), ''); v_status text := coalesce(p_status, 'all'); v_rows jsonb; n int;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if v_status not in ('all', 'progress', 'waiting', 'changes', 'approved', 'declined', 'removed') or length(coalesce(v_q, '')) > 80 then
    raise exception 'INVALID_INPUT';
  end if;
  v_q := replace(replace(replace(v_q, '\', ''), '%', ''), '_', '');
  with s as (
    select a, public.zella_signup_bucket(a) as bucket
      from public.signup_applications a
      left join public.businesses b on b.id = a.business_id
      left join auth.users u on u.id = a.user_id
     where (v_q is null or v_q = '' or b.name ilike '%' || v_q || '%' or u.email ilike '%' || v_q || '%')
  ), f as (
    select s.a, s.bucket,
           case when s.bucket = 'waiting' then 0 else 1 end o1,
           case when s.bucket = 'waiting' and coalesce(((s.a).risk_flags ->> 'strong')::boolean, false) then 0 else 1 end o2,
           case when s.bucket = 'waiting' then (s.a).submitted_at end o3,
           coalesce((s.a).decided_at, (s.a).active_at) o4
      from s where v_status = 'all' or s.bucket = v_status
  )
  select coalesce(jsonb_agg(public.zella_admin_signup_draft_row(x.a) order by x.o1, x.o2, x.o3 asc nulls last, x.o4 desc, (x.a).id), '[]'::jsonb), count(*)
    into v_rows, n
    from (select * from f order by o1, o2, o3 asc nulls last, o4 desc, (f.a).id offset v_offset limit v_limit + 1) x;
  if n > v_limit then
    v_rows := v_rows - v_limit;
  end if;
  return jsonb_build_object('status', v_status, 'rows', v_rows, 'more', n > v_limit, 'offset', v_offset,
    'can_edit', coalesce(public.zella_admin_can('support.manage'), false),
    'counts', (select jsonb_build_object('progress', count(*) filter (where k = 'progress'), 'waiting', count(*) filter (where k = 'waiting'),
                 'changes', count(*) filter (where k = 'changes'), 'approved', count(*) filter (where k = 'approved'),
                 'declined', count(*) filter (where k = 'declined'), 'removed', count(*) filter (where k = 'removed'), 'all', count(*))
                 from (select public.zella_signup_bucket(a) k from public.signup_applications a) c));
end $$;

-- 6. one draft: its steps (done, and by whom), the content to edit, the Help chat and the activity log
create or replace function public.zella_admin_signup_draft_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; b public.businesses; v_steps jsonb := '[]'::jsonb; s record; v_done boolean; v_by text;
  v_hold text; v_id_status text;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into a from public.signup_applications where id = p_id;
  -- any signup opens (Businesses, Signups: its Signup tab); only a draft is edited by the team (can_edit)
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  select * into b from public.businesses where id = a.business_id;
  v_hold := public.zella_signup_hold_state(a);
  select d.status into v_id_status from public.business_verification_documents d
   where d.business_id = a.business_id and d.kind = 'owner_identity' and d.status <> 'replaced' order by d.created_at desc limit 1;
  for s in select * from (values
      (1, 'account', true), (2, 'consent', true), (3, 'business', false), (4, 'teach.top_questions', false), (5, 'voice', false),
      (6, 'plan', false), (7, 'review', true), (8, 'payment', true), (9, 'teach.services', false), (10, 'teach.hours', false),
      (11, 'teach.service_area', false), (12, 'teach.questions', false), (13, 'teach.emergencies', false), (14, 'teach.transfers', false),
      (15, 'teach.never_say', false), (16, 'id', true), (17, 'phone', false), (18, 'notifications', false), (19, 'test_call', true)) v(o, k, only_business) loop
    v_done := case s.k
      when 'account' then true
      when 'consent' then coalesce(a.consents ?& array['terms', 'privacy', 'calls'], false)
      when 'business' then a.business_id is not null
      when 'voice' then a.draft ? 'voice'
      when 'plan' then a.draft ? 'plan'
      when 'review' then a.review is not null and not coalesce((a.review ->> 'stale')::boolean, false)
      when 'payment' then v_hold in ('held', 'ending', 'captured') or a.status in ('paid', 'checklist_done')
      when 'id' then v_id_status is not null
      when 'phone' then a.phone_choice is not null
      when 'notifications' then a.draft #> '{checklist,notifications}' is not null
      when 'test_call' then a.test_call_at is not null or coalesce(a.draft #>> '{checklist,test_call,state}', 'todo') <> 'todo'
      else coalesce((a.draft #>> array['teach', substr(s.k, 7), 'confirmed'])::boolean, false) end;
    v_by := case when a.staff_marks ? s.k then 'zella_voice' when v_done then 'business' end;
    v_steps := v_steps || jsonb_build_array(jsonb_build_object('key', s.k, 'done', v_done, 'by', v_by, 'business_only', s.only_business,
      'marked_at', a.staff_marks #>> array[s.k, 'at'], 'marked_by', a.staff_marks #>> array[s.k, 'by_name']));
  end loop;
  return jsonb_build_object(
    'row', public.zella_admin_signup_draft_row(a),
    'version', a.active_at,
    'steps', v_steps,
    'business', jsonb_build_object('name', b.name, 'industry_id', b.industry_id, 'website', b.website,
      'phone_masked', case when length(regexp_replace(coalesce(b.phone, ''), '\D', '', 'g')) >= 4 then '•••' || right(regexp_replace(b.phone, '\D', '', 'g'), 4) end,
      'address_line_1', b.address_line_1, 'address_line_2', b.address_line_2, 'city', b.city, 'state', b.state,
      'postal_code', b.postal_code, 'timezone', b.timezone, 'locations', coalesce(a.draft ->> 'locations', 'one')),
    'teach', coalesce(a.draft -> 'teach', '{}'::jsonb),
    'voice', a.draft -> 'voice',
    'plan', a.draft -> 'plan',
    -- the current price list's add-on names, so the team sees names, never codes (a plan change that a chosen add-on
    -- doesn't fit names it)
    'addon_names', (select coalesce(jsonb_object_agg(ad.addon_code, ad.name), '{}'::jsonb) from public.pricing_addons ad
                     where ad.catalog_version = (select v.version from public.pricing_catalog_versions v where v.is_current)),
    'phone', jsonb_build_object('choice', a.phone_choice, 'area_code', a.reserved_area_code,
      'number_masked', case when a.forward_number_e164 is not null then '•••' || right(a.forward_number_e164, 4) end,
      'carrier', a.forward_carrier, 'forward_when', a.draft #>> '{checklist,phone,forward_when}'),
    'notifications', a.draft #> '{checklist,notifications}',
    'hold', case when a.hold_payment_intent is not null then jsonb_build_object('state', v_hold, 'amount_minor', a.hold_amount_minor,
      'deadline', a.hold_deadline) end,
    'voices', public.zella_voice_choices(),
    'industries', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name) order by i.name), '[]'::jsonb)
                     from public.industries i where i.is_active and i.launch_state = 'launched' and not i.regulated),
    'chat', (select jsonb_build_object('id', c.id, 'status', c.status, 'reason', c.escalation_reason, 'critical', c.critical, 'with', c.assigned_name)
               from public.support_chats c where c.application_id = a.id and c.status <> 'closed' order by c.created_at desc limit 1),
    'activity', (select coalesce(jsonb_agg(x order by x ->> 'at' desc), '[]'::jsonb) from (
        select jsonb_build_object('at', l.created_at, 'action', l.action,
                 'who', case when l.action like 'signup\_draft.%' then coalesce(l.new_data ->> 'staff_name', 'Zella Voice')
                             when l.user_id = a.user_id then 'The business' else 'Zella Voice' end,
                 'step', l.new_data ->> 'step') x
          from public.audit_logs l
         where l.entity_type = 'signup_application' and l.entity_id = a.id
         order by l.created_at desc limit 50) t),
    'finish_link_sent_at', a.finish_link_sent_at,
    'email_live', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'email_live'), false),
    'can_edit', public.zella_signup_is_draft(a));
end $$;

-- 7. the contact details, shown only on request and audited (the list and the draft never show them)
create or replace function public.zella_admin_signup_draft_contact(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v_email text; v_phone text;
begin
  if v_uid is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_rate_limit('signup_draft:contact:' || v_uid, 30, 3600) then raise exception 'RATE_LIMITED'; end if;
  select * into a from public.signup_applications where id = p_id;
  if a.id is null or not public.zella_signup_is_draft(a) then raise exception 'NOT_FOUND'; end if;
  select email into v_email from auth.users where id = a.user_id;
  select phone into v_phone from public.businesses where id = a.business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (a.business_id, v_uid, 'signup_draft.contact_revealed', 'signup_application', a.id,
          jsonb_build_object('staff_name', public.zella_support_admin_name(v_uid)));
  return jsonb_build_object('email', v_email, 'phone', v_phone);
end $$;

-- 8. a team save: the business's own step function, run as the business, from the version the team member opened
create or replace function public.zella_admin_signup_draft_save(p_id uuid, p_step text, p_data jsonb, p_version timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; b public.businesses; v_res jsonb; v_key text; v_data jsonb := coalesce(p_data, '{}'::jsonb);
  v_sub text; v_claims text; v_name text;
begin
  if v_uid is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if p_step in ('consent', 'review', 'payment', 'id', 'test_call', 'submit', 'account') then raise exception 'BUSINESS_ONLY'; end if;
  if p_step is null or p_step not in ('business', 'teach', 'voice', 'plan', 'phone', 'notifications') then raise exception 'INVALID_INPUT'; end if;
  if jsonb_typeof(v_data) <> 'object' or pg_column_size(v_data) > 40000 then raise exception 'INVALID_INPUT'; end if;
  if p_version is null then raise exception 'VERSION_REQUIRED'; end if;
  if not public.zella_rate_limit('signup_draft:save:' || v_uid, 60, 60) then raise exception 'RATE_LIMITED'; end if;
  select * into a from public.signup_applications where id = p_id;
  if a.id is null or not public.zella_signup_is_draft(a) then raise exception 'NOT_FOUND'; end if;
  if a.active_at is distinct from p_version then
    raise exception '%', case when a.last_edit_by = 'zella_voice' then 'CHANGED_BY_TEAM' else 'CHANGED_BY_BUSINESS' end;
  end if;
  v_key := case p_step when 'teach' then case when v_data ->> 'section' = 'top_questions' then 'teach.top_questions' else 'teach.' || coalesce(v_data ->> 'section', '') end else p_step end;
  if p_step = 'business' then
    -- a field the form leaves out keeps the value it has (the phone number is never sent back to the screen)
    select * into b from public.businesses where id = a.business_id;
    v_data := jsonb_strip_nulls(jsonb_build_object('name', b.name, 'industry_id', b.industry_id, 'website', b.website, 'phone', b.phone,
      'address_line_1', b.address_line_1, 'address_line_2', b.address_line_2, 'city', b.city, 'state', b.state,
      'postal_code', b.postal_code, 'timezone', b.timezone, 'locations', a.draft ->> 'locations')) || v_data;
  end if;
  if p_step = 'plan' and not (v_data ? 'addons') then
    -- a team plan change keeps the add-ons the business chose; one the new plan doesn't offer is refused by name
    -- (ADDON_NOT_OFFERED from the business's own rule), never dropped silently
    v_data := v_data || jsonb_build_object('addons', coalesce(a.draft #> '{plan,addons}', '[]'::jsonb));
  end if;
  -- run as the business: its rules, limits, locks and audit; the version checked again under its locks
  v_sub := coalesce(current_setting('request.jwt.claim.sub', true), '');
  v_claims := coalesce(current_setting('request.jwt.claims', true), '');
  -- (request.jwt.claim.sub only when the request carries it: an empty one would hide the claims from auth.uid())
  if v_sub <> '' then perform set_config('request.jwt.claim.sub', a.user_id::text, true); end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a.user_id, 'role', 'authenticated')::text, true);
  perform set_config('zella.signup_staff', a.id::text, true);
  perform set_config('zella.signup_expect', a.id::text || '|' || p_version::text, true);
  begin
    v_res := case p_step
      when 'business' then public.zella_signup_business_save(v_data, coalesce(a.business_key, gen_random_uuid()))
      when 'teach' then public.zella_signup_teach_save(v_data ->> 'section', v_data -> 'content', true)
      when 'voice' then public.zella_signup_voice_save(v_data ->> 'voice_id',
                          (select array_agg(x) from jsonb_array_elements_text(coalesce(v_data -> 'languages', '["en"]'::jsonb)) x),
                          v_data ->> 'name', v_data ->> 'greeting')
      when 'plan' then public.zella_signup_plan_choose(v_data ->> 'tier', v_data ->> 'interval',
                          (select coalesce(array_agg(x), '{}') from jsonb_array_elements_text(coalesce(v_data -> 'addons', '[]'::jsonb)) x))
      when 'phone' then public.zella_signup_number_reserve(v_data ->> 'choice', v_data - 'choice')
      when 'notifications' then public.zella_signup_notifications_save(v_data) end;
  exception when others then
    if v_sub <> '' then perform set_config('request.jwt.claim.sub', v_sub, true); end if;
    perform set_config('request.jwt.claims', v_claims, true);
    perform set_config('zella.signup_staff', '', true);
    perform set_config('zella.signup_expect', '', true);
    raise;
  end;
  if v_sub <> '' then perform set_config('request.jwt.claim.sub', v_sub, true); end if;
  perform set_config('request.jwt.claims', v_claims, true);
  perform set_config('zella.signup_staff', '', true);
  perform set_config('zella.signup_expect', '', true);
  -- the step is the team's until the business confirms it
  v_name := public.zella_support_admin_name(v_uid);
  update public.signup_applications set staff_marks = staff_marks || jsonb_build_object(v_key, jsonb_build_object('at', now(), 'by', v_uid, 'by_name', v_name))
   where id = a.id returning * into a;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (a.business_id, v_uid, 'signup_draft.saved', 'signup_application', a.id,
          jsonb_build_object('step', v_key, 'staff_name', v_name));
  return jsonb_build_object('saved', true, 'step', v_key, 'version', a.active_at, 'status', a.status, 'result', v_res);
end $$;

-- 9. the applicant's notices about a draft (recorded; emails only while email_live is on, and only once the draft has a
-- business: notifications and platform emails belong to one). Codes W1 to W3 (W is used by no email catalogue).
create or replace function public.zella_signup_draft_notice(p_app uuid, p_code text) returns boolean
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_name text; v_email text; v_url text; v_subject text; v_text text; v_key text;
begin
  select * into a from public.signup_applications where id = p_app;
  if a.id is null or a.business_id is null or p_code not in ('W1', 'W2', 'W3') then return false; end if;
  select name into v_name from public.businesses where id = a.business_id;
  select email into v_email from auth.users where id = a.user_id;
  v_url := nullif(btrim(coalesce(public.zella_setting('app_base_url', 'null'::jsonb) #>> '{}', '')), '');
  v_url := case when v_url is not null then rtrim(v_url, '/') || '/signup' end;
  if p_code = 'W1' then
    v_subject := 'Finish setting up Zella Voice';
    v_text := 'You started setting up Zella Voice for ' || coalesce(v_name, 'your business') || '. Your answers are saved, so you can pick up where you left off'
      || coalesce(': ' || v_url, ' when you sign in again') || '.';
  elsif p_code = 'W2' then
    v_subject := 'Your Zella Voice setup is waiting';
    v_text := 'Your Zella Voice signup for ' || coalesce(v_name, 'your business') || ' isn''t finished yet. We keep an unfinished signup for 30 days after its last change. Continue'
      || coalesce(' here: ' || v_url, ' when you sign in again') || '.';
  else
    v_subject := 'Zella Voice filled in some steps for you';
    v_text := 'Our team filled in some steps of your Zella Voice signup for ' || coalesce(v_name, 'your business')
      || '. Please check them, finish the steps only you can do, and send it for review' || coalesce(': ' || v_url, ' when you sign in again') || '.';
  end if;
  insert into public.notifications (business_id, user_id, type, title, message, action_url, metadata)
  values (a.business_id, a.user_id, 'signup_draft', v_subject, left(v_text, 1000), '/signup', jsonb_build_object('application_id', a.id, 'code', p_code));
  if v_email is not null and coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'email_live'), false) then
    v_key := 'email:' || p_code || ':' || a.id || ':' || to_char(a.active_at at time zone 'UTC', 'YYYYMMDDHH24MISSUS')
             || case when p_code = 'W3' then ':' || to_char(now() at time zone 'UTC', 'YYYYMMDDHH24MISSUS') else '' end;
    perform public.zella_queue_platform_email(a.business_id, p_code, v_key, v_email, v_subject,
      '<p>' || public.zella_signup_html(v_text) || '</p>', v_text, false, a.user_id, '{}');
    return true;
  end if;
  return false;
end $$;

-- 10. the finish link: tells the business the team filled in steps; an email only while email_live is on
create or replace function public.zella_admin_signup_draft_finish_link(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v_sent boolean;
begin
  if v_uid is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into a from public.signup_applications where id = p_id for update;
  if a.id is null or not public.zella_signup_is_draft(a) then raise exception 'NOT_FOUND'; end if;
  if a.business_id is null then raise exception 'NO_BUSINESS_YET'; end if;   -- nowhere to put the notice before the Business step
  if a.finish_link_sent_at > now() - interval '10 minutes' then raise exception 'SENT_RECENTLY'; end if;
  v_sent := public.zella_signup_draft_notice(a.id, 'W3');
  update public.signup_applications set finish_link_sent_at = now(), finish_link_sent_by = v_uid where id = a.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (a.business_id, v_uid, 'signup_draft.finish_link', 'signup_application', a.id,
          jsonb_build_object('email_sent', v_sent, 'staff_name', public.zella_support_admin_name(v_uid)));
  return jsonb_build_object('in_app', true, 'email_sent', v_sent,
    'words', case when v_sent then 'Sent. The business gets an email and sees it when they sign in.'
                  else 'Saved. No email was sent because emails are off. The business sees it when they sign in.' end);
end $$;

-- 11. removing a draft (server only): closed as abandoned, its answers cleared, its Help chat closed; a card hold is
-- released first through the hold's own path. Never a draft that was charged.
create or replace function public.zella_signup_draft_purge(p_app uuid, p_reason text, p_by uuid) returns text
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_hold text; v_released text := 'none';
begin
  if p_reason not in ('spam', 'duplicate', 'business_asked', 'inactive') then raise exception 'INVALID_INPUT'; end if;
  select * into a from public.signup_applications where id = p_app for update;
  if a.id is null or not public.zella_signup_is_draft(a) then return 'nothing'; end if;
  v_hold := public.zella_signup_hold_state(a);
  if a.hold_captured_at is not null or a.status in ('paid', 'checklist_done') and a.hold_payment_intent is null then raise exception 'DRAFT_PAID'; end if;
  if a.hold_payment_intent is not null and a.hold_released_at is null then
    v_released := public.zella_signup_hold_release(a.id, case when p_reason = 'duplicate' then 'duplicate' else 'decline' end);
  end if;
  update public.signup_applications set status = 'abandoned', draft = '{}'::jsonb, review = null, staff_marks = '{}'::jsonb,
         removed_at = now(), removed_reason = p_reason, removed_by = p_by, updated_at = now()
   where id = a.id returning * into a;
  update public.support_chats set status = 'closed', closed_at = now(), closed_by = 'system'
   where application_id = a.id and status <> 'closed';
  perform set_config('zella.signup_notes_purge', 'on', true);
  delete from public.signup_staff_notes where application_id = a.id;
  perform set_config('zella.signup_notes_purge', 'off', true);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (a.business_id, p_by, 'signup_draft.removed', 'signup_application', a.id,
          jsonb_build_object('reason', p_reason, 'hold', v_released, 'staff_name', case when p_by is not null then public.zella_support_admin_name(p_by) end));
  return case when v_released = 'queued' then 'removed_hold_released' else 'removed' end;
end $$;

create or replace function public.zella_admin_signup_draft_remove(p_id uuid, p_reason text, p_version timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v text; v_user uuid;
begin
  if v_uid is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if p_reason is null or p_reason not in ('spam', 'duplicate', 'business_asked') then raise exception 'REASON_REQUIRED'; end if;
  select user_id into v_user from public.signup_applications where id = p_id;
  if v_user is null then raise exception 'NOT_FOUND'; end if;
  -- the business's own lock first (as its step functions take it), then its row
  perform pg_advisory_xact_lock(hashtextextended('zella_signup_user:' || v_user::text, 0));
  select * into a from public.signup_applications where id = p_id for update;
  if a.id is null or not public.zella_signup_is_draft(a) then raise exception 'NOT_FOUND'; end if;
  if p_version is null then raise exception 'VERSION_REQUIRED'; end if;
  if a.active_at is distinct from p_version then
    raise exception '%', case when a.last_edit_by = 'zella_voice' then 'CHANGED_BY_TEAM' else 'CHANGED_BY_BUSINESS' end;
  end if;
  v := public.zella_signup_draft_purge(a.id, p_reason, v_uid);
  return jsonb_build_object('result', v, 'hold_released', v = 'removed_hold_released');
end $$;

-- 12. the draft timer (pg_cron, hourly): in batches of 200, each draft on its own row (skip locked). Unpaid drafts only:
-- a reminder 1 day and 3 days after the last change, removal 30 days after it.
create or replace function public.zella_signup_draft_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; n1 int := 0; n2 int := 0; nr int := 0;
begin
  for a in select * from public.signup_applications
            where status in ('started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed', 'hold_released')
              and (hold_payment_intent is null or hold_released_at is not null)
              and active_at <= now() - interval '1 day'
              and (active_at <= now() - interval '30 days' or draft_reminded_1_at is null
                   or (draft_reminded_2_at is null and active_at <= now() - interval '3 days'))
            order by active_at limit 200 for update skip locked loop
    if a.active_at <= now() - interval '30 days' then
      perform public.zella_signup_draft_purge(a.id, 'inactive', null);
      nr := nr + 1;
    elsif a.draft_reminded_2_at is null and a.active_at <= now() - interval '3 days' then
      perform public.zella_signup_draft_notice(a.id, 'W2');
      update public.signup_applications set draft_reminded_2_at = now(), draft_reminded_1_at = coalesce(draft_reminded_1_at, now()) where id = a.id;
      n2 := n2 + 1;
    elsif a.draft_reminded_1_at is null then
      perform public.zella_signup_draft_notice(a.id, 'W1');
      update public.signup_applications set draft_reminded_1_at = now() where id = a.id;
      n1 := n1 + 1;
    end if;
  end loop;
  return jsonb_build_object('reminded_day_1', n1, 'reminded_day_3', n2, 'removed', nr);
end $$;

-- 13. the applicant: which steps the team filled in, and confirming them (one, or all)
create or replace function public.zella_signup_draft_marks() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications;
begin
  a := public.zella_signup_gate('status', 0);
  if a.id is null then return jsonb_build_object('marks', '{}'::jsonb); end if;
  return jsonb_build_object('marks', (select coalesce(jsonb_object_agg(key, jsonb_build_object('at', value ->> 'at')), '{}'::jsonb)
                                        from jsonb_each(a.staff_marks)));
end $$;

create or replace function public.zella_signup_draft_confirm(p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_keys text[];
begin
  a := public.zella_signup_gate('status', 1);
  if p_key is null or (p_key <> 'all' and not (a.staff_marks ? p_key)) then raise exception 'NOT_MARKED'; end if;
  v_keys := case when p_key = 'all' then (select coalesce(array_agg(k), '{}') from jsonb_object_keys(a.staff_marks) k) else array[p_key] end;
  update public.signup_applications set staff_marks = staff_marks - v_keys where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'team_steps_confirmed', jsonb_build_object('steps', to_jsonb(v_keys)));
  return jsonb_build_object('marks', (select coalesce(jsonb_object_agg(key, jsonb_build_object('at', value ->> 'at')), '{}'::jsonb)
                                        from jsonb_each(a.staff_marks)));
end $$;

-- 14. the job, scheduled when pg_cron is there (recorded, so the rollback removes only what this file made)
-- 12. staff notes: read with businesses.view, added with support.manage (as a team save); never the business's
create or replace function public.zella_admin_signup_notes(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.signup_applications where id = p_id) then raise exception 'NOT_FOUND'; end if;
  return jsonb_build_object(
    'can_add', coalesce(public.zella_admin_can('support.manage'), false),
    'notes', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'author', public.zella_support_admin_name(n.author_id),
                         'created_at', n.created_at) order by n.created_at desc, n.id desc)
                       from (select * from public.signup_staff_notes where application_id = p_id order by created_at desc limit 200) n), '[]'::jsonb));
end $$;

create or replace function public.zella_admin_signup_note_add(p_id uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_body text := btrim(coalesce(p_body, '')); v_mask jsonb; a public.signup_applications; n public.signup_staff_notes;
begin
  if v_uid is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if char_length(v_body) < 1 or char_length(v_body) > 2000 then raise exception 'INVALID_INPUT'; end if;
  if v_body ~ '(sk|rk|pk)_(live|test)_[A-Za-z0-9]|whsec_[A-Za-z0-9]' then raise exception 'NO_KEYS'; end if;
  select * into a from public.signup_applications where id = p_id;
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  if not public.zella_rate_limit('signup_note:' || v_uid::text, 30, 60) then raise exception 'RATE_LIMITED'; end if;
  v_mask := public.zella_support_mask_cards(v_body);
  insert into public.signup_staff_notes (application_id, author_id, body) values (a.id, v_uid, v_mask ->> 'text') returning * into n;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (a.business_id, v_uid, 'signup_note.added', 'signup_application', a.id,
          jsonb_build_object('note_id', n.id, 'length', char_length(n.body), 'masked', (v_mask ->> 'masked')::boolean,
                             'staff_name', public.zella_support_admin_name(v_uid)));
  return jsonb_build_object('id', n.id, 'body', n.body, 'author', public.zella_support_admin_name(v_uid), 'created_at', n.created_at,
                            'masked', (v_mask ->> 'masked')::boolean);
end $$;

do $$
declare v_id bigint;
begin
  if to_regnamespace('cron') is null then return; end if;
  if not exists (select 1 from cron.job where jobname = 'zella_signup_draft_sweep') then
    v_id := cron.schedule('zella_signup_draft_sweep', '17 * * * *', 'select public.zella_signup_draft_sweep()');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_signup_drafts', 'created: cron zella_signup_draft_sweep', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

-- grants: the admin and applicant functions for signed in people (each checks its caller); the rest server only
do $$
declare f text;
begin
  foreach f in array array['zella_signup_draft_activity_trg()', 'zella_signup_draft_step(public.signup_applications)',
      'zella_signup_is_draft(public.signup_applications)', 'zella_admin_signup_draft_row(public.signup_applications)',
      'zella_signup_bucket(public.signup_applications)',
      'zella_signup_draft_purge(uuid,text,uuid)', 'zella_signup_draft_notice(uuid,text)', 'zella_signup_draft_sweep()',
      'zella_signup_staff_notes_append_only()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_admin_signup_drafts(text,text,integer)', 'zella_admin_signups(text,text,integer,integer)', 'zella_admin_signup_draft_get(uuid)',
      'zella_admin_signup_draft_contact(uuid)', 'zella_admin_signup_draft_save(uuid,text,jsonb,timestamp with time zone)',
      'zella_admin_signup_draft_finish_link(uuid)', 'zella_admin_signup_draft_remove(uuid,text,timestamp with time zone)',
      'zella_signup_draft_marks()', 'zella_signup_draft_confirm(text)',
      'zella_admin_signup_notes(uuid)', 'zella_admin_signup_note_add(uuid,text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

-- the end state: every owned function is this file's version
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_draft_activity_trg()": "d9c4085f2fb49322fedac1f2c9dd09d5",
    "public.zella_signup_draft_step(public.signup_applications)": "a8fc8cebc3f60d0eac334232826c3fd7",
    "public.zella_signup_is_draft(public.signup_applications)": "dc73a8249bf9b50f4c88100bc51ea58b",
    "public.zella_admin_signup_draft_row(public.signup_applications)": "a508afe7f00630f04a301a77df1db599",
    "public.zella_admin_signup_drafts(text,text,integer)": "32564cd55f7e68133ae85a194e694166",
    "public.zella_admin_signup_draft_get(uuid)": "30c885dafc9c53e31aeeea3bcac61722",
    "public.zella_admin_signup_draft_contact(uuid)": "abc539581480e339a662c73364064bb9",
    "public.zella_admin_signup_draft_save(uuid,text,jsonb,timestamp with time zone)": "cb07cee11d44d6adf2ea3396610196ed",
    "public.zella_admin_signup_draft_finish_link(uuid)": "4251dd2f70cc94d65edff0fe7004ec9a",
    "public.zella_admin_signup_draft_remove(uuid,text,timestamp with time zone)": "60e3808c7fcb56f3dc481a9ec59c681a",
    "public.zella_signup_draft_purge(uuid,text,uuid)": "5e701fca08fcf15ae76cfe4823b25df7",
    "public.zella_signup_draft_notice(uuid,text)": "8163283a08408e56bc5e7ae15615e421",
    "public.zella_signup_draft_sweep()": "b6ed7c527ceedc709d04b15c7d322a83",
    "public.zella_signup_draft_marks()": "7e2ba99e4cfd5ad58c7468125e3fc712",
    "public.zella_signup_draft_confirm(text)": "d5f5f342fa41d70c989616a1bf1099a6",
    "public.zella_signup_bucket(public.signup_applications)": "bcec524c560481f12ff34d939c28310e",
    "public.zella_admin_signups(text,text,integer,integer)": "cb93b588f698006dc263a9b9aa824333",
    "public.zella_signup_staff_notes_append_only()": "3b2752288f88b3ce2c03723562a23299",
    "public.zella_admin_signup_notes(uuid)": "cf324026f44273699cb53b234b727ba6",
    "public.zella_admin_signup_note_add(uuid,text)": "a8b608ca77b7569c3b524d6a510719cf"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
  end loop;
end $$;
commit;
