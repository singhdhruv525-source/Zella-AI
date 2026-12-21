-- Zella Voice: self sign-up on the web, part 1 (the database): ARCHITECTURE §10.21 (D-319 to D-325, D-328, D-332 and
-- the owner's approval of the mock-ups on 21 Dec 2026, D-333). Rules NN-3 (live switch, off), BIZ-8 (regulated
-- industries closed), BIZ-9, BIZ-14 (duplicates), PRV-6 (consent recorded), SEC-12 (limits on public doors), TEN-2.
-- Purpose: the server side of sign-up steps 1 to 7 (account, consent, business, Teach Ava, voice, plan, review). Nothing
-- here takes money, buys a number, creates a receptionist at the voice provider or sends anything: payment, the
-- checklist, submit, the admin decision and provisioning are later parts (§10.21.13 steps 3 to 6).
--   1. The live switch self_signup_live, listed and off. Every applicant function refuses with SELF_SIGNUP_OFF while
--      it is off. Turning it on goes through the live switch functions (both owners). This file never turns it on.
--   2. businesses.origin ('team' or 'self_signup', default 'team'), readable by app users like every other column.
--      A self signed up business can't be made active or live until its application is approved
--      (zella_signup_live_guard, SIGNUP_NOT_APPROVED); no function in this file approves one.
--   3. signup_applications: one row per sign-up, tied to its user (auth.users) and, from the Business step, to its
--      draft business. One OPEN application per user (a partial unique index): an owner or staff member of another
--      business may start one for a new business on the same account (owner, 21 Dec 2026, D-333), but never two at
--      once. Row security: the applicant reads their own row, a Zella Voice admin with businesses.view reads all;
--      nobody writes it except these functions. risk_flags and the normalised match columns are never readable by app
--      users (column grants): only server code and the later admin review read them.
--   4. The applicant functions (security definer, search_path pinned, authenticated only): zella_signup_start,
--      zella_signup_consent, zella_signup_business_save, zella_signup_teach_save, zella_signup_voice_save,
--      zella_signup_plan_choose, zella_signup_review_confirm, zella_signup_status. None takes an application or
--      business id: each finds the caller's own open application from auth.uid(), so another tenant's draft can't be
--      named, read or changed, and a refusal never says whether someone else's id exists. Each takes only a
--      per-user lock (an advisory lock on the user id), is limited per user (zella_rate_limit, one row per key and
--      minute), checks sizes, writes an audit row and moves the state only forward (§10.21.3).
--   5. zella_signup_email_exists(email, ip): true or false only, for the Account step's "This email already has a
--      Zella Voice account. Sign in instead." (the owner's explicit choice, 21 Dec 2026, D-333, knowing it shows which
--      emails are customers). Server only (service_role): the edge function in front of it checks the bot-check
--      token, which the database can't, then calls it with the visitor's IP. Limited to 10 a minute and 50 a day per IP
--      and 20 a day per email; each lookup is audited with the email's sha256 only.
--   6. Duplicates never block and never show to the applicant (owner, 21 Dec 2026): the Business step compares the
--      normalised name (case, punctuation, spacing and suffixes such as LLC or Inc), web domain, phone (last 10 digits),
--      address and the owner's email domain (free email domains ignored) with every business that is not cancelled
--      and every open application, and records matches in risk_flags for the reviewer. A name alone is a low flag;
--      website and phone, or phone and address, matching a live business is strong. Two applicants saving the same
--      details at once both get flagged: a lock per normalised value (never a global one) makes the second wait for
--      the first and then flag both. Owners and staff of other businesses are flagged existing_owner_of / staff_at.
-- Who can do what: the applicant functions are for signed in users (authenticated); the email check and the internal
-- helpers are server only. Nothing existing is replaced, so no function is archived; zella_create_business_draft
-- (jsonb, uuid) is used as production has it (md5 checked).
-- Version guard (DB-3): every function of this file absent or exactly this file's version, the table absent or exactly
-- this file's, otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock.
-- Safe to run twice. Verify: tests/self_signup/run.sh and tests/self_signup/load.sh (isolated database only).
-- Rollback: sql/rollback/zella_self_signup_rollback.sql (refuses while the switch is on or any application exists).
-- Needs the owner's approval before it is applied to production (NN-4), and both owners' approval to switch it on.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_norm_name(text)": "df9659912fd6de652651b6791a67da04",
    "public.zella_signup_norm_domain(text)": "aebebe53c9fed78d4a2cc22627c39d23",
    "public.zella_signup_norm_phone(text)": "6a2f6d852c04733c047405e848924fd0",
    "public.zella_signup_norm_address(text,text,text,text)": "206d27eaa1212221ea745a6b16518aac",
    "public.zella_signup_rank(text)": "b8a9b676927030c162fba29ca31da682",
    "public.zella_signup_open_states()": "fd515162289a5897f85adb0e14a5265c",
    "public.zella_signup_gate(text,integer)": "2c8d42ada78cc2955a78d48db2d6c756",
    "public.zella_signup_audit(public.signup_applications,text,jsonb)": "b88cca3cf52407a24a4cd988c8f4e366",
    "public.zella_signup_flag(uuid)": "9bbe0b0004cfe52a0a6b58ad6485a831",
    "public.zella_signup_live_guard()": "e0146efc737b29e225f9abaa14b43cc7",
    "public.zella_signup_email_exists(text,text)": "736527f4b4c8d6b316584342d785da0a",
    "public.zella_signup_start()": "5158a111368bf8dffe3ba638b5c599d8",
    "public.zella_signup_consent(text,text,text,boolean)": "7a86794922875e7e7a19d1962c47437d",
    "public.zella_signup_business_save(jsonb,uuid)": "cbbddf72dcde05bf79f22dd45ce6609e",
    "public.zella_signup_teach_save(text,jsonb,boolean)": "3bf3d8a3c05be21d440c00110078afa6",
    "public.zella_signup_voice_save(text,text[],text,text)": "c6f7c2d479fbe5ce720bf499179a7189",
    "public.zella_signup_plan_choose(text,text,text[])": "432a42c68ba0676d3e139c5fe61a63ac",
    "public.zella_signup_review_confirm(jsonb)": "5321891c395d0150f075b8ed20681b43",
    "public.zella_signup_status()": "316f2e3dce9483c177239bc5c5e8ef9a"
  }';
begin
  -- what this file builds on, as production has it
  if to_regclass('public.businesses') is null or to_regclass('public.live_switch_catalog') is null
     or to_regclass('public.rate_limits') is null or to_regclass('public.pricing_catalog_versions') is null
     or to_regprocedure('public.zella_rate_limit(text,integer,integer)') is null
     or to_regprocedure('public.zella_voice_choices()') is null
     or to_regprocedure('public.zella_legal_current(text)') is null
     or to_regprocedure('public.zella_admin_can(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_create_business_draft(jsonb,uuid)') is null
     or md5(pg_get_functiondef('public.zella_create_business_draft(jsonb,uuid)'::regprocedure)) <> '9a8eecb43decf5cf400010631027c208' then
    raise exception 'VERSION_MISMATCH: zella_create_business_draft(jsonb,uuid) is not the version this file was written for';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regclass('public.signup_applications') is not null and to_regprocedure(f.sig) is not null
       and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  -- a first install (no table yet) finds none of this file's functions, switch or column already there
  if to_regclass('public.signup_applications') is null then
    if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'zella\_signup\_%') then
      raise exception 'VERSION_MISMATCH: a zella_signup_ function exists before this file';
    end if;
    if exists (select 1 from public.live_switch_catalog where key = 'self_signup_live')
       or exists (select 1 from public.platform_settings where key in ('self_signup_live', 'signup_calls_consent')) then
      raise exception 'SWITCH_PRESET: self_signup_live or signup_calls_consent is already there before this file; remove it first';
    end if;
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'origin') then
      raise exception 'VERSION_MISMATCH: businesses.origin exists before this file';
    end if;
  end if;
end $$;

-- 1. the switch, off; and the text of the "how calls are handled" consent (a draft, for counsel; the owner approves it
-- before the switch goes on). An existing value is never changed on a re-run.
insert into public.live_switch_catalog (key, sort) values ('self_signup_live', 205) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('self_signup_live', 'false'::jsonb) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('signup_calls_consent', jsonb_build_object(
  'version', 'calls-2026-12-21-draft',
  'text', 'I understand how Zella Voice answers, records and summarizes my business''s calls, and that callers hear a recording notice.'))
  on conflict (key) do nothing;

-- 2. businesses.origin
alter table public.businesses add column if not exists origin text not null default 'team';
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.businesses'::regclass and conname = 'businesses_origin_check') then
    alter table public.businesses add constraint businesses_origin_check check (origin in ('team', 'self_signup'));
  end if;
end $$;
comment on column public.businesses.origin is
  'How the business started: team (created by the Zella Voice team) or self_signup (ARCHITECTURE §10.21, sql/zella_self_signup.sql)';
-- app users read businesses column by column (sql/zella_hide_inbound_email_token.sql): the new column is readable like the others
grant select (origin) on public.businesses to authenticated;

-- 3. the applications
create table if not exists public.signup_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  business_id uuid unique references public.businesses (id) on delete cascade,
  status text not null default 'started' check (status in ('started', 'consented', 'business_saved', 'teach_saved',
    'receptionist_saved', 'plan_chosen', 'reviewed', 'paid', 'checklist_done', 'submitted', 'changes_requested',
    'approved', 'live', 'declined', 'refunded', 'abandoned')),
  source text not null default 'web' check (source in ('web', 'app')),
  business_key uuid,
  consents jsonb not null default '{}'::jsonb,
  draft jsonb not null default '{}'::jsonb,
  review jsonb,
  risk_flags jsonb not null default '{}'::jsonb,
  norm_name text, norm_domain text, norm_phone text, norm_address text, email_domain text,
  phone_choice text check (phone_choice in ('new', 'keep')),
  reserved_number_masked text,
  test_call_at timestamptz,
  submitted_at timestamptz,
  decided_at timestamptz,
  decided_by uuid references auth.users (id),
  decision text check (decision in ('approved', 'changes_requested', 'declined')),
  decision_reason text,
  changes_requested jsonb,
  started_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (pg_column_size(draft) <= 262144 and pg_column_size(consents) <= 16384)
);
comment on table public.signup_applications is
  'Zella Voice self sign-up: one row per application, tied to its user and its draft business; written only by the zella_signup_ functions (ARCHITECTURE §10.21, sql/zella_self_signup.sql)';
-- one OPEN application per user; approved, live, declined, refunded and abandoned ones don't count (owner, 21 Dec 2026)
create unique index if not exists signup_applications_one_open on public.signup_applications (user_id)
  where status not in ('approved', 'live', 'declined', 'refunded', 'abandoned');
create unique index if not exists signup_applications_business_key on public.signup_applications (user_id, business_key) where business_key is not null;
create index if not exists signup_applications_user on public.signup_applications (user_id, started_at desc);
create index if not exists signup_applications_queue on public.signup_applications (status, submitted_at, id);
create index if not exists signup_applications_name on public.signup_applications (norm_name) where norm_name is not null;
create index if not exists signup_applications_domain on public.signup_applications (norm_domain) where norm_domain is not null;
create index if not exists signup_applications_phone on public.signup_applications (norm_phone) where norm_phone is not null;
create index if not exists signup_applications_address on public.signup_applications (norm_address) where norm_address is not null;
create index if not exists signup_applications_email_domain on public.signup_applications (email_domain) where email_domain is not null;
alter table public.signup_applications enable row level security;
revoke all on table public.signup_applications from public, anon, authenticated;
grant select, insert, update, delete on table public.signup_applications to service_role;
-- app users read only these columns (never risk_flags, the match columns or the reviewer's notes)
grant select (id, user_id, business_id, status, source, consents, draft, review, phone_choice, reserved_number_masked,
              test_call_at, submitted_at, decided_at, decision, changes_requested, started_at, updated_at)
  on public.signup_applications to authenticated;
drop policy if exists signup_applications_read on public.signup_applications;
create policy signup_applications_read on public.signup_applications for select to authenticated
  using (user_id = (select auth.uid()) or (select public.zella_admin_can('businesses.view')));

-- 4. helpers (server only)
create or replace function public.zella_signup_norm_name(p text) returns text
language sql immutable set search_path = public as $$
  -- letters and digits only, lower case, a trailing company suffix dropped (LLC, Inc, Co, Ltd, Corp, ...)
  select nullif(regexp_replace(regexp_replace(lower(coalesce(p, '')), '[^a-z0-9 ]', ' ', 'g'),
    '(\s+(llc|l l c|inc|incorporated|co|company|corp|corporation|ltd|limited|pllc|plc|lp|llp))+\s*$', '', 'g') , '')
$$;
create or replace function public.zella_signup_norm_domain(p text) returns text
language sql immutable set search_path = public as $$
  -- no scheme, no www., no path or port; must contain a dot
  select case when position('.' in d) > 0 then d end
    from (select nullif(regexp_replace(regexp_replace(lower(trim(coalesce(p, ''))), '^[a-z]+://', ''), '^www\.|[/:?#].*$', '', 'g'), '') d) x
$$;
create or replace function public.zella_signup_norm_phone(p text) returns text
language sql immutable set search_path = public as $$
  -- the last 10 digits, when at least 7 are given
  select case when length(d) >= 7 then right(d, 10) end from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') d) x
$$;
create or replace function public.zella_signup_norm_address(p_line text, p_city text, p_state text, p_zip text) returns text
language sql immutable set search_path = public as $$
  -- the street line with common words shortened, then city, state and the 5 digit ZIP; null without a street and ZIP
  select case when s <> '' and z <> '' then s || '|' || c || '|' || st || '|' || z end
    from (select regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
                   regexp_replace(lower(coalesce(p_line, '')), '[^a-z0-9 ]', ' ', 'g'),
                   '\mstreet\M', 'st', 'g'), '\mavenue\M', 'ave', 'g'), '\mroad\M', 'rd', 'g'),
                   '\mboulevard\M', 'blvd', 'g'), '\msuite\M', 'ste', 'g'), '\s+', '', 'g') s,
                 regexp_replace(lower(coalesce(p_city, '')), '[^a-z]', '', 'g') c,
                 regexp_replace(lower(coalesce(p_state, '')), '[^a-z]', '', 'g') st,
                 left(regexp_replace(coalesce(p_zip, ''), '[^0-9]', '', 'g'), 5) z) x
$$;
create or replace function public.zella_signup_rank(p text) returns integer
language sql immutable set search_path = public as $$
  select array_position(array['started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved',
                              'plan_chosen', 'reviewed', 'paid', 'checklist_done', 'submitted'], p)
$$;
create or replace function public.zella_signup_open_states() returns text[]
language sql immutable set search_path = public as $$
  select array['started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed',
               'paid', 'checklist_done', 'submitted', 'changes_requested']
$$;

-- the one door every applicant function passes: the switch, a signed in user, the per user limits, the per user lock,
-- and the caller's own open application (locked for this transaction). p_need: the lowest step the action needs (0 for
-- start). Answers null when the user has no open application.
create or replace function public.zella_signup_gate(p_action text, p_need integer) returns public.signup_applications
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v_ip text;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'SELF_SIGNUP_OFF';
  end if;
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  -- per user: 30 actions a minute and 600 a day (one row per key and window, never a global counter)
  if not public.zella_rate_limit('signup:u:' || v_uid, 30, 60) or not public.zella_rate_limit('signup:ud:' || v_uid, 600, 86400) then
    raise exception 'RATE_LIMITED';
  end if;
  -- per IP, when the request carries one (PostgREST passes the headers): 300 a minute
  v_ip := nullif(btrim(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1)), '');
  if v_ip is not null and not public.zella_rate_limit('signup:ip:' || v_ip, 300, 60) then
    raise exception 'RATE_LIMITED';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_signup_user:' || v_uid::text, 0));
  select * into a from public.signup_applications
   where user_id = v_uid and status = any (public.zella_signup_open_states()) for update;
  if a.id is null then
    if p_need > 0 then raise exception 'NO_APPLICATION'; end if;
    return null;
  end if;
  -- under review: nothing changes until Zella Voice decides (or asks for changes)
  if a.status = 'submitted' and p_action not in ('start', 'status') then raise exception 'UNDER_REVIEW'; end if;
  -- after payment (owner, 21 Dec 2026, D-339): the owner may still edit the consent, business, Teach Ava and voice
  -- steps until approval; the plan and the review are paid for and stay closed (plan changes go through Billing)
  if a.status in ('paid', 'checklist_done', 'changes_requested') then
    if p_action in ('start', 'status', 'consent', 'business', 'teach', 'voice') then return a; end if;
    raise exception 'STEP_CLOSED';
  end if;
  if p_need > 0 and coalesce(public.zella_signup_rank(a.status), 0) < p_need then
    raise exception 'STEP_NOT_READY';
  end if;
  return a;
end $$;

create or replace function public.zella_signup_audit(a public.signup_applications, p_action text, p_data jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (a.business_id, a.user_id, 'signup.' || p_action, 'signup_application', a.id, p_data)
$$;

-- duplicates: compares this application with every business that is not cancelled and every other open application,
-- records what matched in risk_flags (for the reviewer only), and adds the match to the other application too. The
-- caller holds the locks on the normalised values, taken before its own row (zella_signup_business_save).
create or replace function public.zella_signup_flag(p_app uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_matches jsonb; v_strong boolean; v_owner jsonb; v_staff jsonb; r record;
begin
  select * into a from public.signup_applications where id = p_app;
  if a.id is null then return '{}'::jsonb; end if;
  with biz as (
    select b.id, b.name, (b.is_active and b.onboarding_status = 'active') as live,
           array_remove(array[
             case when a.norm_name is not null and public.zella_signup_norm_name(b.name) = a.norm_name then 'name' end,
             case when a.norm_domain is not null and public.zella_signup_norm_domain(b.website) = a.norm_domain then 'website' end,
             case when a.norm_phone is not null and public.zella_signup_norm_phone(b.phone) = a.norm_phone then 'phone' end,
             case when a.norm_address is not null and public.zella_signup_norm_address(b.address_line_1, b.city, b.state, b.postal_code) = a.norm_address then 'address' end,
             case when a.email_domain is not null and public.zella_signup_norm_domain(b.website) = a.email_domain then 'email_domain' end
           ], null) m
      from public.businesses b
     where b.cancelled_at is null and b.id is distinct from a.business_id
  ), app as (
    select o.id, o.business_id, false as live,
           array_remove(array[
             case when a.norm_name is not null and o.norm_name = a.norm_name then 'name' end,
             case when a.norm_domain is not null and o.norm_domain = a.norm_domain then 'website' end,
             case when a.norm_phone is not null and o.norm_phone = a.norm_phone then 'phone' end,
             case when a.norm_address is not null and o.norm_address = a.norm_address then 'address' end,
             case when (a.email_domain is not null and (o.email_domain = a.email_domain or o.norm_domain = a.email_domain))
                    or (a.norm_domain is not null and o.email_domain = a.norm_domain) then 'email_domain' end
           ], null) m
      from public.signup_applications o
     where o.id <> a.id and o.status = any (public.zella_signup_open_states())
       and (o.norm_name = a.norm_name or o.norm_domain = a.norm_domain or o.norm_phone = a.norm_phone
            or o.norm_address = a.norm_address or o.email_domain = a.email_domain or o.norm_domain = a.email_domain
            or o.email_domain = a.norm_domain)
  )
  select coalesce(jsonb_agg(x order by x ->> 'kind', x ->> 'id'), '[]'::jsonb) into v_matches from (
    select jsonb_build_object('kind', 'business', 'id', id, 'live', live, 'matched', to_jsonb(m),
             'level', case when (m @> array['website', 'phone'] or m @> array['phone', 'address']) and live then 'strong'
                           when m = array['name'] then 'low' else 'medium' end) x from biz where cardinality(m) > 0
    union all
    select jsonb_build_object('kind', 'application', 'id', id, 'business_id', business_id, 'live', false, 'matched', to_jsonb(m),
             'level', case when m = array['name'] then 'low' else 'medium' end) from app where cardinality(m) > 0) s;
  v_strong := exists (select 1 from jsonb_array_elements(v_matches) e where e ->> 'level' = 'strong');
  -- the account's roles elsewhere, for the reviewer: "Already owns ..." or "Staff at ..."
  select coalesce(jsonb_agg(m.business_id order by m.business_id) filter (where m.role = 'owner'), '[]'::jsonb),
         coalesce(jsonb_agg(m.business_id order by m.business_id) filter (where m.role <> 'owner'), '[]'::jsonb)
    into v_owner, v_staff
    from public.business_members m where m.user_id = a.user_id and m.status = 'active' and m.business_id is distinct from a.business_id;
  update public.signup_applications set risk_flags = jsonb_build_object('matches', v_matches, 'strong', v_strong,
           'existing_owner_of', v_owner, 'staff_at', v_staff, 'checked_at', now())
           || case when risk_flags ? 'free_email' then jsonb_build_object('free_email', risk_flags -> 'free_email') else '{}'::jsonb end
   where id = a.id;
  -- the other open applications that match get this one too (both are flagged against each other)
  for r in select (e ->> 'id')::uuid as id, e -> 'matched' as m from jsonb_array_elements(v_matches) e where e ->> 'kind' = 'application' loop
    update public.signup_applications
       set risk_flags = jsonb_set(risk_flags, '{matches}',
             coalesce((select jsonb_agg(x) from jsonb_array_elements(coalesce(risk_flags -> 'matches', '[]'::jsonb)) x where x ->> 'id' <> a.id::text), '[]'::jsonb)
             || jsonb_build_array(jsonb_build_object('kind', 'application', 'id', a.id, 'business_id', a.business_id, 'live', false,
                  'matched', r.m, 'level', case when r.m = '["name"]'::jsonb then 'low' else 'medium' end)), true)
     where id = r.id;   -- an application busy in another step is waited for, never skipped (its steps take no value locks)
  end loop;
  return v_matches;
end $$;

-- a self signed up business is never made active or live before its application is approved
create or replace function public.zella_signup_live_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.origin = 'self_signup' and (new.is_active or new.onboarding_status in ('ready', 'active'))
     and not exists (select 1 from public.signup_applications s where s.business_id = new.id and s.status in ('approved', 'live')) then
    raise exception 'SIGNUP_NOT_APPROVED';
  end if;
  return new;
end $$;
drop trigger if exists zella_signup_live_guard_trg on public.businesses;
create trigger zella_signup_live_guard_trg before insert or update of is_active, onboarding_status, origin on public.businesses
  for each row execute function public.zella_signup_live_guard();

-- 5. the email check for the Account step (server only: the edge function checks the bot-check token first)
create or replace function public.zella_signup_email_exists(p_email text, p_ip text) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_email text := lower(btrim(coalesce(p_email, ''))); v_hash text; v_found boolean;
begin
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email) > 254 then raise exception 'BAD_EMAIL'; end if;
  if nullif(btrim(coalesce(p_ip, '')), '') is null then raise exception 'IP_REQUIRED'; end if;
  v_hash := encode(sha256(convert_to(v_email, 'UTF8')), 'hex');
  if not public.zella_rate_limit('signup:email:ip:' || btrim(p_ip), 10, 60)
     or not public.zella_rate_limit('signup:email:ipd:' || btrim(p_ip), 50, 86400)
     or not public.zella_rate_limit('signup:email:e:' || v_hash, 20, 86400) then
    raise exception 'RATE_LIMITED';
  end if;
  v_found := exists (select 1 from auth.users u where u.email = v_email);   -- Supabase Auth keeps emails in lower case
  insert into public.audit_logs (action, entity_type, new_data)
  values ('signup.email_check', 'signup_email', jsonb_build_object('email_sha256', v_hash, 'exists', v_found));
  return v_found;
end $$;

-- 6. the applicant functions
create or replace function public.zella_signup_start() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_uid uuid := auth.uid(); v_email text;
begin
  a := public.zella_signup_gate('start', 0);
  if a.id is not null then
    return jsonb_build_object('application_id', a.id, 'status', a.status, 'existing', true);
  end if;
  if exists (select 1 from public.platform_admins p where p.user_id = v_uid and p.is_active) then
    raise exception 'ADMIN_ACCOUNT';   -- a Zella Voice admin account doesn't sign a business up
  end if;
  if not public.zella_rate_limit('signup:start:' || v_uid, 5, 86400) then raise exception 'RATE_LIMITED'; end if;
  select lower(email) into v_email from auth.users where id = v_uid;
  insert into public.signup_applications (user_id, email_domain, risk_flags)
  values (v_uid,
          case when split_part(v_email, '@', 2) not in ('gmail.com', 'googlemail.com', 'yahoo.com', 'outlook.com', 'hotmail.com',
                 'live.com', 'msn.com', 'icloud.com', 'me.com', 'mac.com', 'aol.com', 'proton.me', 'protonmail.com', 'gmx.com',
                 'mail.com', 'yandex.com', 'zoho.com', 'ymail.com')
               then nullif(split_part(v_email, '@', 2), '') end,
          jsonb_build_object('free_email', split_part(v_email, '@', 2) in ('gmail.com', 'googlemail.com', 'yahoo.com', 'outlook.com',
                 'hotmail.com', 'live.com', 'msn.com', 'icloud.com', 'me.com', 'mac.com', 'aol.com', 'proton.me', 'protonmail.com',
                 'gmx.com', 'mail.com', 'yandex.com', 'zoho.com', 'ymail.com')))
  returning * into a;
  perform public.zella_signup_audit(a, 'start', jsonb_build_object('another_business',
    exists (select 1 from public.business_members m where m.user_id = v_uid and m.status = 'active')));
  return jsonb_build_object('application_id', a.id, 'status', a.status, 'existing', false);
end $$;

create or replace function public.zella_signup_consent(p_kind text, p_version text, p_hash text, p_accept boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_doc jsonb; v_text text; v_version text; v_hash text; v_entry jsonb;
begin
  a := public.zella_signup_gate('consent', 1);
  if p_kind not in ('terms', 'privacy', 'calls', 'marketing') then raise exception 'BAD_KIND'; end if;
  if p_kind = 'marketing' then
    v_entry := jsonb_build_object('on', coalesce(p_accept, false), 'at', now());
  else
    if not coalesce(p_accept, false) then raise exception 'CONSENT_REQUIRED'; end if;
    if p_kind = 'calls' then
      select value ->> 'version', value ->> 'text' into v_version, v_text from public.platform_settings where key = 'signup_calls_consent';
      v_doc := null;
    else
      v_doc := public.zella_legal_current(p_kind);
      v_version := v_doc ->> 'version'; v_text := v_doc ->> 'body';
    end if;
    if v_text is null then raise exception 'CONSENT_TEXT_MISSING'; end if;
    v_hash := encode(sha256(convert_to(v_text, 'UTF8')), 'hex');
    if p_version is distinct from v_version or lower(coalesce(p_hash, '')) <> v_hash then
      raise exception 'CONSENT_CHANGED';   -- the text on screen isn't the current one: reload it
    end if;
    v_entry := jsonb_build_object('version', v_version, 'sha256', v_hash, 'document_id', v_doc ->> 'id',
                                  'draft', coalesce((v_doc ->> 'draft')::boolean, p_kind = 'calls'), 'at', now());
  end if;
  update public.signup_applications set consents = consents || jsonb_build_object(p_kind, v_entry),
         status = case when status = 'started' and (consents || jsonb_build_object(p_kind, v_entry)) ?& array['terms', 'privacy', 'calls']
                       then 'consented' else status end,
         updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'consent', jsonb_build_object('kind', p_kind, 'entry', v_entry));
  return jsonb_build_object('status', a.status, 'consents', a.consents);
end $$;

create or replace function public.zella_signup_business_save(p jsonb, p_key uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_industry uuid; v_state text; v_regulated boolean; v_res jsonb; v_biz uuid;
  v_fields jsonb; v_lock text;
begin
  -- duplicates: one lock per normalised value (never a global one), taken in a fixed order BEFORE this applicant's own
  -- row is locked. Two applicants saving the same details are checked one after the other and both flagged, and an
  -- applicant may then update the other's row without a deadlock. A website and an email domain share one key, so a
  -- match across the two kinds is serialised too.
  for v_lock in select distinct x from unnest(array[
         'n:' || public.zella_signup_norm_name(p ->> 'name'),
         'd:' || public.zella_signup_norm_domain(p ->> 'website'),
         'p:' || public.zella_signup_norm_phone(p ->> 'phone'),
         'a:' || public.zella_signup_norm_address(p ->> 'address_line_1', p ->> 'city', p ->> 'state', p ->> 'postal_code'),
         'd:' || (select s.email_domain from public.signup_applications s
                   where s.user_id = auth.uid() and s.status = any (public.zella_signup_open_states()) limit 1)]) x
       where x is not null order by x loop
    perform pg_advisory_xact_lock(hashtextextended('zella_signup_match:' || v_lock, 0));
  end loop;
  a := public.zella_signup_gate('business', 2);
  if p_key is null then raise exception 'KEY_REQUIRED'; end if;
  if p is null or jsonb_typeof(p) <> 'object' or pg_column_size(p) > 8192 then raise exception 'TOO_LARGE'; end if;
  if length(btrim(coalesce(p ->> 'name', ''))) not between 2 and 120 then raise exception 'NAME_REQUIRED'; end if;
  if coalesce(p ->> 'locations', 'one') not in ('one', 'several') then raise exception 'BAD_LOCATIONS'; end if;
  v_industry := nullif(p ->> 'industry_id', '')::uuid;
  select i.launch_state, i.regulated into v_state, v_regulated from public.industries i where i.id = v_industry and i.is_active;
  if not found then raise exception 'INDUSTRY_NOT_FOUND'; end if;
  if v_regulated or v_state is distinct from 'launched' then raise exception 'INDUSTRY_NEEDS_TEAM'; end if;   -- BIZ-8
  if coalesce(p ->> 'timezone', '') <> '' and not exists (select 1 from pg_timezone_names where name = p ->> 'timezone') then
    raise exception 'BAD_TIMEZONE';
  end if;
  -- the first save creates the business with the key (a retry with the same key finds it); a later save edits it
  v_fields := jsonb_build_object('name', btrim(p ->> 'name'), 'industry_id', v_industry,
    'website', nullif(btrim(coalesce(p ->> 'website', '')), ''), 'phone', nullif(btrim(coalesce(p ->> 'phone', '')), ''),
    'address_line_1', nullif(btrim(coalesce(p ->> 'address_line_1', '')), ''), 'address_line_2', nullif(btrim(coalesce(p ->> 'address_line_2', '')), ''),
    'city', nullif(btrim(coalesce(p ->> 'city', '')), ''), 'state', nullif(btrim(coalesce(p ->> 'state', '')), ''),
    'postal_code', nullif(btrim(coalesce(p ->> 'postal_code', '')), ''), 'country', 'US',
    'timezone', coalesce(nullif(p ->> 'timezone', ''), 'America/New_York'));
  if a.business_id is null then
    v_res := public.zella_create_business_draft(v_fields, p_key);
    v_biz := (v_res ->> 'business_id')::uuid;
    -- this application has no business yet, so a business already made with this key belongs to someone else (a team
    -- draft or another application): never attach it or turn it into a self sign-up
    if coalesce((v_res ->> 'existing')::boolean, false)
       or exists (select 1 from public.signup_applications s where s.business_id = v_biz and s.id <> a.id) then
      raise exception 'KEY_USED';
    end if;
    update public.businesses set origin = 'self_signup' where id = v_biz;
  else
    v_biz := a.business_id;
    update public.businesses set name = v_fields ->> 'name', industry_id = v_industry, website = v_fields ->> 'website',
           phone = v_fields ->> 'phone', address_line_1 = v_fields ->> 'address_line_1', address_line_2 = v_fields ->> 'address_line_2',
           city = v_fields ->> 'city', state = v_fields ->> 'state', postal_code = v_fields ->> 'postal_code',
           timezone = v_fields ->> 'timezone', updated_at = now()
     where id = v_biz and origin = 'self_signup';
  end if;
  update public.signup_applications set business_id = v_biz, business_key = coalesce(business_key, p_key),
         draft = jsonb_set(draft, '{locations}', to_jsonb(coalesce(p ->> 'locations', 'one')), true),
         norm_name = public.zella_signup_norm_name(v_fields ->> 'name'),
         norm_domain = public.zella_signup_norm_domain(v_fields ->> 'website'),
         norm_phone = public.zella_signup_norm_phone(v_fields ->> 'phone'),
         norm_address = public.zella_signup_norm_address(v_fields ->> 'address_line_1', v_fields ->> 'city', v_fields ->> 'state', v_fields ->> 'postal_code'),
         status = case when public.zella_signup_rank(status) < 3 then 'business_saved' else status end,
         review = case when review is not null then review || '{"stale": true}'::jsonb end,
         updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_flag(a.id);
  perform public.zella_signup_audit(a, 'business', jsonb_build_object('business_id', v_biz));
  return jsonb_build_object('business_id', v_biz, 'status', a.status, 'existing', false);
end $$;

create or replace function public.zella_signup_teach_save(p_section text, p_content jsonb, p_confirmed boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_hash text; v_teach jsonb; v_all boolean;
  sections constant text[] := array['services', 'hours', 'service_area', 'questions', 'emergencies', 'transfers', 'never_say'];
begin
  a := public.zella_signup_gate('teach', 3);
  if p_section is null or not (p_section = any (sections)) then raise exception 'BAD_SECTION'; end if;
  if p_content is null or pg_column_size(p_content) > 32768 then raise exception 'TOO_LARGE'; end if;
  if p_section = 'services' and coalesce(p_confirmed, false)
     and coalesce(jsonb_array_length(case when jsonb_typeof(p_content -> 'items') = 'array' then p_content -> 'items' end), 0) = 0 then
    raise exception 'SERVICES_REQUIRED';
  end if;
  v_hash := md5(p_content::text);
  v_teach := coalesce(a.draft -> 'teach', '{}'::jsonb) || jsonb_build_object(p_section,
               jsonb_build_object('content', p_content, 'hash', v_hash, 'confirmed', coalesce(p_confirmed, false), 'at', now()));
  v_all := (select bool_and(coalesce((v_teach -> s ->> 'confirmed')::boolean, false)) from unnest(sections) s);
  update public.signup_applications set draft = jsonb_set(draft, '{teach}', v_teach, true),
         status = case when v_all and public.zella_signup_rank(status) < 4 then 'teach_saved' else status end,
         review = case when review is not null then review || '{"stale": true}'::jsonb end,
         updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'teach', jsonb_build_object('section', p_section, 'hash', v_hash, 'confirmed', coalesce(p_confirmed, false)));
  return jsonb_build_object('status', a.status, 'section', p_section, 'hash', v_hash, 'all_confirmed', v_all);
end $$;

-- the voice step: the approved voice, the languages, and the receptionist's name (1 to 40 characters) and greeting (up
-- to 300), kept in the application's draft until approval
create or replace function public.zella_signup_voice_save(p_voice_id text, p_languages text[], p_name text, p_greeting text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_choice jsonb; v_langs text[]; v_name text := btrim(coalesce(p_name, ''));
  v_greeting text := nullif(btrim(coalesce(p_greeting, '')), '');
begin
  a := public.zella_signup_gate('voice', 4);
  if length(v_name) not between 1 and 40 then raise exception 'RECEPTIONIST_NAME_REQUIRED'; end if;
  if length(coalesce(v_greeting, '')) > 300 then raise exception 'GREETING_TOO_LONG'; end if;
  select c into v_choice from jsonb_array_elements(public.zella_voice_choices()) c where c ->> 'id' = p_voice_id limit 1;
  if v_choice is null then raise exception 'VOICE_NOT_APPROVED'; end if;
  v_langs := coalesce(p_languages, array['en']);
  if cardinality(v_langs) not between 1 and 2 or not (v_langs <@ array['en', 'es']) then raise exception 'BAD_LANGUAGES'; end if;
  update public.signup_applications set draft = jsonb_set(draft, '{voice}', jsonb_build_object('voice_id', p_voice_id,
           'provider', v_choice ->> 'provider', 'name', v_choice ->> 'name', 'languages', to_jsonb(v_langs),
           'receptionist_name', v_name, 'greeting', v_greeting, 'at', now()), true),
         status = case when public.zella_signup_rank(status) < 5 then 'receptionist_saved' else status end,
         review = case when review is not null then review || '{"stale": true}'::jsonb end,
         updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'voice', jsonb_build_object('voice_id', p_voice_id, 'languages', to_jsonb(v_langs),
    'receptionist_name', v_name, 'greeting', v_greeting));
  return jsonb_build_object('status', a.status);
end $$;

create or replace function public.zella_signup_plan_choose(p_tier text, p_interval text, p_addons text[]) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_version text; v_code text; v_addons text[] := coalesce(p_addons, '{}'); v_bad text;
begin
  a := public.zella_signup_gate('plan', 5);
  if p_tier not in ('core', 'nova', 'apex') then raise exception 'PLAN_NOT_OFFERED'; end if;   -- Custom and Enterprise: talk to Zella Voice
  if p_interval not in ('monthly', 'yearly') then raise exception 'BAD_INTERVAL'; end if;
  if cardinality(v_addons) > 20 then raise exception 'TOO_LARGE'; end if;
  select version into v_version from public.pricing_catalog_versions where is_current;
  select plan_code into v_code from public.pricing_plans where catalog_version = v_version and tier = p_tier and not priced_per_business;
  if v_code is null then raise exception 'PLAN_NOT_OFFERED'; end if;
  select string_agg(x, ', ') into v_bad from unnest(v_addons) x
   where not exists (select 1 from public.pricing_addon_plans ap join public.pricing_addons ad
                       on ad.catalog_version = ap.catalog_version and ad.addon_code = ap.addon_code
                      where ap.catalog_version = v_version and ap.plan_code = v_code and ap.addon_code = x
                        and ap.availability = 'price' and ad.kind in ('service', 'automation'));
  if v_bad is not null then raise exception 'ADDON_NOT_OFFERED: %', v_bad; end if;
  update public.signup_applications set draft = jsonb_set(draft, '{plan}', jsonb_build_object('catalog_version', v_version,
           'tier', p_tier, 'plan_code', v_code, 'interval', p_interval,
           'addons', (select coalesce(jsonb_agg(distinct x order by x), '[]'::jsonb) from unnest(v_addons) x), 'at', now()), true),
         status = case when public.zella_signup_rank(status) < 6 then 'plan_chosen' else status end,
         review = case when review is not null then review || '{"stale": true}'::jsonb end,
         updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'plan', a.draft -> 'plan');
  return jsonb_build_object('status', a.status, 'plan', a.draft -> 'plan');
end $$;

-- review: the screen sends the hash of each section it showed; they must be the current ones
create or replace function public.zella_signup_review_confirm(p_hashes jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_now jsonb;
begin
  a := public.zella_signup_gate('review', 6);
  v_now := (public.zella_signup_status() -> 'hashes');
  if p_hashes is null or p_hashes is distinct from v_now then raise exception 'REVIEW_CHANGED'; end if;
  update public.signup_applications set review = jsonb_build_object('hashes', v_now, 'at', now(), 'stale', false),
         status = case when public.zella_signup_rank(status) < 7 then 'reviewed' else status end, updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'review', jsonb_build_object('hashes', v_now));
  return jsonb_build_object('status', a.status);
end $$;

-- the applicant's own view: one indexed read, no writes, no limits (so the screen can always show where it is)
create or replace function public.zella_signup_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; v_on boolean; b record; v_next text;
begin
  v_on := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false);
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into a from public.signup_applications
   where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then
    return jsonb_build_object('available', v_on, 'application', null, 'next', case when v_on then 'start' end,
      'has_business', exists (select 1 from public.business_members m where m.user_id = auth.uid() and m.status = 'active'));
  end if;
  select name, industry_id, website, phone, address_line_1, address_line_2, city, state, postal_code, timezone
    into b from public.businesses where id = a.business_id;
  v_next := case a.status when 'started' then 'consent' when 'consented' then 'business' when 'business_saved' then 'teach'
                          when 'teach_saved' then 'voice' when 'receptionist_saved' then 'plan' when 'plan_chosen' then 'review'
                          when 'reviewed' then 'payment' else 'wait' end;
  return jsonb_build_object('available', v_on, 'application', jsonb_build_object(
      'id', a.id, 'status', a.status, 'started_at', a.started_at, 'updated_at', a.updated_at,
      'consents', a.consents, 'business', case when a.business_id is not null then to_jsonb(b) end,
      'locations', coalesce(a.draft ->> 'locations', 'one'),
      'teach', coalesce(a.draft -> 'teach', '{}'::jsonb), 'voice', a.draft -> 'voice', 'plan', a.draft -> 'plan',
      'review_stale', coalesce((a.review ->> 'stale')::boolean, a.review is null)),
    'next', v_next,
    'hashes', jsonb_build_object(
      'business', case when a.business_id is not null then md5(to_jsonb(b)::text) end,
      'teach', md5(coalesce(a.draft -> 'teach', '{}'::jsonb)::text),
      'voice', md5(coalesce(a.draft -> 'voice', 'null'::jsonb)::text),
      'plan', md5(coalesce(a.draft -> 'plan', 'null'::jsonb)::text)));
end $$;

-- grants: the applicant functions for signed in users only; everything else server only
do $$
declare f text;
begin
  foreach f in array array['zella_signup_norm_name(text)', 'zella_signup_norm_domain(text)', 'zella_signup_norm_phone(text)',
      'zella_signup_norm_address(text,text,text,text)', 'zella_signup_rank(text)', 'zella_signup_open_states()',
      'zella_signup_gate(text,integer)', 'zella_signup_audit(public.signup_applications,text,jsonb)', 'zella_signup_flag(uuid)',
      'zella_signup_live_guard()', 'zella_signup_email_exists(text,text)', 'zella_signup_start()',
      'zella_signup_consent(text,text,text,boolean)', 'zella_signup_business_save(jsonb,uuid)',
      'zella_signup_teach_save(text,jsonb,boolean)', 'zella_signup_voice_save(text,text[],text,text)',
      'zella_signup_plan_choose(text,text,text[])', 'zella_signup_review_confirm(jsonb)', 'zella_signup_status()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_signup_start()', 'zella_signup_consent(text,text,text,boolean)',
      'zella_signup_business_save(jsonb,uuid)', 'zella_signup_teach_save(text,jsonb,boolean)',
      'zella_signup_voice_save(text,text[],text,text)', 'zella_signup_plan_choose(text,text,text[])',
      'zella_signup_review_confirm(jsonb)', 'zella_signup_status()'] loop
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- after: every function is this file's version (a concurrent change can't slip in)
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_norm_name(text)": "df9659912fd6de652651b6791a67da04",
    "public.zella_signup_norm_domain(text)": "aebebe53c9fed78d4a2cc22627c39d23",
    "public.zella_signup_norm_phone(text)": "6a2f6d852c04733c047405e848924fd0",
    "public.zella_signup_norm_address(text,text,text,text)": "206d27eaa1212221ea745a6b16518aac",
    "public.zella_signup_rank(text)": "b8a9b676927030c162fba29ca31da682",
    "public.zella_signup_open_states()": "fd515162289a5897f85adb0e14a5265c",
    "public.zella_signup_gate(text,integer)": "2c8d42ada78cc2955a78d48db2d6c756",
    "public.zella_signup_audit(public.signup_applications,text,jsonb)": "b88cca3cf52407a24a4cd988c8f4e366",
    "public.zella_signup_flag(uuid)": "9bbe0b0004cfe52a0a6b58ad6485a831",
    "public.zella_signup_live_guard()": "e0146efc737b29e225f9abaa14b43cc7",
    "public.zella_signup_email_exists(text,text)": "736527f4b4c8d6b316584342d785da0a",
    "public.zella_signup_start()": "5158a111368bf8dffe3ba638b5c599d8",
    "public.zella_signup_consent(text,text,text,boolean)": "7a86794922875e7e7a19d1962c47437d",
    "public.zella_signup_business_save(jsonb,uuid)": "cbbddf72dcde05bf79f22dd45ce6609e",
    "public.zella_signup_teach_save(text,jsonb,boolean)": "3bf3d8a3c05be21d440c00110078afa6",
    "public.zella_signup_voice_save(text,text[],text,text)": "c6f7c2d479fbe5ce720bf499179a7189",
    "public.zella_signup_plan_choose(text,text,text[])": "432a42c68ba0676d3e139c5fe61a63ac",
    "public.zella_signup_review_confirm(jsonb)": "5321891c395d0150f075b8ed20681b43",
    "public.zella_signup_status()": "316f2e3dce9483c177239bc5c5e8ef9a"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after the apply', f.sig;
    end if;
  end loop;
end $$;
commit;
