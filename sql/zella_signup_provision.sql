-- Zella Voice: self sign-up step 6, the setting up of a business after approval (ARCHITECTURE §10.21.6, D-336, D-351;
-- REQ-LC-03 "built on the same server functions", REQ-LC-14, BIZ-9, NN-3, ARC-4, TEN-2). Built, not applied.
-- Purpose: the runner over signup_provision_jobs (made by approval, sql/zella_signup_approval.sql, and started by
-- zella_signup_provision_start, sql/zella_signup_hold.sql). The capture (step "payment") is already done by the hold
-- file; this file runs every later step, in order, each idempotent and resumable:
--   draft          the approved answers become the business through Create Business's own database saves, called with
--                  the same inputs the setup wizard's server sends (zella_setup_save_business, _owner, _receptionist,
--                  _operations, _integrations; owner-provision-business builds those inputs, this file builds them from
--                  the sign-up's answers in zella_signup_setup_inputs). Nothing is copied: the saves decide.
--   number         a new number or "keep my number": done once the business has its main number. Behind
--                  number_orders_enabled (off: "Waiting for number buying to be turned on", NN-3). On, the signup's
--                  approval is the number's approval (owner, 22 Dec 2026, D-351, replacing the second person of AP4 for
--                  this one case): the number worker finds a number in the chosen area code and calls
--                  zella_signup_number_order, which asks for it through zella_number_order_request and approves it as the
--                  person who approved the signup, once (one key per job), audited. Never bought here: the existing
--                  number worker places the approved order.
--   receptionist   behind dedicated_receptionist_live: asks the existing receptionist sync for the business's own
--                  receptionist (zella_assistant_mark_wanted); the voice provider is reached only by the sync worker.
--   number_link    done when the number and the receptionist are both connected (the sync links them).
--   texting        10DLC registration: not part of provisioning, a "Finish setting up" card after approval (hook only).
--   automations    on from the start (owner, 22 Dec 2026, D-351): the draft step saves the industry's default
--                  automations through Create Business's own save (zella_setup_save_automations), with the rows the setup
--                  wizard sends (zella_signup_automation_inputs; the plan decides which may be on, as the wizard's step
--                  does). Sending still waits for its own switches; the "Finish setting up" card lets the business review.
--   welcome_email  A1 was recorded by the capture; sent only while email_live is on.
--   go_live_checks waits for the steps above, then a person runs the existing go live checks (REQ-LC-14). The business
--                  is never made live here and never calls, texts or emails a customer (BIZ-9).
-- Failures: a step that raises is tried again after 1, 5 and 15 minutes; the third failure marks it failed and raises one
-- urgent alert for the owners (signup_provision_failed, one per job and step). Retry (zella_admin_signup_provision_retry,
-- businesses.manage, audited) puts it back. The runner (zella_signup_provision_sweep, every minute) takes due jobs with
-- FOR UPDATE SKIP LOCKED, so two workers never run one job. The saves need an actor (zella_setup_save_authorize): the
-- person who approved, or for an automatic approval the owner who switched signup_auto_approve_live on (D-351).
-- The hours (owner, 22 Dec 2026, D-351): the signup's hours card is Create Business's day by day picker, so the draft
-- step saves real opening times through the same hours save; zella_signup_teach_save (replaced) confirms the card only
-- with real times (HOURS_INVALID). The owner's seat (owner, 22 Dec 2026, D-351): the applicant's own account becomes the
-- business's active owner at approval (zella_signup_owner_seat), with no invitation email; only the same signed in,
-- email verified person who sent the signup, once.
-- Adds: signup_provision_jobs.next_run_at, .alerted_steps and .system_xact; zella_signup_week_problem(jsonb),
-- zella_signup_automation_inputs(uuid), zella_signup_owner_seat(public.signup_provision_jobs),
-- zella_signup_number_order(uuid,text,text,text); zella_signup_setup_inputs(uuid),
-- zella_signup_provision_actor(public.signup_provision_jobs), zella_signup_provision_set(uuid,text,jsonb),
-- zella_signup_provision_draft(public.signup_provision_jobs), zella_signup_provision_tick(uuid),
-- zella_signup_provision_sweep(integer), zella_signup_provision_words(text,text,text), zella_admin_signup_provision(uuid),
-- zella_admin_signup_provision_retry(uuid,text); the table number_order_attempts and its functions (7e); the cron job zella_signup_provision_sweep. Replaces
-- zella_signup_teach_save(text,jsonb,boolean) (production's version, from sql/zella_signup_hold.sql, archived first).
-- Version guard (DB-3): every function of this file absent or exactly this file's, the saves it calls present (checked
-- read only against production on 22 Dec 2026), else VERSION_MISMATCH and nothing changes. Read committed only, under
-- the zella_schema_change lock. Safe to run twice. Verify: tests/signup_provision/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_signup_provision_rollback.sql. Needs the owner's approval before production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_setup_inputs(uuid)": "27cbaf40562ef9a878c00709dc55e391",
    "public.zella_signup_provision_actor(public.signup_provision_jobs)": "f7047096d65f8694c3cd64109873c33c",
    "public.zella_signup_provision_set(uuid,text,jsonb)": "a0a42533c7bd4e00530d1e54b0de6b08",
    "public.zella_signup_provision_draft(public.signup_provision_jobs)": "4856fb1e601595727156a4f9f555c5f3",
    "public.zella_signup_provision_words(text,text,text)": "3381c5724508ac13409280a01ba885b8",
    "public.zella_signup_provision_tick(uuid)": "798b0cbe1dbefca2632136a747d61ca6",
    "public.zella_signup_provision_sweep(integer)": "d36c18cce613b412bf67473880a6b4f6",
    "public.zella_admin_signup_provision(uuid)": "bbb7b5082cb01a63273da66f6894e422",
    "public.zella_admin_signup_provision_retry(uuid,text)": "93d88b369c5b248cff18d99d0abb1193",
    "public.zella_signup_week_problem(jsonb)": "d6f91a323515c6e9e5ceca3886501d69",
    "public.zella_signup_automation_inputs(uuid)": "fa116695e53b09a015ac731d9f11735e",
    "public.zella_signup_owner_seat(public.signup_provision_jobs)": "6977260d47fd98f7d96b217a1eeaf62f",
    "public.zella_signup_number_order(uuid,text,text,text)": "46603ee4ff12c6a85d3046c46d0eefcd",
    "public.zella_signup_provision_context(public.signup_provision_jobs)": "cbd7b8d8edbe2fd644cc768019663d6e",
    "public.zella_audit_system_actor_trg()": "5dfb974104ae830089a44ff3f4198762",
    "public.zella_signup_number_key(public.signup_provision_jobs)": "cb7254eae4969e3621a0fce4adcd0c83",
    "public.zella_signup_area_code(public.signup_applications)": "05965bc36329e9b868f78c903bd15734",
    "public.zella_signup_number_claim(integer)": "7963b0287f2816cc39d7b60a4603b933",
    "public.zella_signup_number_search_of(uuid,uuid)": "871da5d90fc511ac9c9bea6791a9b254",
    "public.zella_signup_number_found(uuid,uuid,text,text,text)": "922f411a31678395d348e2bbc1d34d5f",
    "public.zella_signup_number_none(uuid,uuid,jsonb)": "999c2443ad9ea1a80706418b87fddbfb",
    "public.zella_signup_number_error(uuid,uuid,text)": "3f4a43cd03b090e750b5b198ddb789bb",
    "public.zella_signup_number_place_claim(integer)": "64d3ad9f60eba063cc8b596892e3abb0",
    "public.zella_signup_number_place_finish(uuid,uuid,text,text,text,text,text)": "061977cbd07aa03ea9975aa02ca05b16",
    "public.zella_signup_number_worker_check(text)": "7bc75f865aeb65814e46579c0f24a752",
    "public.zella_number_order_check_alert(uuid,text)": "85fe15ef0f7432f5ca910e9678a42acd",
    "public.zella_number_order_attempt_start(uuid)": "1bce624c527576e5312898828236b128",
    "public.zella_number_order_attempt_unresolved(uuid,text,text)": "ef65fc9f8a0bf2d19e9037dc0a5cd84d",
    "public.zella_number_order_check_claim(integer)": "f444403b85beab2d04b013da2efef231",
    "public.zella_number_order_check_result(uuid,uuid,text,text,text)": "b9f6b139cec0d7857c129a62f7e0cc65",
    "public.zella_number_order_settle(uuid,text,text,text,text,text)": "8f530674759b0b1015b54be1477eeb41",
    "public.zella_number_order_watch()": "14fe33aa957e638c863f6302e467b60c",
    "public.zella_dispatch_signup_number()": "1330f5cd163a5a64cd089891aae7f843"
  }';
  -- replaced: production's version (sql/zella_signup_hold.sql, read only on 22 Dec 2026) and this file's
  replaced constant jsonb := '{
    "public.zella_signup_teach_save(text,jsonb,boolean)": ["8122306fe4de648ce172893902980554", "41a038df306de44d990f650bf120cc4e"],
    "public.zella_number_orders_list(uuid,integer,uuid)": ["7ad690bfbdf14f324c7ab877f1d4e060", "f6aeac4f964861248a3c2eaf34865a47"]
  }';
begin
  -- what this file builds on: the sign-up chain, Create Business's saves and the number orders (production, read only,
  -- 22 Dec 2026)
  if to_regclass('public.signup_provision_jobs') is null or to_regclass('public.signup_applications') is null
     or to_regprocedure('public.zella_signup_provision_start(public.signup_applications,text,uuid)') is null
     or to_regprocedure('public.zella_signup_job_step(uuid,text,text)') is null
     or to_regprocedure('public.zella_setup_save_business(uuid,uuid,jsonb,uuid,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_owner(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_receptionist(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_integrations(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_automations(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_plan_includes_pack(uuid,text)') is null
     or to_regprocedure('public.zella_automation_pack(uuid,text,text)') is null
     or to_regprocedure('public.zella_industry_key_for(uuid)') is null
     or to_regprocedure('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text)') is null
     or to_regprocedure('public.zella_number_order_fits(uuid,uuid)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_assistant_mark_wanted(uuid)') is null
     or to_regprocedure('public.zella_business_has_main_number(uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_admin_can(text)') is null
     or to_regprocedure('public.zella_number_order_claim(uuid,uuid)') is null
     or to_regprocedure('public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)') is null
     or to_regprocedure('public.zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text)') is null
     or to_regprocedure('public.zella_number_orders_list(uuid,integer,uuid)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regclass('public.audit_logs') is null
     or to_regclass('public.live_switch_requests') is null or to_regclass('public.industry_automation_presets') is null
     or to_regclass('public.number_orders') is null or to_regclass('public.business_invitations') is null then
    raise exception 'VERSION_MISMATCH: the sign-up chain, the setup saves or the number orders this file builds on are missing';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(to_regprocedure(f.key))) <> f.value then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s (md5 %)', f.key, md5(pg_get_functiondef(to_regprocedure(f.key)));
    end if;
  end loop;
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is null or not (f.value ? md5(pg_get_functiondef(to_regprocedure(f.key)))) then
      raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(to_regprocedure(f.key))) end;
    end if;
    -- at this file's version with no original kept: nothing to restore later, so refuse rather than lose it
    if md5(pg_get_functiondef(to_regprocedure(f.key))) = f.value ->> 1 and not exists (select 1 from public.zella_function_archive z
         where z.migration = 'zella_signup_provision' and z.signature = f.key and z.definition_md5 = f.value ->> 0) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', f.key;
    end if;
  end loop;
end $$;

-- 0. the replaced function, kept as it was (only the version this file was written against)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_signup_provision', s.sig, pg_get_functiondef(s.sig::regprocedure), md5(pg_get_functiondef(s.sig::regprocedure))
  from (values ('public.zella_signup_teach_save(text,jsonb,boolean)', '8122306fe4de648ce172893902980554'),
               ('public.zella_number_orders_list(uuid,integer,uuid)', '7ad690bfbdf14f324c7ab877f1d4e060')) s(sig, want)
 where md5(pg_get_functiondef(s.sig::regprocedure)) = s.want
on conflict (migration, signature) do nothing;

-- 1. the job's runner columns (expand only)
alter table public.signup_provision_jobs add column if not exists next_run_at timestamptz not null default now();
alter table public.signup_provision_jobs add column if not exists alerted_steps text[] not null default '{}';
alter table public.signup_provision_jobs add column if not exists system_xact xid8;   -- the transaction running it for an automatic approval (3a)
-- each number purchase sent to Telnyx, by the Numbers page or the number worker (7e): recorded before it is sent, so an
-- answer that never comes back, or a crash, is looked up at Telnyx and never bought twice. Server only.
create table if not exists public.number_order_attempts (
  order_id uuid primary key references public.number_orders(id),
  reference text not null unique,          -- our customer_reference at Telnyx
  e164 text not null,
  sends integer not null default 1 check (sends between 1 and 2),
  first_sent_at timestamptz not null default now(),
  last_sent_at timestamptz not null default now(),
  provider_order_id text,
  checks integer not null default 0,
  absences integer not null default 0,     -- clean checks in a row that found nothing
  failures integer not null default 0,     -- lookups in a row that didn't work
  next_check_at timestamptz not null,
  token uuid,
  lease_until timestamptz,
  last_error text,
  updated_at timestamptz not null default now());
alter table public.number_order_attempts enable row level security;
revoke all on table public.number_order_attempts from public, anon, authenticated;
-- the two step sign in rule every table with row security carries (tests/mfa_policy_gap/guard.sh): nobody signed in can
-- reach this table, and a later grant could not open it without two step sign in either
drop policy if exists zella_mfa_required on public.number_order_attempts;
create policy zella_mfa_required on public.number_order_attempts as restrictive for all to authenticated
  using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
create index if not exists number_order_attempts_due on public.number_order_attempts (next_check_at);
create index if not exists signup_provision_jobs_due on public.signup_provision_jobs (next_run_at) where status in ('waiting', 'running');

-- 1a. what's wrong with a week of opening hours, in words (null when nothing is): Create Business's own checks
-- (owner-provision-business onboarding.ts cleanHours, web/src/wizard/stepSaves.js hoursProblem): each day closed, not
-- set (no times), or up to 3 ranges in HH:MM, each closing after it opens, none overlapping; at least one open day
create or replace function public.zella_signup_week_problem(p_days jsonb) returns text
language plpgsql immutable set search_path = public as $$
declare d text; h jsonb; r jsonb; v_last text; v_open int := 0; n int;
begin
  if jsonb_typeof(p_days) is distinct from 'object' then return 'Enter the opening hours for at least one day.'; end if;
  foreach d in array array['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'] loop
    h := p_days -> d;
    if jsonb_typeof(h) is distinct from 'object' then return 'Every day of the week is needed.'; end if;
    continue when coalesce((h ->> 'closed')::boolean, false);
    continue when coalesce(h ->> 'open', '') = '' and coalesce(h ->> 'close', '') = ''
              and coalesce(jsonb_array_length(case when jsonb_typeof(h -> 'extra') = 'array' then h -> 'extra' end), 0) = 0;
    if h ? 'extra' and jsonb_typeof(h -> 'extra') <> 'array' then return 'The hours of ' || d || ' are not a list.'; end if;
    n := 1 + coalesce(jsonb_array_length(h -> 'extra'), 0);
    if n > 3 then return 'On ' || d || ' there can be at most 3 time ranges.'; end if;
    v_last := '';
    for r in select x from (select jsonb_build_object('open', h -> 'open', 'close', h -> 'close') x, 0 o
                            union all select y, k from jsonb_array_elements(coalesce(h -> 'extra', '[]'::jsonb)) with ordinality e(y, k)) t order by o loop
      if coalesce(r ->> 'open', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(r ->> 'close', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
        return 'Enter both opening and closing times for ' || d || '.';
      end if;
      if r ->> 'close' <= r ->> 'open' then return 'On ' || d || ' the closing time must be after the opening time.'; end if;
      if v_last <> '' and r ->> 'open' < v_last then return 'On ' || d || ' the hours overlap.'; end if;
      v_last := r ->> 'close';
    end loop;
    v_open := v_open + 1;
  end loop;
  if v_open = 0 then return 'Enter the opening hours for at least one day.'; end if;
  return null;
end $$;

-- 1b. Teach Ava's save (replaced: production's version, sql/zella_signup_hold.sql, with one check added): the hours card
-- is confirmed only with real opening times (D-351); everything else is unchanged
create or replace function public.zella_signup_teach_save(p_section text, p_content jsonb, p_confirmed boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_hash text; v_teach jsonb; v_all boolean; v_quick boolean; v_n int;
  sections constant text[] := array['services', 'hours', 'service_area', 'questions', 'emergencies', 'transfers', 'never_say'];
begin
  a := public.zella_signup_gate('teach', 3);
  if p_section is null or not (p_section = any (sections || 'top_questions'::text)) then raise exception 'BAD_SECTION'; end if;
  if p_content is null or pg_column_size(p_content) > 32768 then raise exception 'TOO_LARGE'; end if;
  if p_section = 'services' and coalesce(p_confirmed, false)
     and coalesce(jsonb_array_length(case when jsonb_typeof(p_content -> 'items') = 'array' then p_content -> 'items' end), 0) = 0 then
    raise exception 'SERVICES_REQUIRED';
  end if;
  -- the hours are Create Business's day by day picker (D-351): confirmed only with real opening times
  if p_section = 'hours' and coalesce(p_confirmed, false) and public.zella_signup_week_problem(p_content -> 'days') is not null then
    raise exception 'HOURS_INVALID: %', public.zella_signup_week_problem(p_content -> 'days');
  end if;
  if p_section = 'top_questions' and coalesce(p_confirmed, false) then
    v_n := coalesce(jsonb_array_length(case when jsonb_typeof(p_content -> 'items') = 'array' then p_content -> 'items' end), 0);
    if v_n < 1 or v_n > 3 or exists (select 1 from jsonb_array_elements(p_content -> 'items') x
         where jsonb_typeof(x) <> 'object' or length(btrim(coalesce(x ->> 'question', ''))) not between 3 and 300
            or length(btrim(coalesce(x ->> 'answer', ''))) not between 1 and 1000) then
      raise exception 'TOP_QUESTIONS_REQUIRED';
    end if;
  end if;
  v_hash := md5(p_content::text);
  v_teach := coalesce(a.draft -> 'teach', '{}'::jsonb) || jsonb_build_object(p_section,
               jsonb_build_object('content', p_content, 'hash', v_hash, 'confirmed', coalesce(p_confirmed, false), 'at', now()));
  v_all := (select bool_and(coalesce((v_teach -> s ->> 'confirmed')::boolean, false)) from unnest(sections) s);
  v_quick := coalesce((v_teach #>> '{top_questions,confirmed}')::boolean, false);
  update public.signup_applications set draft = jsonb_set(draft, '{teach}', v_teach, true),
         status = case when v_quick and public.zella_signup_rank(status) < 4 then 'teach_saved' else status end,
         review = case when review is not null then review || '{"stale": true}'::jsonb end,
         updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'teach', jsonb_build_object('section', p_section, 'hash', v_hash, 'confirmed', coalesce(p_confirmed, false)));
  -- after payment the cards are part of the checklist
  if a.status in ('paid', 'held', 'checklist_done') then perform public.zella_signup_checklist_advance(a.id); end if;
  return jsonb_build_object('status', (select status from public.signup_applications where id = a.id), 'section', p_section, 'hash', v_hash,
    'all_confirmed', v_all, 'quick_done', v_quick);
end $$;


-- 2. the sign-up's answers as Create Business's save inputs: exactly what owner-provision-business sends for the setup
-- wizard (index.ts saveBusiness, saveOwner, saveReceptionist, saveIntegrations; onboarding.ts saveOperations), the
-- wizard's own defaults where sign-up asks nothing (web/src/wizard/setupData.js emptySetup). Server only.
create or replace function public.zella_signup_setup_inputs(p_app uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; b public.businesses; u record; t jsonb; v jsonb; v_lang text; v_faqs jsonb; v_area text;
  v_emerg text; v_name text; v_mode text; v_when text; v_days jsonb; v_rows jsonb := '[]'::jsonb; v_kb jsonb := '{}'::jsonb;
  v_day text; v_wd int; h jsonb; v_ranges jsonb;
begin
  select * into a from public.signup_applications where id = p_app;
  if a.id is null or a.business_id is null then raise exception 'NOT_FOUND'; end if;
  select * into b from public.businesses where id = a.business_id;
  select email, raw_user_meta_data m into u from auth.users where id = a.user_id;
  t := coalesce(a.draft -> 'teach', '{}'::jsonb);
  v := coalesce(a.draft -> 'voice', '{}'::jsonb);
  v_lang := case when (v -> 'languages') @> '["en","es"]'::jsonb then 'en-US+es-US'
                 when (v -> 'languages') = '["es"]'::jsonb then 'es-US' else 'en-US' end;
  -- what callers ask: the quick questions first, then the card's, each once
  select coalesce(jsonb_agg(jsonb_build_object('question', q, 'answer', ans) order by o), '[]'::jsonb) into v_faqs from (
    select distinct on (lower(btrim(q))) q, ans, o from (
      select left(btrim(x ->> 'question'), 300) q, left(btrim(x ->> 'answer'), 2000) ans, n o
        from jsonb_array_elements(coalesce(t #> '{top_questions,content,items}', '[]'::jsonb)) with ordinality e(x, n)
      union all
      select left(btrim(x ->> 'q'), 300), left(btrim(x ->> 'a'), 2000), 1000 + n
        from jsonb_array_elements(coalesce(t #> '{questions,content,items}', '[]'::jsonb)) with ordinality e(x, n)) s
     where coalesce(q, '') <> '' and coalesce(ans, '') <> '' order by lower(btrim(q)), o) d;
  select nullif(concat_ws('. ', nullif(string_agg(btrim(x ->> 'place'), ', '), ''), nullif(btrim(coalesce(t #>> '{service_area,content,note}', '')), '')), '')
    into v_area from jsonb_array_elements(coalesce(t #> '{service_area,content,items}', '[]'::jsonb)) x where coalesce(btrim(x ->> 'place'), '') <> '';
  select nullif(concat_ws('. ', nullif(string_agg(btrim(x ->> 'kind'), ', '), ''), nullif(btrim(coalesce(t #>> '{emergencies,content,then}', '')), '')), '')
    into v_emerg from jsonb_array_elements(coalesce(t #> '{emergencies,content,items}', '[]'::jsonb)) x where coalesce(btrim(x ->> 'kind'), '') <> '';
  -- the hours card: Create Business's day picker ({ mon: { closed, open, close, extra } }), as owner-provision-business's
  -- cleanHours turns it into the hours save's rows (weekday 0 is Sunday) and the knowledge form the AI reads (D-351)
  v_days := case when jsonb_typeof(t #> '{hours,content,days}') = 'object' and public.zella_signup_week_problem(t #> '{hours,content,days}') is null
                 then t #> '{hours,content,days}' end;
  foreach v_day in array array['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'] loop
    v_wd := array_position(array['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'], v_day) - 1;
    h := coalesce(v_days -> v_day, '{}'::jsonb);
    if v_days is null then v_kb := v_kb || jsonb_build_object(v_day, '{"not_set": true}'::jsonb);
    elsif coalesce((h ->> 'closed')::boolean, false) then v_kb := v_kb || jsonb_build_object(v_day, '{"closed": true}'::jsonb);
    elsif coalesce(h ->> 'open', '') = '' and coalesce(h ->> 'close', '') = '' then v_kb := v_kb || jsonb_build_object(v_day, '{"not_set": true}'::jsonb);
    else
      v_ranges := jsonb_build_array(jsonb_build_object('open', h ->> 'open', 'close', h ->> 'close'))
                  || coalesce((select jsonb_agg(jsonb_build_object('open', x ->> 'open', 'close', x ->> 'close') order by k)
                                 from jsonb_array_elements(coalesce(h -> 'extra', '[]'::jsonb)) with ordinality e(x, k)), '[]'::jsonb);
      v_rows := v_rows || (select jsonb_agg(jsonb_build_object('weekday', v_wd, 'opens', x ->> 'open', 'closes', x ->> 'close') order by k)
                             from jsonb_array_elements(v_ranges) with ordinality e(x, k));
      v_kb := v_kb || jsonb_build_object(v_day, jsonb_build_object('closed', false, 'open', h ->> 'open', 'close', h ->> 'close')
                || case when jsonb_array_length(v_ranges) > 1 then jsonb_build_object('ranges', v_ranges) else '{}'::jsonb end);
    end if;
  end loop;
  v_name := coalesce(nullif(btrim(u.m ->> 'full_name'), ''), nullif(btrim(u.m ->> 'name'), ''), split_part(u.email, '@', 1));
  v_mode := case a.phone_choice when 'keep' then 'call_forwarding' else 'new_number' end;
  v_when := case when a.phone_choice = 'keep' then coalesce(a.draft #>> '{checklist,phone,forward_when}', 'always') else '' end;
  return jsonb_build_object(
    'business', jsonb_build_object('name', coalesce(b.name, ''), 'legal_name', coalesce(b.legal_name, ''), 'industry_id', b.industry_id::text,
      'email', lower(coalesce(b.email, '')), 'phone', coalesce(b.phone, ''), 'website', coalesce(b.website, ''),
      'address_line_1', coalesce(b.address_line_1, ''), 'address_line_2', coalesce(b.address_line_2, ''), 'city', coalesce(b.city, ''),
      'state', coalesce(b.state, ''), 'postal_code', coalesce(b.postal_code, ''), 'country', coalesce(nullif(b.country, ''), 'US'),
      'timezone', coalesce(nullif(b.timezone, ''), 'America/New_York')),
    'owner', jsonb_build_object('name', left(v_name, 200), 'email', lower(u.email), 'phone', ''),
    'receptionist', jsonb_build_object('agent_name', coalesce(nullif(v ->> 'receptionist_name', ''), 'AI Receptionist'),
      'personality', 'professional', 'tone', '',
      'capabilities', '["answer_questions", "answer_calls", "collect_customer_info", "take_messages"]'::jsonb,
      'knowledge', jsonb_build_object('faqs', v_faqs,
        'policies', case when v_emerg is not null then jsonb_build_object('emergency', left(v_emerg, 2000)) else '{}'::jsonb end,
        'restrictions', (select coalesce(jsonb_agg(left(btrim(x ->> 'rule'), 300)), '[]'::jsonb)
                           from jsonb_array_elements(coalesce(t #> '{never_say,content,items}', '[]'::jsonb)) x where coalesce(btrim(x ->> 'rule'), '') <> '')),
      'escalation', jsonb_build_object('triggers', '["customer_requests_human", "unknown_answer", "upset_customer", "emergency"]'::jsonb,
        'transfer_to', jsonb_build_object('type', 'owner', 'name',
          coalesce(left((select btrim(x ->> 'name') from jsonb_array_elements(coalesce(t #> '{transfers,content,items}', '[]'::jsonb)) x
                          where coalesce(btrim(x ->> 'name'), '') <> '' limit 1), 120), ''), 'phone', '')),
      'appointment', jsonb_build_object('can_book', false, 'can_reschedule', false, 'can_cancel', false, 'notes', ''),
      'voice_config', jsonb_build_object('greeting', coalesce(left(v ->> 'greeting', 500), ''), 'language', v_lang, 'voice_id', nullif(v ->> 'voice_id', '')),
      'language', v_lang, 'greeting', nullif(left(v ->> 'greeting', 500), ''),
      'voice', jsonb_build_object('changed', coalesce(v ->> 'voice_id', '') <> '', 'voice_id', nullif(v ->> 'voice_id', '')),
      'audit', jsonb_build_object('personality', 'professional')),
    -- the hours: real opening times from the day picker (D-351); a card saved before it (words only) sets none
    'operations', jsonb_build_object('hours', v_rows,
      'setup', jsonb_build_object('details', '[]'::jsonb, 'booking', jsonb_build_object('default_minutes', 30, 'buffer_minutes', 0,
        'min_notice_hours', 2, 'max_days_ahead', 60, 'arrival_window_minutes', 0), 'appointments', true),
      'about', '',
      'knowledge', jsonb_build_object('about', '', 'hours', v_kb,
        'services', (select coalesce(jsonb_agg(jsonb_build_object('name', left(btrim(x ->> 'name'), 2000), 'description', '',
                        'price', left(coalesce(btrim(x ->> 'price'), ''), 2000), 'duration', '')), '[]'::jsonb)
                       from jsonb_array_elements(coalesce(t #> '{services,content,items}', '[]'::jsonb)) x where coalesce(btrim(x ->> 'name'), '') <> ''),
        'service_area', coalesce(v_area, ''), 'business_details', '[]'::jsonb),
      'booking', jsonb_build_object('default_minutes', 30, 'buffer_minutes', 0, 'min_notice_hours', 2, 'max_days_ahead', 60, 'arrival_window_minutes', 0)),
    'integrations', jsonb_build_object('choices', jsonb_build_object(
        'phone', jsonb_build_object('mode', v_mode, 'area_code', case when a.phone_choice = 'new' then coalesce(a.reserved_area_code, '') else '' end,
          'forward_from', case when a.phone_choice = 'keep' then coalesce(a.forward_number_e164, '') else '' end, 'forward_when', v_when),
        'transfer_number', '', 'fallback_number', '', 'texts_customers', true, 'calendar', 'none', 'email', 'none',
        'lead_sources', jsonb_build_object('meta', false, 'website', false, 'google', false)),
      'part', 'phone',
      'audit', jsonb_build_object('phone_mode', v_mode, 'calendar', 'none', 'email', 'none',
        'lead_sources', jsonb_build_object('meta', false, 'website', false, 'google', false))));
end $$;

-- 2a. the automations the setup wizard saves for a new business of this industry (owner, 22 Dec 2026: on from the
-- start, D-351): the industry's defaults (web/src/industryAutomations.js automationDefaultsFor) made into the rows the
-- setup save takes (owner-provision-business index.ts automationStandard), held below as data and checked against the
-- code by owner-provision-business/signup_automation_defaults_test.ts; one the plan doesn't include goes switched off, as
-- the wizard's step sends it (web/src/wizard/automationPlan.js withinPlan, by the database's own pack rule); the
-- industry's own rules are offered switched off and the daily report has no hour, as the wizard starts them. Server only.
create or replace function public.zella_signup_automation_inputs(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_def constant jsonb := $json${"order": ["appointment_reminder", "appointment_confirmation", "no_show_follow_up", "missed_call_follow_up", "new_lead_callback", "post_appointment_follow_up", "quote_follow_up", "lead_reactivation", "waitlist_offer", "staff_unavailable"], "definitions": {"appointment_reminder": {"name": "Appointment reminders", "description": "Reminds customers before their appointment.", "actions": [{"type": "send_reminder"}]}, "appointment_confirmation": {"name": "Appointment confirmation", "description": "Asks customers to confirm or check in for their appointment.", "actions": [{"type": "request_confirmation"}]}, "no_show_follow_up": {"name": "No show follow up", "description": "Contacts customers who missed their appointment to rebook.", "actions": [{"type": "no_show_outreach"}]}, "missed_call_follow_up": {"name": "Missed call recovery", "description": "Calls back customers whose call was missed.", "actions": [{"type": "ai_callback"}]}, "new_lead_callback": {"name": "New lead callback", "description": "Calls new leads from Meta, the website and other lead sources.", "actions": [{"type": "ai_callback"}]}, "post_appointment_follow_up": {"name": "Follow up after the appointment", "description": "Thanks customers and asks for feedback after their appointment.", "actions": [{"type": "post_visit_message"}]}, "quote_follow_up": {"name": "Quote follow up", "description": "Follows up on open quotes until they are accepted, declined or expire.", "actions": [{"type": "quote_outreach"}]}, "lead_reactivation": {"name": "Lead reactivation", "description": "Reaches out to leads that have gone quiet.", "actions": [{"type": "reactivation_outreach"}]}, "waitlist_offer": {"name": "Waitlist offers", "description": "Offers a newly free time to people on the waitlist.", "actions": [{"type": "waitlist_offer"}]}, "staff_unavailable": {"name": "Staff unavailable", "description": "Helps customers rebook when their staff member becomes unavailable.", "actions": [{"type": "staff_unavailable_outreach"}]}}, "sets": [{"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": false, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": false, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": false, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": false, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": true, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": true, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 60, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": false, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": true, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": false, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": true, "config": {"hours_after": 72, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 60, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 30, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 0, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 0, "max_attempts": 2, "contact_within_minutes": 5, "escalate_after_minutes": 30, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": true, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 90, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 90, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": true, "config": {"hours_after": 72, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": false, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": false, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": false, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": true, "config": {"minutes_after": 30, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 0, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 0, "max_attempts": 2, "contact_within_minutes": 5, "escalate_after_minutes": 30, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 2, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": true, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": false, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 1, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": false, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": false, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": true, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": false, "config": {"days_inactive": 30, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": true, "config": {"offers": 3, "offer_minutes": 15, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": false, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": true, "config": {"hours_before": [48, 24], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": true, "config": {"hours_before": 48, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": false, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": true, "config": {"minutes_after": 15, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": true, "config": {"hours_after": 24, "channel": "email", "notify_via": "both"}}, "quote_follow_up": {"enabled": true, "config": {"hours_after": 48, "max_attempts": 3, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 60, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": false, "config": {"channel": "sms", "notify_via": "both"}}}, {"appointment_reminder": {"enabled": false, "config": {"hours_before": [24, 2], "channel": "sms", "notify_via": "both"}}, "appointment_confirmation": {"enabled": false, "config": {"hours_before": 24, "channel": "sms", "notify_via": "both"}}, "no_show_follow_up": {"enabled": false, "config": {"minutes_after": 15, "channel": "call", "notify_via": "both"}}, "missed_call_follow_up": {"enabled": true, "config": {"minutes_after": 5, "max_attempts": 2, "fallback_sms": true, "notify_via": "both"}}, "new_lead_callback": {"enabled": false, "config": {"minutes_after": 5, "max_attempts": 2, "contact_within_minutes": 15, "escalate_after_minutes": 60, "retry_after_hours": 24, "fallback_sms": true, "notify_via": "both"}}, "post_appointment_follow_up": {"enabled": false, "config": {"hours_after": 24, "channel": "sms", "notify_via": "both"}}, "quote_follow_up": {"enabled": false, "config": {"hours_after": 48, "max_attempts": 2, "channel": "sms", "notify_via": "both"}}, "lead_reactivation": {"enabled": true, "config": {"days_inactive": 60, "channel": "sms", "notify_via": "both"}}, "waitlist_offer": {"enabled": false, "config": {"offers": 3, "offer_minutes": 30, "channel": "sms", "notify_via": "both"}}, "staff_unavailable": {"enabled": false, "config": {"channel": "sms", "notify_via": "both"}}}], "industries": {"base": 0, "dental": 1, "healthcare": 1, "beautysalon": 2, "fitness": 2, "education": 3, "legal": 4, "financialservices": 5, "professionalservices": 6, "plumbing": 7, "electrical": 7, "hvac": 7, "homeservices": 7, "automotive": 7, "petcareveterinary": 8, "landscapinglawncare": 7, "pestcontrol": 7, "cleaningservices": 7, "propertymanagement": 7, "spawellness": 2, "photographyevents": 9, "childcare": 10, "insurance": 5, "realestate": 11, "restaurant": 12, "travel": 13, "hospitality": 13, "ecommerce": 14}}$json$::jsonb;
  b public.businesses; v_key text; v_set jsonb; t text; v_std jsonb := '[]'::jsonb; v_on text[] := '{}'; v_item jsonb; v_allowed boolean;
  v_ind text; v_rules jsonb;
begin
  select * into b from public.businesses where id = p_business;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  select lower(regexp_replace(coalesce(i.name, ''), '[^A-Za-z]', '', 'g')) into v_key from public.industries i where i.id = b.industry_id;
  v_set := v_def -> 'sets' -> coalesce((v_def -> 'industries' ->> v_key)::int, (v_def -> 'industries' ->> 'base')::int);
  for t in select x from jsonb_array_elements_text(v_def -> 'order') x loop
    v_item := v_set -> t;
    v_allowed := public.zella_plan_includes_pack(p_business, public.zella_automation_pack(p_business, t, v_def #>> array['definitions', t, 'name']));
    v_std := v_std || jsonb_build_array(jsonb_build_object('trigger_type', t,
      'enabled', coalesce((v_item ->> 'enabled')::boolean, false) and v_allowed,
      'name', v_def #> array['definitions', t, 'name'], 'description', v_def #> array['definitions', t, 'description'],
      'trigger_config', v_item -> 'config', 'actions', v_def #> array['definitions', t, 'actions']));
    if coalesce((v_item ->> 'enabled')::boolean, false) and v_allowed then v_on := v_on || t; end if;
  end loop;
  v_ind := coalesce(public.zella_industry_key_for(p_business)::text, 'other');
  select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'enabled', false, 'notify_via', 'both') order by p.name), '[]'::jsonb) into v_rules
    from (select distinct on (name) name from public.industry_automation_presets
           where v_ind = 'other' or industry_key in (v_ind, 'general') order by name) p;
  return jsonb_build_object('standard', v_std, 'rules', v_rules, 'daily_report', '{"enabled": false}'::jsonb, 'early', false,
    'start_on_save', false, 'audit', jsonb_build_object('enabled', to_jsonb(v_on)));
end $$;

-- 2b. the owner's seat (owner, 22 Dec 2026: "activate directly", D-351): the applicant's own account becomes the
-- business's active owner, with no invitation email: only the person who sent the signup, signed in with a verified
-- email, whose address is the owner invitation's; once (running again changes nothing). The invitation the owner save
-- made is marked accepted, as zella_accept_my_invitations does when an owner accepts one. Server only.
create or replace function public.zella_signup_owner_seat(j public.signup_provision_jobs) returns void
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; u record; inv public.business_invitations; v_changed boolean := false;
begin
  select * into a from public.signup_applications where id = j.application_id;
  select id, lower(email) email, email_confirmed_at into u from auth.users where id = a.user_id;
  if u.id is null or u.email_confirmed_at is null then raise exception 'OWNER_NOT_VERIFIED'; end if;
  select * into inv from public.business_invitations where business_id = j.business_id and role = 'owner' and status <> 'revoked'
   order by created_at desc limit 1 for update;
  if inv.id is null then raise exception 'NO_OWNER_INVITATION'; end if;
  if lower(inv.email) is distinct from u.email then raise exception 'OWNER_EMAIL_MISMATCH'; end if;
  if exists (select 1 from public.business_members m where m.business_id = j.business_id and m.role = 'owner' and m.status = 'active' and m.user_id <> u.id) then
    raise exception 'OWNER_SEAT_TAKEN';
  end if;
  insert into public.business_members (business_id, user_id, role, status) values (j.business_id, u.id, 'owner', 'active')
  on conflict (business_id, user_id) do update set role = 'owner', status = 'active'
   where public.business_members.role is distinct from 'owner' or public.business_members.status is distinct from 'active';
  v_changed := found;
  if inv.status <> 'accepted' or inv.auth_user_id is distinct from u.id then
    update public.business_invitations set status = 'accepted', accepted_at = coalesce(accepted_at, now()), auth_user_id = u.id, updated_at = now()
     where id = inv.id;
    v_changed := true;
  end if;
  if v_changed then
    insert into public.audit_logs (user_id, action, business_id, entity_type, entity_id, new_data)
    values (u.id, 'invitation.accepted', j.business_id, 'business_invitation', inv.id,
            jsonb_build_object('source', 'signup_approval', 'signup', a.id, 'email', public.zella_admin_mask(inv.email)));
  end if;
end $$;

-- 3. who the saves act for: the person who approved, else the owner who switched automatic approval on (D-351)
create or replace function public.zella_signup_provision_actor(j public.signup_provision_jobs) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(j.approved_by,
    (select r.decided_by from public.live_switch_requests r where r.switch_key = 'signup_auto_approve_live' and r.status = 'applied'
        and r.decided_at <= j.created_at   -- who had it on when this signup was approved, not whoever did later
      order by r.decided_at desc nulls last limit 1))
$$;

-- 3a. an automatic approval acts as Zella Voice, and the audit still says who is accountable (owner, 22 Dec 2026,
-- D-356). The saves and the number order need a person for their existing permission checks: the owner who had switched
-- signup_auto_approve_live on (zella_signup_provision_actor). Every audit row keeps that person in user_id, never changed
-- or emptied; the trigger only adds to the row's detail: actor and actor_name "Zella Voice automatic approval" and
-- enabled_by, that owner's id (the approval's own row, signup.auto_approved, which has no person, gets them too). The screens show "Approved automatically" from it. A signup a person approved adds nothing.
--
-- Why a caller can't use it: the setting zella.system_job only names a job and proves nothing. The trigger believes it
-- only when that job's own row holds this very transaction's id (system_xact), which only this function writes, in the
-- same transaction. This function, and every function that calls it, is the server's own (no grant to anon or
-- authenticated), signed in people can only read, never write, signup_provision_jobs, and a transaction id is never used
-- twice. So a person who sets the setting (or the detail's label) by hand gets no label, and their user_id stays.
-- Called with null to end it before the transaction goes on to another job.
create or replace function public.zella_signup_provision_context(j public.signup_provision_jobs) returns void
language plpgsql security definer set search_path = public as $$
begin
  if j.id is not null and j.approved_by is null then
    update public.signup_provision_jobs set system_xact = pg_current_xact_id() where id = j.id;
    perform set_config('zella.system_job', j.id::text, true);
  else
    perform set_config('zella.system_job', '', true);
  end if;
end $$;

create or replace function public.zella_audit_system_actor_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_job text := coalesce(current_setting('zella.system_job', true), ''); v_by uuid;
begin
  if v_job <> '' and new.user_id is not null then
    select public.zella_signup_provision_actor(j) into v_by from public.signup_provision_jobs j
     where j.id::text = v_job and j.approved_by is null and j.system_xact = pg_current_xact_id()
       and (new.business_id is null or new.business_id = j.business_id);
  end if;
  -- the approval's own row (sql/zella_signup_hold.sql writes it with no person), in the transaction that made the job
  if new.action = 'signup.auto_approved' and new.user_id is null then
    select public.zella_signup_provision_actor(j) into v_by from public.signup_provision_jobs j
     where j.id::text = new.new_data ->> 'job_id' and j.application_id = new.entity_id and j.approved_by is null and j.created_at = now();
  end if;
  if v_by is not null and v_by = coalesce(new.user_id, v_by) then
    new.new_data := case when new.new_data is null or jsonb_typeof(new.new_data) = 'null' then '{}'::jsonb
                         when jsonb_typeof(new.new_data) = 'object' then new.new_data else jsonb_build_object('value', new.new_data) end
      || jsonb_build_object('actor', 'zella_voice_automatic_approval', 'actor_name', 'Zella Voice automatic approval', 'enabled_by', v_by);
  elsif jsonb_typeof(new.new_data) = 'object' and new.new_data ->> 'actor' = 'zella_voice_automatic_approval' then
    new.new_data := new.new_data - 'actor' - 'actor_name' - 'enabled_by';   -- a label nobody but the job may give
  end if;
  return new;
end $$;
drop trigger if exists zella_audit_system_actor on public.audit_logs;
create trigger zella_audit_system_actor before insert on public.audit_logs
  for each row execute function public.zella_audit_system_actor_trg();

-- 3b. the order key of a signup's first number: one per job and search round (a retry after a failed order is a new
-- round, so a dead order never blocks the next one; within a round a second number is refused, KEY_REUSED)
create or replace function public.zella_signup_number_key(j public.signup_provision_jobs) returns uuid
language sql stable set search_path = public as $$
  select md5('zella_signup_number:' || j.id::text || coalesce(':' || nullif((select x ->> 'round' from jsonb_array_elements(j.steps) x
           where x ->> 'key' = 'number'), '0'), ''))::uuid
$$;

-- 4. one step's entry, merged (the job's updated_at moves)
create or replace function public.zella_signup_provision_set(p_job uuid, p_key text, p_patch jsonb) returns void
language sql security definer set search_path = public as $$
  update public.signup_provision_jobs set updated_at = now(),
         steps = (select jsonb_agg(case when x ->> 'key' = p_key then x || p_patch else x end order by o)
                    from jsonb_array_elements(steps) with ordinality t(x, o))
   where id = p_job
$$;

-- 5. the draft becomes the business: Create Business's saves, in the wizard's order, with the sign-up's answers
create or replace function public.zella_signup_provision_draft(j public.signup_provision_jobs) returns void
language plpgsql security definer set search_path = public as $$
declare v_in jsonb := public.zella_signup_setup_inputs(j.application_id); v_actor uuid := public.zella_signup_provision_actor(j);
  v_ctx jsonb := jsonb_build_object('source', 'signup_provision', 'job', j.id);
begin
  if v_actor is null then raise exception 'NO_ACTOR'; end if;
  perform public.zella_signup_provision_context(j);   -- an automatic approval: the audit says Zella Voice did it and who switched it on (D-356)
  perform public.zella_setup_save_business(v_actor, j.business_id, v_in -> 'business', null, v_ctx);
  perform public.zella_setup_save_owner(v_actor, j.business_id, v_in -> 'owner', v_ctx);
  perform public.zella_setup_save_integrations(v_actor, j.business_id, v_in -> 'integrations', v_ctx);
  perform public.zella_setup_save_receptionist(v_actor, j.business_id, v_in -> 'receptionist', v_ctx);
  perform public.zella_setup_save_operations(v_actor, j.business_id, v_in -> 'operations', v_ctx);
  -- the industry's default automations, on from the start as the wizard saves them (D-351)
  perform public.zella_setup_save_automations(v_actor, j.business_id, public.zella_signup_automation_inputs(j.business_id), v_ctx);
  -- the applicant's own account is the owner (D-351): no invitation email
  perform public.zella_signup_owner_seat(j);
  perform set_config('zella.actor', '', true);
  perform public.zella_signup_provision_context(null);
end $$;

-- 6. a step's state in words, for the admin's sign-up page (no codes on screen)
create or replace function public.zella_signup_provision_words(p_key text, p_state text, p_reason text) returns text
language sql immutable set search_path = public as $$
  select case
    when p_state = 'done' and p_key = 'welcome_email' and p_reason = 'email_off' then 'Recorded. It goes out once emails are turned on.'
    when p_state = 'done' then 'Done'
    when p_state = 'optional' then 'Offered to the owner, optional'
    when p_state = 'later' then 'Done by the business in Finish setting up'
    when p_state = 'failed' then 'Failed. Try again, or check the business.'
    when p_reason = 'switch:number_orders_enabled' then 'Waiting for number buying to be turned on'
    when p_reason = 'switch:dedicated_receptionist_live' then 'Waiting for receptionists to be turned on'
    when p_reason = 'number_search' then 'Finding a number in the chosen area code'
    when p_reason = 'number_buying' then 'Buying the number. Approved with the signup.'
    when p_reason = 'no_number_found' then 'No number found in the chosen area code or the business''s state. Pick a number.'
    when p_reason = 'number_assign' then 'Bought. Assign it to the business on Numbers.'
    when p_reason = 'number_check' then 'Not sure the number was bought. Check the order in the Telnyx dashboard, then record it on Numbers.'
    when p_reason = 'no_phone_choice' then 'The business chose no phone setup'
    when p_reason = 'run_checks' then 'Ready: run the go live checks on the business page'
    when p_reason = 'needs_earlier_steps' then 'Waiting for the steps above'
    when p_reason in ('no_number', 'inactive') then 'Waiting for the number and the go live checks'
    when p_reason = 'not_ready' then 'Waiting for the receptionist''s settings to be complete'
    when p_reason = 'payment' then 'Waiting for the payment'
    when p_reason = 'retrying' then 'Didn''t work. Trying again soon.'
    else 'Waiting'
  end
$$;

-- 7. one pass over a job: every step that can move, moves (callers hold the job's row lock or take it here)
create or replace function public.zella_signup_provision_tick(p_job uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare j public.signup_provision_jobs; a public.signup_applications; s jsonb; st jsonb := '{}'::jsonb; v_attempts int; v_next timestamptz;
  v_r jsonb; v_code text; v_due timestamptz; v_status text;
begin
  select * into j from public.signup_provision_jobs where id = p_job for update;
  if j.id is null then raise exception 'NOT_FOUND'; end if;
  select * into a from public.signup_applications where id = j.application_id;
  for s in select x from jsonb_array_elements(j.steps) x loop st := st || jsonb_build_object(s ->> 'key', s); end loop;
  -- nothing moves before the payment (the capture, sql/zella_signup_hold.sql), nor for a sign-up that isn't approved
  if st #>> '{payment,state}' is distinct from 'done' or a.decision is distinct from 'approved' then
    update public.signup_provision_jobs set next_run_at = now() + interval '5 minutes' where id = j.id;
    return jsonb_build_object('job', j.id, 'moved', false);
  end if;
  -- draft: Create Business's saves; retried after 1, 5 and 15 minutes, then failed with one alert
  if st #>> '{draft,state}' not in ('done', 'failed') and coalesce((st #>> '{draft,next_at}')::timestamptz, '-infinity') <= now() then
    begin
      perform public.zella_signup_provision_draft(j);
      perform public.zella_signup_provision_set(j.id, 'draft', jsonb_build_object('state', 'done', 'reason', null, 'attempts', 0, 'next_at', null, 'at', now()));
    exception when others then
      v_code := left(regexp_replace(sqlerrm, '[^A-Za-z0-9_:. -]', '', 'g'), 120);
      v_attempts := coalesce((st #>> '{draft,attempts}')::int, 0) + 1;
      if v_attempts >= 3 then
        perform public.zella_signup_provision_set(j.id, 'draft', jsonb_build_object('state', 'failed', 'reason', v_code, 'attempts', v_attempts, 'next_at', null));
      else
        v_next := now() + case v_attempts when 1 then interval '1 minute' else interval '5 minutes' end;
        perform public.zella_signup_provision_set(j.id, 'draft', jsonb_build_object('state', 'waiting', 'reason', 'retrying', 'error', v_code,
          'attempts', v_attempts, 'next_at', v_next));
      end if;
    end;
  end if;
  select * into j from public.signup_provision_jobs where id = j.id;
  st := '{}'::jsonb; for s in select x from jsonb_array_elements(j.steps) x loop st := st || jsonb_build_object(s ->> 'key', s); end loop;
  if st #>> '{draft,state}' = 'done' then
    -- number: done once the business has its main number; behind number_orders_enabled; the number worker finds and buys
    -- it (D-356); a failed step waits for Try again, a search that found nothing waits for a person to pick a number
    if st #>> '{number,state}' not in ('done', 'failed') then
      if a.phone_choice is null then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "no_phone_choice"}');
      elsif public.zella_business_has_main_number(j.business_id) then
        perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('state', 'done', 'reason', null, 'at', now()));
      elsif not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "switch:number_orders_enabled"}');
      elsif exists (select 1 from public.number_orders o where o.business_id = j.business_id and o.kind = 'purchase' and coalesce(o.purpose, 'main') = 'main'
                      and o.status = 'needs_check') then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "number_check"}');
      elsif exists (select 1 from public.number_orders o where o.business_id = j.business_id and o.kind = 'purchase' and coalesce(o.purpose, 'main') = 'main'
                      and o.status in ('requested', 'approved', 'placing', 'needs_check', 'completed')) then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "number_buying"}');
      elsif exists (select 1 from public.number_orders o where o.idempotency_key = public.zella_signup_number_key(j) and o.status in ('failed', 'rejected', 'cancelled')) then
        -- this round's order ended without a number (a person recorded it, or turned it down): Try again starts a new one
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "failed", "reason": "number_order_failed"}');
      elsif coalesce((st #>> '{number,search,stopped}')::boolean, false) then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "no_number_found"}');
      else
        -- the number worker finds one in the area code and orders it with zella_signup_number_order (approved with the signup);
        -- keeping their number, calls are forwarded to it, so it is found in the area code of the number they keep
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "number_search"}');
      end if;
    end if;
    -- receptionist: the existing sync, behind dedicated_receptionist_live; never a provider call here
    if st #>> '{receptionist,state}' <> 'done' then
      if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'dedicated_receptionist_live'), false) then
        perform public.zella_signup_provision_set(j.id, 'receptionist', '{"state": "waiting", "reason": "switch:dedicated_receptionist_live"}');
      else
        v_r := public.zella_assistant_mark_wanted(j.business_id);
        if coalesce((v_r ->> 'ok')::boolean, false) then
          perform public.zella_signup_provision_set(j.id, 'receptionist', jsonb_build_object('state', 'done', 'reason', null, 'at', now()));
        else
          perform public.zella_signup_provision_set(j.id, 'receptionist', jsonb_build_object('state', 'waiting', 'reason', coalesce(v_r ->> 'reason', 'not_ready')));
        end if;
      end if;
    end if;
    select * into j from public.signup_provision_jobs where id = j.id;
    st := '{}'::jsonb; for s in select x from jsonb_array_elements(j.steps) x loop st := st || jsonb_build_object(s ->> 'key', s); end loop;
    perform public.zella_signup_provision_set(j.id, 'number_link',
      case when st #>> '{number,state}' = 'done' and st #>> '{receptionist,state}' = 'done'
                and exists (select 1 from public.business_assistants x where x.business_id = j.business_id and x.lifecycle = 'active')
           then jsonb_build_object('state', 'done', 'reason', null) else '{"state": "waiting", "reason": "needs_earlier_steps"}'::jsonb end);
    perform public.zella_signup_provision_set(j.id, 'texting', '{"state": "later", "reason": "finish_setting_up"}');
    -- the industry's default automations were saved with the draft (D-351): on from the start, reviewed in Finish setting up
    perform public.zella_signup_provision_set(j.id, 'automations', jsonb_build_object('state', 'done', 'reason', null));
    perform public.zella_signup_provision_set(j.id, 'welcome_email', jsonb_build_object('state', 'done',
      'reason', case when coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'email_live'), false) then null else 'email_off' end));
    select * into j from public.signup_provision_jobs where id = j.id;
    st := '{}'::jsonb; for s in select x from jsonb_array_elements(j.steps) x loop st := st || jsonb_build_object(s ->> 'key', s); end loop;
    perform public.zella_signup_provision_set(j.id, 'go_live_checks',
      case when st #>> '{number_link,state}' = 'done' then '{"state": "waiting", "reason": "run_checks"}'::jsonb
           else '{"state": "waiting", "reason": "needs_earlier_steps"}'::jsonb end);
  end if;
  -- the job's state, its next look, and one alert per failed step
  select * into j from public.signup_provision_jobs where id = j.id;
  select min((x ->> 'next_at')::timestamptz) into v_due from jsonb_array_elements(j.steps) x where x ->> 'next_at' is not null;
  v_status := case when exists (select 1 from jsonb_array_elements(j.steps) x where x ->> 'state' = 'failed') then 'failed'
                   when not exists (select 1 from jsonb_array_elements(j.steps) x where x ->> 'state' not in ('done', 'later', 'optional')) then 'done'
                   else 'running' end;
  for s in select x from jsonb_array_elements(j.steps) x where x ->> 'state' = 'failed' and not ((x ->> 'key') = any (j.alerted_steps)) loop
    perform public.zella_platform_alert('signup_provision_failed', 'A signup''s setting up stopped', 'Step: ' || (s ->> 'key') || '. Open the signup and try again.',
      'urgent', j.business_id, 'signup_provision:' || j.id || ':' || (s ->> 'key'), jsonb_build_object('job', j.id, 'step', s ->> 'key'));
    update public.signup_provision_jobs set alerted_steps = alerted_steps || (s ->> 'key') where id = j.id;
  end loop;
  update public.signup_provision_jobs set status = v_status,
         next_run_at = least(coalesce(v_due, now() + interval '5 minutes'), now() + interval '5 minutes'), updated_at = now()
   where id = j.id;
  return jsonb_build_object('job', j.id, 'moved', true, 'status', v_status);
end $$;

-- 7a. the business's first number, approved with the signup (owner, 22 Dec 2026: "Approval buys it", D-351). Called by the
-- number worker once it has found a number (zella_signup_number_found); server only. Only while number buying is on
-- (NN-3), for an approved signup whose draft step is done. p_rule says how it was found (D-356): 'area_code', a number
-- in the chosen area code (checked here), or 'same_state', a number elsewhere in the business's state when the area
-- code has none (the region Telnyx gave must be the business's state, checked here). The order is asked for through
-- zella_number_order_request with one key per job and search round (zella_signup_number_key), so a second call, a retry
-- or a second worker gets the same order and a different number in the same round is refused (KEY_REUSED): never two
-- numbers. A new order is approved at once: for a signup's first number the signup's approval is the number's approval,
-- replacing AP4's second person for this one case (D-351); the allowance and one main number rules of
-- zella_number_order_decide still apply. Audited as an approval with the signup (by Zella Voice automatic approval for an
-- automatic approval, D-356). The number worker places it (zella_signup_number_place_claim).
create or replace function public.zella_signup_number_order(p_job uuid, p_e164 text, p_rule text default 'area_code', p_region text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare j public.signup_provision_jobs; a public.signup_applications; v_actor uuid; r jsonb; o public.number_orders; v_state text;
  v_e164 text := regexp_replace(coalesce(p_e164, ''), '[\s()-]', '', 'g'); v_auto boolean;
begin
  select * into j from public.signup_provision_jobs where id = p_job for update;
  if j.id is null then raise exception 'NOT_FOUND'; end if;
  select * into a from public.signup_applications where id = j.application_id;
  if a.decision is distinct from 'approved' then raise exception 'NOT_APPROVED'; end if;
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then
    raise exception 'SWITCH_OFF';
  end if;
  if a.phone_choice is null then raise exception 'NO_PHONE_CHOICE'; end if;
  if not exists (select 1 from jsonb_array_elements(j.steps) x where x ->> 'key' = 'draft' and x ->> 'state' = 'done') then
    raise exception 'NOT_READY';
  end if;
  if p_rule is null or p_rule not in ('area_code', 'same_state') then raise exception 'BAD_RULE'; end if;
  if p_rule = 'area_code' then
    if public.zella_signup_area_code(a) is not null and v_e164 !~ ('^\+1' || public.zella_signup_area_code(a) || '[0-9]{7}$') then
      raise exception 'AREA_CODE_MISMATCH';
    end if;
  else
    -- the fallback: a US local number in the business's own state, as Telnyx reported its region
    select upper(btrim(coalesce(state, ''))) into v_state from public.businesses where id = j.business_id;
    if v_e164 !~ '^\+1[2-9][0-9]{9}$' or coalesce(v_state, '') = '' or upper(btrim(coalesce(p_region, ''))) <> v_state then
      raise exception 'REGION_MISMATCH';
    end if;
  end if;
  v_actor := public.zella_signup_provision_actor(j);
  if v_actor is null then raise exception 'NO_ACTOR'; end if;
  v_auto := j.approved_by is null;
  perform public.zella_signup_provision_context(j);
  r := public.zella_number_order_request(v_actor, 'purchase', v_e164, j.business_id, null,
         case when v_auto then 'Signup approved automatically: the business''s first number (D-351, D-356)'
              else 'Signup approved: the business''s first number (D-351)' end,
         public.zella_signup_number_key(j), 'main');
  select * into o from public.number_orders where id = (r ->> 'id')::uuid for update;
  if o.status = 'requested' then
    if not public.zella_number_order_fits(o.business_id, o.id) then raise exception 'PHONE_NUMBER_LIMIT_REACHED'; end if;
    if public.zella_business_has_main_number(o.business_id) then raise exception 'BUSINESS_HAS_MAIN_NUMBER'; end if;
    update public.number_orders set status = 'approved', decided_by = v_actor, decided_at = now(),
           decision_reason = case when v_auto then 'Approved automatically with the signup (D-351, D-356)' else 'Approved with the signup (D-351)' end,
           updated_at = now()
     where id = o.id returning * into o;
    perform public.zella_actor_audit(v_actor, 'telephony.number_order_approved', 'number_order', o.id, o.business_id,
      jsonb_build_object('status', 'requested'),
      jsonb_build_object('status', o.status, 'kind', o.kind, 'e164', o.e164, 'reason', o.decision_reason, 'with_signup', a.id, 'rule', p_rule));
  end if;
  perform public.zella_signup_provision_context(null);
  perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "number_buying"}');
  return jsonb_build_object('order', o.id, 'status', o.status, 'repeated', coalesce((r ->> 'repeated')::boolean, false));
end $$;

-- 7b. the number worker (signup-number-worker, D-356): nobody starts a signup's first number by hand. Only while number
-- buying is on (NN-3). A run claims at most 5 "finding a number" steps (rate limit, with each step's own wait after a
-- try that didn't work), one worker each (FOR UPDATE SKIP LOCKED, and a 10 minute lease with a token: an answer with an
-- old token is refused, CLAIM_LOST). For each, the worker searches Telnyx: the chosen area code first, then the
-- business's city in its state, then the whole state, and answers with found, none or error below. Server only.
create or replace function public.zella_signup_number_claim(p_limit integer default 3) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; v_out jsonb := '[]'::jsonb; v_tok uuid; v_s jsonb;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then
    return v_out;
  end if;
  for r in select j.id, public.zella_signup_area_code(a) as area_code, b.city, b.state, s.x as step
             from public.signup_provision_jobs j
             join public.signup_applications a on a.id = j.application_id
             join public.businesses b on b.id = j.business_id
             cross join lateral (select y from jsonb_array_elements(j.steps) y where y ->> 'key' = 'number') s(x)
            where j.status in ('waiting', 'running') and a.decision = 'approved' and a.phone_choice in ('new', 'keep')
              and s.x ->> 'state' = 'waiting' and s.x ->> 'reason' = 'number_search'
              and coalesce((s.x #>> '{search,next_at}')::timestamptz, '-infinity') <= now()
              and coalesce((s.x #>> '{search,lease_until}')::timestamptz, '-infinity') <= now()
            order by j.updated_at limit greatest(1, least(coalesce(p_limit, 3), 5))
            for update of j skip locked loop
    v_tok := gen_random_uuid();
    v_s := coalesce(case when jsonb_typeof(r.step -> 'search') = 'object' then r.step -> 'search' end, '{}'::jsonb)
           || jsonb_build_object('token', v_tok, 'lease_until', now() + interval '10 minutes', 'claimed_at', now());
    perform public.zella_signup_provision_set(r.id, 'number', jsonb_build_object('search', v_s));
    v_out := v_out || jsonb_build_object('job', r.id, 'token', v_tok, 'area_code', r.area_code,
      'city', coalesce(r.city, ''), 'state', upper(btrim(coalesce(r.state, ''))), 'attempt', coalesce((v_s ->> 'attempts')::int, 0) + 1);
  end loop;
  return v_out;
end $$;

-- the area code a signup's number is found in: the one chosen for a new number, else that of the number they keep
create or replace function public.zella_signup_area_code(a public.signup_applications) returns text
language sql immutable set search_path = public as $$
  select case when a.phone_choice = 'new' then a.reserved_area_code
              when a.phone_choice = 'keep' and a.forward_number_e164 ~ '^\+1[2-9][0-9]{9}$' then substr(a.forward_number_e164, 3, 3) end
$$;

-- the step's search entry, if p_token still holds it (else CLAIM_LOST); the job's row is locked
create or replace function public.zella_signup_number_search_of(p_job uuid, p_token uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare j public.signup_provision_jobs; v_s jsonb;
begin
  select * into j from public.signup_provision_jobs where id = p_job for update;
  if j.id is null then raise exception 'NOT_FOUND'; end if;
  select x -> 'search' into v_s from jsonb_array_elements(j.steps) x where x ->> 'key' = 'number';
  if p_token is null or jsonb_typeof(v_s) is distinct from 'object' or v_s ->> 'token' is distinct from p_token::text then
    raise exception 'CLAIM_LOST';
  end if;
  return v_s - 'token' - 'lease_until';
end $$;

-- found: the number is ordered and approved with the signup (7a); the step then says it is being bought
create or replace function public.zella_signup_number_found(p_job uuid, p_token uuid, p_e164 text, p_rule text, p_region text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s jsonb := public.zella_signup_number_search_of(p_job, p_token); r jsonb;
begin
  r := public.zella_signup_number_order(p_job, p_e164, p_rule, p_region);
  perform public.zella_signup_provision_set(p_job, 'number', jsonb_build_object('search',
    v_s || jsonb_build_object('rule', p_rule, 'found_at', now(), 'error', null, 'next_at', null)));
  return r;
end $$;

-- none: no number with voice and texting in the area code, the city or the state. The search stops, the step waits for
-- a person (Pick a number on the signup page, the existing number picker), and the owners get one urgent alert
create or replace function public.zella_signup_number_none(p_job uuid, p_token uuid, p_tried jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s jsonb := public.zella_signup_number_search_of(p_job, p_token); j public.signup_provision_jobs;
begin
  select * into j from public.signup_provision_jobs where id = p_job;
  perform public.zella_signup_provision_set(p_job, 'number', jsonb_build_object('state', 'waiting', 'reason', 'no_number_found',
    'search', v_s || jsonb_build_object('stopped', true, 'next_at', null, 'error', null, 'at', now(),
      'tried', case when jsonb_typeof(p_tried) = 'array' then (select coalesce(jsonb_agg(left(t #>> '{}', 60)), '[]'::jsonb)
                                                                  from (select t from jsonb_array_elements(p_tried) t limit 5) z) else '[]'::jsonb end)));
  perform public.zella_platform_alert('signup_number_not_found', 'No phone number found for a signup',
    'No number with calls and texts was found in the chosen area code or the business''s state. Open the signup and pick a number.',
    'urgent', j.business_id, 'signup_number:' || j.id, jsonb_build_object('job', j.id, 'application_id', j.application_id));
  return jsonb_build_object('job', p_job, 'reason', 'no_number_found');
end $$;

-- error: the search didn't work (refused, unreadable, no answer); tried again after 1 and 5 minutes, then failed (the
-- runner's one urgent alert per failed step); Try again on the signup page starts a new search
create or replace function public.zella_signup_number_error(p_job uuid, p_token uuid, p_error text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s jsonb := public.zella_signup_number_search_of(p_job, p_token); n int := coalesce((v_s ->> 'attempts')::int, 0) + 1;
  v_err text := left(regexp_replace(coalesce(p_error, 'error'), '[^A-Za-z0-9_:.,()'' -]', '', 'g'), 200);
begin
  if n >= 3 then
    perform public.zella_signup_provision_set(p_job, 'number', jsonb_build_object('state', 'failed', 'reason', 'number_search_failed',
      'search', v_s || jsonb_build_object('attempts', n, 'error', v_err, 'next_at', null)));
    update public.signup_provision_jobs set next_run_at = now() where id = p_job;   -- the runner raises the alert now
  else
    perform public.zella_signup_provision_set(p_job, 'number', jsonb_build_object('search',
      v_s || jsonb_build_object('attempts', n, 'error', v_err, 'next_at', now() + case n when 1 then interval '1 minute' else interval '5 minutes' end)));
  end if;
  return jsonb_build_object('job', p_job, 'attempts', n, 'failed', n >= 3);
end $$;

-- 7c. placing: the worker takes approved signup orders (at most 5 a run) and claims each through the number orders' own
-- claim, as the order's approver (the same checks as the Numbers page: the allowance, one main number, never twice);
-- an order another worker took, or one the claim refuses, is skipped with the reason kept on the step
create or replace function public.zella_signup_number_place_claim(p_limit integer default 3) returns jsonb
language plpgsql security definer set search_path = public as $$
declare j public.signup_provision_jobs; v_order uuid; v_out jsonb := '[]'::jsonb; o jsonb;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then
    return v_out;
  end if;
  for j in select x.* from public.signup_provision_jobs x
            where x.status in ('waiting', 'running')
              and exists (select 1 from public.number_orders n where n.idempotency_key = public.zella_signup_number_key(x) and n.status = 'approved')
            order by x.updated_at limit greatest(1, least(coalesce(p_limit, 3), 5)) for update skip locked loop
    select n.id into v_order from public.number_orders n where n.idempotency_key = public.zella_signup_number_key(j);
    begin
      perform public.zella_signup_provision_context(j);
      o := public.zella_number_order_claim(public.zella_signup_provision_actor(j), v_order);
      perform public.zella_signup_provision_context(null);
      v_out := v_out || jsonb_build_object('job', j.id, 'order', o);
    exception when others then
      perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('error',
        left(regexp_replace(sqlerrm, '[^A-Za-z0-9_:. -]', '', 'g'), 120)));
    end;
  end loop;
  return v_out;
end $$;

-- the provider's answer, recorded through the number orders' own finish as the approver; a bought number is the
-- business's main number (the finish assigns it; if not, the Numbers page's own assign, with its Vapi id), and the step is
-- done. Bought but
-- not assigned (the assign refused), or waiting for a check, waits for a person in words; a failed order fails the step
-- (the runner's one alert), and Try again starts a new round
create or replace function public.zella_signup_number_place_finish(p_job uuid, p_order uuid, p_outcome text, p_order_id text,
  p_number_id text, p_vapi_id text, p_error text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare j public.signup_provision_jobs; v_actor uuid; o jsonb; v_code text;
begin
  select * into j from public.signup_provision_jobs where id = p_job for update;
  if j.id is null then raise exception 'NOT_FOUND'; end if;
  if not exists (select 1 from public.number_orders n where n.id = p_order and n.idempotency_key = public.zella_signup_number_key(j)) then
    raise exception 'NOT_FOUND';
  end if;
  v_actor := public.zella_signup_provision_actor(j);
  perform public.zella_signup_provision_context(j);
  o := public.zella_number_order_finish(v_actor, p_order, p_outcome, p_order_id, p_number_id, p_vapi_id, p_error);
  if p_outcome = 'completed' then
    begin
      -- the number orders' own finish assigns a bought number to its business (assigned_number_id); assigned here only
      -- when it didn't (an older finish, or its assign refused)
      if not exists (select 1 from public.business_phone_numbers n where n.business_id = j.business_id and n.e164 = o ->> 'e164') then
        perform public.zella_admin_number_assign(v_actor, j.business_id, o ->> 'e164', nullif(p_vapi_id, ''), 'Main number', null,
          'Signup approved: the business''s first number (D-351)');
      end if;
      perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('state', 'done', 'reason', null, 'error', null, 'at', now()));
    exception when others then
      v_code := left(regexp_replace(sqlerrm, '[^A-Za-z0-9_:. -]', '', 'g'), 120);
      perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('state', 'waiting', 'reason', 'number_assign', 'error', v_code));
    end;
  elsif p_outcome = 'needs_check' then
    perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('state', 'waiting', 'reason', 'number_check'));
    perform public.zella_number_order_check_alert(p_order, p_error);
  elsif p_error like 'This number was taken before it could be bought%'
        and coalesce((select (x ->> 'round')::int from jsonb_array_elements(j.steps) x where x ->> 'key' = 'number'), 0) < 5 then
    -- Telnyx said clearly it wasn't bought because someone else took it: another number is searched for, in a new round
    perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('state', 'waiting', 'reason', 'number_search', 'search', '{}'::jsonb,
      'round', coalesce((select (x ->> 'round')::int from jsonb_array_elements(j.steps) x where x ->> 'key' = 'number'), 0) + 1));
  else
    perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('state', 'failed', 'reason', 'number_order_failed'));
  end if;
  perform public.zella_signup_provision_context(null);
  update public.signup_provision_jobs set next_run_at = now() where id = j.id;
  return o;
end $$;

-- 7e. one purchase, never two (D-356). Telnyx's POST /number_orders has no idempotency key and may answer "pending"; its
-- retries guide says a purchase that got no answer is reconciled first, never repeated (read 22 Dec 2026). Used by both
-- callers (the Numbers page through owner-provision-business, and the number worker; _shared/telnyxNumbers.ts):
--   attempt_start       before the POST: records the order, its number and our reference; only the first caller may send
--   attempt_unresolved  no clear answer: the order stays 'placing', so nothing else is bought for it, and a check is due
--   check_claim/result  the worker's lookups, one at a time per order, after about 1, 2, 4, 8 and then 15 minutes. Not
--                       found is believed only after 30 minutes and 4 clean checks in a row; then the same number is sent
--                       once more, never a third time. An unclear answer, 3 failed lookups in a row or 2 hours still
--                       processing: stop, one urgent alert, a person decides
--   settle              records what was found, as the order's approver (a signup's order through its own finish, 7c)
--   watch               nobody settled it in 3 hours (no worker, or a crash before anything was recorded): a person decides
create or replace function public.zella_number_order_check_alert(p_order uuid, p_error text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.number_orders;
begin
  select * into o from public.number_orders where id = p_order;
  perform public.zella_platform_alert('number_order_unresolved', 'Not sure a phone number was bought',
    left(coalesce(nullif(btrim(p_error), ''), 'Telnyx''s answer never came back'), 250) || '. Look for the order zella-voice-' || p_order::text
      || ' in the Telnyx dashboard, then record what happened on Numbers. Nothing is bought again until then.',
    'urgent', o.business_id, 'number_order_unresolved:' || p_order::text, jsonb_build_object('order_id', p_order));
end $$;

create or replace function public.zella_number_order_attempt_start(p_order uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.number_orders;
begin
  select * into o from public.number_orders where id = p_order for update;
  if o.id is null or o.kind <> 'purchase' or o.status <> 'placing' then raise exception 'NOT_PLACING'; end if;
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then
    raise exception 'SWITCH_OFF';
  end if;
  insert into public.number_order_attempts (order_id, reference, e164, next_check_at)
  values (o.id, 'zella-voice-' || o.id::text, o.e164, now() + interval '2 minutes') on conflict do nothing;
  return jsonb_build_object('send', found);
end $$;

create or replace function public.zella_number_order_attempt_unresolved(p_order uuid, p_error text, p_order_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.number_orders;
begin
  update public.number_order_attempts set provider_order_id = coalesce(left(p_order_id, 100), provider_order_id), last_error = left(p_error, 300),
         next_check_at = now() + interval '1 minute', updated_at = now() where order_id = p_order;
  if not found then raise exception 'NOT_FOUND'; end if;
  update public.number_orders set updated_at = now(), provider_order_id = coalesce(left(p_order_id, 100), provider_order_id),
         error = left(coalesce(nullif(btrim(p_error), ''), 'Telnyx didn''t answer'), 300) || '. Zella Voice is checking Telnyx and won''t send it again until it is sure.'
   where id = p_order and status = 'placing' returning * into o;
  return to_jsonb(o);
end $$;

create or replace function public.zella_number_order_check_claim(p_limit integer default 3) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; v_tok uuid; v_out jsonb := '[]'::jsonb;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then return v_out; end if;
  for r in select a.order_id, a.sends, to_jsonb(o) as ord from public.number_order_attempts a join public.number_orders o on o.id = a.order_id
            where o.status = 'placing' and a.next_check_at <= now() and coalesce(a.lease_until, '-infinity') <= now()
            order by a.next_check_at limit greatest(1, least(coalesce(p_limit, 3), 5)) for update of a skip locked loop
    v_tok := gen_random_uuid();
    update public.number_order_attempts set token = v_tok, lease_until = now() + interval '3 minutes', updated_at = now() where order_id = r.order_id;
    v_out := v_out || jsonb_build_object('order', r.ord, 'token', v_tok, 'sends', r.sends);
  end loop;
  return v_out;
end $$;

create or replace function public.zella_number_order_check_result(p_order uuid, p_token uuid, p_result text, p_error text, p_order_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.number_order_attempts; v_next text := 'wait'; v_why text := nullif(btrim(p_error), '');
begin
  if p_result is null or p_result not in ('pending', 'absent', 'lookup_failed', 'unclear') then raise exception 'BAD_RESULT'; end if;
  select * into a from public.number_order_attempts where order_id = p_order for update;
  if a.order_id is null then raise exception 'NOT_FOUND'; end if;
  if p_token is null or a.token is distinct from p_token
     or not exists (select 1 from public.number_orders where id = p_order and status = 'placing') then raise exception 'CLAIM_LOST'; end if;
  a.checks := a.checks + 1;
  a.provider_order_id := coalesce(left(p_order_id, 100), a.provider_order_id);
  a.absences := case when p_result = 'absent' then a.absences + 1 else 0 end;
  a.failures := case when p_result = 'lookup_failed' then a.failures + 1 else 0 end;
  a.next_check_at := now() + make_interval(mins => least(15, (2 ^ least(a.checks, 4))::int));
  if p_result = 'unclear' then v_next := 'stop';
  elsif p_result = 'lookup_failed' then
    if a.failures >= 3 then v_next := 'stop'; v_why := 'Telnyx couldn''t be asked: ' || coalesce(v_why, 'no answer'); end if;
  elsif p_result = 'pending' then
    if a.last_sent_at <= now() - interval '2 hours' then v_next := 'stop'; v_why := 'Telnyx is still processing the order after 2 hours'; end if;
  elsif a.provider_order_id is not null then
    v_next := 'stop'; v_why := 'Telnyx had the order and doesn''t list it any more';
  elsif a.absences >= 4 and a.last_sent_at <= now() - interval '30 minutes' then
    if a.sends >= 2 then v_next := 'stop'; v_why := 'Telnyx was asked twice and lists no order';
    elsif coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then
      -- recorded as sent before it is, as the first time
      v_next := 'send'; a.sends := 2; a.last_sent_at := now(); a.absences := 0; a.checks := 0; a.next_check_at := now() + interval '2 minutes';
    end if;
  end if;
  update public.number_order_attempts set checks = a.checks, absences = a.absences, failures = a.failures, sends = a.sends, last_sent_at = a.last_sent_at,
         next_check_at = a.next_check_at, provider_order_id = a.provider_order_id, last_error = left(v_why, 300), token = null, lease_until = null, updated_at = now()
   where order_id = p_order;
  if v_next = 'stop' then perform public.zella_number_order_check_alert(p_order, v_why); end if;
  return jsonb_build_object('next', v_next, 'error', case when v_next = 'stop' then left(coalesce(v_why, 'Telnyx''s answer never came back'), 250)
    || '. Look for the order zella-voice-' || p_order::text || ' in the Telnyx dashboard, then record what happened.' end);
end $$;

create or replace function public.zella_number_order_settle(p_order uuid, p_outcome text, p_order_id text, p_number_id text, p_vapi_id text, p_error text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.number_orders; v_job uuid;
begin
  select * into o from public.number_orders where id = p_order;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  select j.id into v_job from public.signup_provision_jobs j where j.business_id = o.business_id and public.zella_signup_number_key(j) = o.idempotency_key;
  if v_job is not null then
    return public.zella_signup_number_place_finish(v_job, p_order, p_outcome, p_order_id, p_number_id, p_vapi_id, p_error);
  end if;
  if p_outcome = 'needs_check' then perform public.zella_number_order_check_alert(p_order, p_error); end if;
  return public.zella_number_order_finish(o.decided_by, p_order, p_outcome, p_order_id, p_number_id, p_vapi_id, p_error);
end $$;

create or replace function public.zella_number_order_watch() returns integer
language plpgsql security definer set search_path = public as $$
declare v_id uuid; n int := 0;
begin
  for v_id in select o.id from public.number_orders o left join public.number_order_attempts a on a.order_id = o.id
               where o.kind = 'purchase' and o.status = 'placing' and coalesce(a.last_sent_at, o.updated_at) <= now() - interval '3 hours'
               order by o.updated_at limit 20 for update of o skip locked loop
    begin
      perform public.zella_number_order_settle(v_id, 'needs_check', null, null, null, 'Nobody could confirm this purchase in 3 hours. Check the Telnyx dashboard, then record what happened.');
      n := n + 1;
    exception when others then   -- its approver is no longer an owner: the alert still goes out
      perform public.zella_number_order_check_alert(v_id, 'Nobody could confirm this purchase in 3 hours');
    end;
  end loop;
  return n;
end $$;

-- 7d. waking the worker: every minute, only with number buying on, the worker's address set (platform setting
-- signup_number_worker_url, https) and its secret in the Vault (zella_signup_number_secret), and only when something is
-- due; the call carries no business data (ARC-9)
create or replace function public.zella_signup_number_worker_check(p_secret text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  select decrypted_secret into v from vault.decrypted_secrets where name = 'zella_signup_number_secret' limit 1;
  return v is not null and length(v) >= 32 and p_secret is not null and p_secret = v;
end $$;

create or replace function public.zella_dispatch_signup_number() returns text
language plpgsql security definer set search_path = public as $$
declare v_url text := nullif(trim(coalesce((select value #>> '{}' from public.platform_settings where key = 'signup_number_worker_url'), '')), '');
  v_secret text;
begin
  perform public.zella_number_order_watch();   -- database only: a purchase nobody settled goes to a person, whatever is set up (7e)
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then return 'switch_off'; end if;
  if v_url is null or v_url !~ '^https://' then return 'not_set_up'; end if;
  if to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then return 'no_net'; end if;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_signup_number_secret' limit 1;
  if v_secret is null then return 'no_secret'; end if;
  if not exists (select 1 from public.signup_provision_jobs j, jsonb_array_elements(j.steps) x
                  where j.status in ('waiting', 'running') and x ->> 'key' = 'number'
                    and ((x ->> 'reason' = 'number_search' and coalesce((x #>> '{search,next_at}')::timestamptz, '-infinity') <= now()
                          and coalesce((x #>> '{search,lease_until}')::timestamptz, '-infinity') <= now())
                         or exists (select 1 from public.number_orders n where n.idempotency_key = public.zella_signup_number_key(j) and n.status = 'approved')))
     and not exists (select 1 from public.number_order_attempts a join public.number_orders o on o.id = a.order_id
                      where o.status = 'placing' and a.next_check_at <= now() and coalesce(a.lease_until, '-infinity') <= now()) then
    return 'nothing_due';
  end if;
  execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := 5000)'
    using v_url, '{"task": "numbers"}'::jsonb, jsonb_build_object('Content-Type', 'application/json', 'X-Zella-Secret', v_secret);
  return 'called';
end $$;

-- 8. the runner: due jobs, one worker each (SKIP LOCKED); every minute
create or replace function public.zella_signup_provision_sweep(p_limit integer default 20) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_id uuid; n int := 0;
begin
  for v_id in select id from public.signup_provision_jobs where status in ('waiting', 'running') and next_run_at <= now()
               order by next_run_at limit greatest(1, least(coalesce(p_limit, 20), 100)) for update skip locked loop
    perform public.zella_signup_provision_tick(v_id);
    n := n + 1;
  end loop;
  return jsonb_build_object('ran', n);
end $$;

-- 9. the admin's view of one sign-up's setting up (businesses.view): every step with its state in words
create or replace function public.zella_admin_signup_provision(p_app uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare j public.signup_provision_jobs;
begin
  if not public.zella_admin_can('businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  select * into j from public.signup_provision_jobs where application_id = p_app;
  if j.id is null then return jsonb_build_object('job', null, 'steps', '[]'::jsonb); end if;
  -- who approved, in words: an automatic approval is Zella Voice's own, never a person's name (D-356)
  return jsonb_build_object('job', j.id, 'status', j.status, 'updated_at', j.updated_at, 'can_retry', public.zella_admin_can('businesses.manage'),
    'business_id', j.business_id, 'automatic', j.approved_by is null,
    'approved_by_words', case when j.approved_by is null then 'Approved automatically by Zella Voice automatic approval' end,
    'rules_passed', case when j.approved_by is null then (select jsonb_array_length(l.new_data -> 'rules') from public.audit_logs l
                       where l.action = 'signup.auto_approved' and l.entity_id = j.application_id and jsonb_typeof(l.new_data -> 'rules') = 'array'
                       order by l.created_at desc limit 1) end,
    'steps', (select jsonb_agg(jsonb_build_object('key', x ->> 'key', 'state', x ->> 'state', 'attempts', coalesce((x ->> 'attempts')::int, 0),
                'words', public.zella_signup_provision_words(x ->> 'key', x ->> 'state', x ->> 'reason'),
                'retry', x ->> 'state' = 'failed' or (x ->> 'key' = 'number' and x ->> 'reason' = 'no_number_found'),
                'action', case when x ->> 'key' = 'number' and x ->> 'reason' in ('no_number_found', 'number_assign') then 'pick_number' end) order by o)
               from jsonb_array_elements(j.steps) with ordinality t(x, o)));
end $$;

-- 10. Try again on a failed step (businesses.manage), audited; the runner picks it up on its next pass
create or replace function public.zella_admin_signup_provision_retry(p_app uuid, p_step text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare j public.signup_provision_jobs;
begin
  if not public.zella_admin_can('businesses.manage') then raise exception 'NOT_ALLOWED'; end if;
  select * into j from public.signup_provision_jobs where application_id = p_app for update;
  if j.id is null then raise exception 'NOT_FOUND'; end if;
  -- a failed step, or a number search that found nothing (Search again): back to waiting
  if not exists (select 1 from jsonb_array_elements(j.steps) x where x ->> 'key' = p_step
                   and (x ->> 'state' = 'failed' or (x ->> 'key' = 'number' and x ->> 'reason' = 'no_number_found'))) then
    raise exception 'NOT_FAILED';
  end if;
  perform public.zella_signup_provision_set(j.id, p_step, '{"state": "waiting", "reason": null, "attempts": 0, "next_at": null}');
  -- the number: a new search (and a new order round, so a dead order never blocks the next one)
  if p_step = 'number' then
    perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('search', '{}'::jsonb, 'error', null,
      'round', coalesce((select (x ->> 'round')::int from jsonb_array_elements(j.steps) x where x ->> 'key' = 'number'), 0) + 1));
  end if;
  update public.signup_provision_jobs set status = 'running', next_run_at = now(), alerted_steps = array_remove(alerted_steps, p_step) where id = j.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (j.business_id, auth.uid(), 'signup.provision_retried', 'signup_provision_job', j.id, jsonb_build_object('step', p_step));
  -- the runner (server, no person's session: the saves refuse one) picks it up within a minute
  return public.zella_admin_signup_provision(p_app);
end $$;

-- 10a. the Numbers page's list (replaced, production's version archived first): a signup's first number ordered by an
-- automatic approval shows "Zella Voice automatic approval" as who asked and decided, never a person (D-356)
CREATE OR REPLACE FUNCTION public.zella_number_orders_list(p_actor uuid, p_limit integer DEFAULT 50, p_business uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_approver boolean := public.zella_platform_is_approver(p_actor);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  if p_business is not null and not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  -- with a business, only its orders (newest first, the same limit); without one, the newest of all, as before
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kind', o.kind, 'e164', o.e164, 'business_id', o.business_id,
      'business_name', b.name, 'status', o.status, 'requested_by', o.requested_by, 'requested_by_email', case when o.request_reason like 'Signup approved automatically:%' then 'Zella Voice automatic approval' else ru.email end, 'request_reason', o.request_reason,
      'decided_by_email', case when o.decision_reason like 'Approved automatically with the signup%' then 'Zella Voice automatic approval' else du.email end, 'decided_at', o.decided_at, 'decision_reason', o.decision_reason, 'provider_order_id', o.provider_order_id,
      'provider_number_id', o.provider_number_id, 'vapi_phone_number_id', o.vapi_phone_number_id, 'error', o.error,
      'created_at', o.created_at, 'updated_at', o.updated_at,
      'can_decide', v_approver and o.status = 'requested' and o.requested_by <> p_actor,
      'can_resolve', v_approver and o.status = 'needs_check',
      'waiting_hours', case when o.status = 'requested' then floor(extract(epoch from now() - o.created_at) / 3600)::int end,
      'reminded_at', o.reminded_at, 'purpose', o.purpose, 'automatic', o.request_reason like 'Signup approved automatically:%') order by o.created_at desc)
    from (select * from public.number_orders x where p_business is null or x.business_id = p_business
           order by x.created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) o
    left join public.businesses b on b.id = o.business_id
    left join auth.users ru on ru.id = o.requested_by
    left join auth.users du on du.id = o.decided_by), '[]'::jsonb);
end $function$;

-- 10b. the number worker's address, empty until the owner sets it (recorded so the rollback removes only what this made)
do $$ begin
  if not exists (select 1 from public.platform_settings where key = 'signup_number_worker_url') then
    insert into public.platform_settings (key, value) values ('signup_number_worker_url', '""'::jsonb);
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_signup_provision', 'created: setting signup_number_worker_url', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

-- 11. the cron jobs, recorded so the rollback removes only what this file made
do $$
declare v_id bigint;
begin
  if to_regnamespace('cron') is null then return; end if;
  if not exists (select 1 from cron.job where jobname = 'zella_signup_provision_sweep') then
    v_id := cron.schedule('zella_signup_provision_sweep', '* * * * *', 'select public.zella_signup_provision_sweep()');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_signup_provision', 'created: cron zella_signup_provision_sweep', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
  if not exists (select 1 from cron.job where jobname = 'zella_signup_number_worker') then
    v_id := cron.schedule('zella_signup_number_worker', '* * * * *', 'select public.zella_dispatch_signup_number()');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_signup_provision', 'created: cron zella_signup_number_worker', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

-- grants: the runner is server only; the two admin functions are for signed in admins (they check themselves)
do $$
declare f text;
begin
  foreach f in array array['zella_signup_setup_inputs(uuid)', 'zella_signup_provision_actor(public.signup_provision_jobs)',
      'zella_signup_provision_set(uuid,text,jsonb)', 'zella_signup_provision_draft(public.signup_provision_jobs)',
      'zella_signup_provision_words(text,text,text)', 'zella_signup_provision_tick(uuid)', 'zella_signup_provision_sweep(integer)',
      'zella_signup_week_problem(jsonb)', 'zella_signup_automation_inputs(uuid)', 'zella_signup_owner_seat(public.signup_provision_jobs)',
      'zella_signup_number_order(uuid,text,text,text)',
      'zella_signup_provision_context(signup_provision_jobs)',
      'zella_audit_system_actor_trg()',
      'zella_signup_number_key(signup_provision_jobs)',
      'zella_signup_area_code(signup_applications)',
      'zella_signup_number_claim(integer)',
      'zella_signup_number_search_of(uuid,uuid)',
      'zella_signup_number_found(uuid,uuid,text,text,text)',
      'zella_signup_number_none(uuid,uuid,jsonb)',
      'zella_signup_number_error(uuid,uuid,text)',
      'zella_signup_number_place_claim(integer)',
      'zella_signup_number_place_finish(uuid,uuid,text,text,text,text,text)',
      'zella_signup_number_worker_check(text)',
      'zella_number_order_check_alert(uuid,text)',
      'zella_number_order_attempt_start(uuid)',
      'zella_number_order_attempt_unresolved(uuid,text,text)',
      'zella_number_order_check_claim(integer)',
      'zella_number_order_check_result(uuid,uuid,text,text,text)',
      'zella_number_order_settle(uuid,text,text,text,text,text)',
      'zella_number_order_watch()',
      'zella_dispatch_signup_number()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_admin_signup_provision(uuid)', 'zella_admin_signup_provision_retry(uuid,text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

-- record this file's versions (the guard above and the rollback compare against them)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_signup_provision', s, 'owned by this migration', md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_signup_setup_inputs(uuid)', 'public.zella_signup_provision_actor(public.signup_provision_jobs)',
    'public.zella_signup_provision_set(uuid,text,jsonb)', 'public.zella_signup_provision_draft(public.signup_provision_jobs)',
    'public.zella_signup_provision_words(text,text,text)', 'public.zella_signup_provision_tick(uuid)',
    'public.zella_signup_provision_sweep(integer)', 'public.zella_admin_signup_provision(uuid)',
    'public.zella_admin_signup_provision_retry(uuid,text)', 'public.zella_signup_week_problem(jsonb)',
    'public.zella_signup_automation_inputs(uuid)', 'public.zella_signup_owner_seat(public.signup_provision_jobs)',
    'public.zella_signup_number_order(uuid,text,text,text)',
    'public.zella_signup_provision_context(public.signup_provision_jobs)',
    'public.zella_audit_system_actor_trg()',
    'public.zella_signup_number_key(public.signup_provision_jobs)',
    'public.zella_signup_area_code(public.signup_applications)',
    'public.zella_signup_number_claim(integer)',
    'public.zella_signup_number_search_of(uuid,uuid)',
    'public.zella_signup_number_found(uuid,uuid,text,text,text)',
    'public.zella_signup_number_none(uuid,uuid,jsonb)',
    'public.zella_signup_number_error(uuid,uuid,text)',
    'public.zella_signup_number_place_claim(integer)',
    'public.zella_signup_number_place_finish(uuid,uuid,text,text,text,text,text)',
    'public.zella_signup_number_worker_check(text)',
    'public.zella_number_order_check_alert(uuid,text)',
    'public.zella_number_order_attempt_start(uuid)',
    'public.zella_number_order_attempt_unresolved(uuid,text,text)',
    'public.zella_number_order_check_claim(integer)',
    'public.zella_number_order_check_result(uuid,uuid,text,text,text)',
    'public.zella_number_order_settle(uuid,text,text,text,text,text)',
    'public.zella_number_order_watch()',
    'public.zella_dispatch_signup_number()']) s
on conflict (migration, signature) do update set definition_md5 = excluded.definition_md5
  where public.zella_function_archive.definition = 'owned by this migration';
-- after: every function is exactly this file's version (the replaced one too)
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_setup_inputs(uuid)": "27cbaf40562ef9a878c00709dc55e391",
    "public.zella_signup_provision_actor(public.signup_provision_jobs)": "f7047096d65f8694c3cd64109873c33c",
    "public.zella_signup_provision_set(uuid,text,jsonb)": "a0a42533c7bd4e00530d1e54b0de6b08",
    "public.zella_signup_provision_draft(public.signup_provision_jobs)": "4856fb1e601595727156a4f9f555c5f3",
    "public.zella_signup_provision_words(text,text,text)": "3381c5724508ac13409280a01ba885b8",
    "public.zella_signup_provision_tick(uuid)": "798b0cbe1dbefca2632136a747d61ca6",
    "public.zella_signup_provision_sweep(integer)": "d36c18cce613b412bf67473880a6b4f6",
    "public.zella_admin_signup_provision(uuid)": "bbb7b5082cb01a63273da66f6894e422",
    "public.zella_admin_signup_provision_retry(uuid,text)": "93d88b369c5b248cff18d99d0abb1193",
    "public.zella_signup_week_problem(jsonb)": "d6f91a323515c6e9e5ceca3886501d69",
    "public.zella_signup_automation_inputs(uuid)": "fa116695e53b09a015ac731d9f11735e",
    "public.zella_signup_owner_seat(public.signup_provision_jobs)": "6977260d47fd98f7d96b217a1eeaf62f",
    "public.zella_signup_number_order(uuid,text,text,text)": "46603ee4ff12c6a85d3046c46d0eefcd",
    "public.zella_signup_provision_context(public.signup_provision_jobs)": "cbd7b8d8edbe2fd644cc768019663d6e",
    "public.zella_audit_system_actor_trg()": "5dfb974104ae830089a44ff3f4198762",
    "public.zella_signup_number_key(public.signup_provision_jobs)": "cb7254eae4969e3621a0fce4adcd0c83",
    "public.zella_signup_area_code(public.signup_applications)": "05965bc36329e9b868f78c903bd15734",
    "public.zella_signup_number_claim(integer)": "7963b0287f2816cc39d7b60a4603b933",
    "public.zella_signup_number_search_of(uuid,uuid)": "871da5d90fc511ac9c9bea6791a9b254",
    "public.zella_signup_number_found(uuid,uuid,text,text,text)": "922f411a31678395d348e2bbc1d34d5f",
    "public.zella_signup_number_none(uuid,uuid,jsonb)": "999c2443ad9ea1a80706418b87fddbfb",
    "public.zella_signup_number_error(uuid,uuid,text)": "3f4a43cd03b090e750b5b198ddb789bb",
    "public.zella_signup_number_place_claim(integer)": "64d3ad9f60eba063cc8b596892e3abb0",
    "public.zella_signup_number_place_finish(uuid,uuid,text,text,text,text,text)": "061977cbd07aa03ea9975aa02ca05b16",
    "public.zella_signup_number_worker_check(text)": "7bc75f865aeb65814e46579c0f24a752",
    "public.zella_number_order_check_alert(uuid,text)": "85fe15ef0f7432f5ca910e9678a42acd",
    "public.zella_number_order_attempt_start(uuid)": "1bce624c527576e5312898828236b128",
    "public.zella_number_order_attempt_unresolved(uuid,text,text)": "ef65fc9f8a0bf2d19e9037dc0a5cd84d",
    "public.zella_number_order_check_claim(integer)": "f444403b85beab2d04b013da2efef231",
    "public.zella_number_order_check_result(uuid,uuid,text,text,text)": "b9f6b139cec0d7857c129a62f7e0cc65",
    "public.zella_number_order_settle(uuid,text,text,text,text,text)": "8f530674759b0b1015b54be1477eeb41",
    "public.zella_number_order_watch()": "14fe33aa957e638c863f6302e467b60c",
    "public.zella_dispatch_signup_number()": "1330f5cd163a5a64cd089891aae7f843",
    "public.zella_signup_teach_save(text,jsonb,boolean)": "41a038df306de44d990f650bf120cc4e",
    "public.zella_number_orders_list(uuid,integer,uuid)": "f6aeac4f964861248a3c2eaf34865a47"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(to_regprocedure(f.key))) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.key;
    end if;
  end loop;
end $$;
commit;
