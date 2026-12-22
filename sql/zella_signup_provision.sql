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
-- Adds: signup_provision_jobs.next_run_at and .alerted_steps; zella_signup_week_problem(jsonb),
-- zella_signup_automation_inputs(uuid), zella_signup_owner_seat(public.signup_provision_jobs),
-- zella_signup_number_order(uuid,text); zella_signup_setup_inputs(uuid),
-- zella_signup_provision_actor(public.signup_provision_jobs), zella_signup_provision_set(uuid,text,jsonb),
-- zella_signup_provision_draft(public.signup_provision_jobs), zella_signup_provision_tick(uuid),
-- zella_signup_provision_sweep(integer), zella_signup_provision_words(text,text,text), zella_admin_signup_provision(uuid),
-- zella_admin_signup_provision_retry(uuid,text); the cron job zella_signup_provision_sweep. Replaces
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
    "public.zella_signup_provision_actor(public.signup_provision_jobs)": "1bfb46e3cfe389c5bc5d92bb954f72cd",
    "public.zella_signup_provision_set(uuid,text,jsonb)": "a0a42533c7bd4e00530d1e54b0de6b08",
    "public.zella_signup_provision_draft(public.signup_provision_jobs)": "02c4c8769e952aa515a3b2ef41f65ff8",
    "public.zella_signup_provision_words(text,text,text)": "125e8251e37438273a1eaacf050791b0",
    "public.zella_signup_provision_tick(uuid)": "ce2f6b576717fe9f0a2853d304b3c9a1",
    "public.zella_signup_provision_sweep(integer)": "d36c18cce613b412bf67473880a6b4f6",
    "public.zella_admin_signup_provision(uuid)": "75cf6a60ded3c862892c0b6a6937e5e6",
    "public.zella_admin_signup_provision_retry(uuid,text)": "f41bcad0265a7820498e7a10d7e0c10b",
    "public.zella_signup_week_problem(jsonb)": "d6f91a323515c6e9e5ceca3886501d69",
    "public.zella_signup_automation_inputs(uuid)": "fa116695e53b09a015ac731d9f11735e",
    "public.zella_signup_owner_seat(public.signup_provision_jobs)": "6977260d47fd98f7d96b217a1eeaf62f",
    "public.zella_signup_number_order(uuid,text)": "841af93653f2b8902b1281ad8a7fde10"
  }';
  -- replaced: production's version (sql/zella_signup_hold.sql, read only on 22 Dec 2026) and this file's
  replaced constant jsonb := '{
    "public.zella_signup_teach_save(text,jsonb,boolean)": ["8122306fe4de648ce172893902980554", "41a038df306de44d990f650bf120cc4e"]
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
  from (values ('public.zella_signup_teach_save(text,jsonb,boolean)', '8122306fe4de648ce172893902980554')) s(sig, want)
 where md5(pg_get_functiondef(s.sig::regprocedure)) = s.want
on conflict (migration, signature) do nothing;

-- 1. the job's runner columns (expand only)
alter table public.signup_provision_jobs add column if not exists next_run_at timestamptz not null default now();
alter table public.signup_provision_jobs add column if not exists alerted_steps text[] not null default '{}';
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
      order by r.decided_at desc nulls last limit 1))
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
    -- number: done once the business has its main number; behind number_orders_enabled; a person picks and approves it
    if st #>> '{number,state}' <> 'done' then
      if a.phone_choice is null then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "no_phone_choice"}');
      elsif public.zella_business_has_main_number(j.business_id) then
        perform public.zella_signup_provision_set(j.id, 'number', jsonb_build_object('state', 'done', 'reason', null, 'at', now()));
      elsif not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "switch:number_orders_enabled"}');
      elsif exists (select 1 from public.number_orders o where o.business_id = j.business_id and o.kind = 'purchase' and coalesce(o.purpose, 'main') = 'main'
                      and o.status in ('requested', 'approved', 'placing', 'needs_check', 'completed')) then
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "number_buying"}');
      else
        -- the number worker finds one in the area code and orders it with zella_signup_number_order (approved with the signup)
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
-- number worker once it has found a number in the chosen area code; server only. Only while number buying is on (NN-3),
-- for an approved signup whose draft step is done. The order is asked for through zella_number_order_request, as the
-- person who approved the signup (the actor), with one key per job, so a second call, a retry or a second worker gets the
-- same order and a different number for the same job is refused (KEY_REUSED): never two numbers. A new order is approved
-- at once as that person: for a signup's first number the signup's approval is the number's approval, replacing AP4's
-- second person for this one case (D-351); the allowance and one main number rules of zella_number_order_decide still
-- apply. Audited as an approval with the signup. The existing number worker places it.
create or replace function public.zella_signup_number_order(p_job uuid, p_e164 text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare j public.signup_provision_jobs; a public.signup_applications; v_actor uuid; r jsonb; o public.number_orders;
  v_e164 text := regexp_replace(coalesce(p_e164, ''), '[\s()-]', '', 'g');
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
  if a.phone_choice = 'new' and a.reserved_area_code is not null and v_e164 !~ ('^\+1' || a.reserved_area_code || '[0-9]{7}$') then
    raise exception 'AREA_CODE_MISMATCH';
  end if;
  v_actor := public.zella_signup_provision_actor(j);
  if v_actor is null then raise exception 'NO_ACTOR'; end if;
  r := public.zella_number_order_request(v_actor, 'purchase', v_e164, j.business_id, null,
         'Signup approved: the business''s first number (D-351)', md5('zella_signup_number:' || j.id::text)::uuid, 'main');
  select * into o from public.number_orders where id = (r ->> 'id')::uuid for update;
  if o.status = 'requested' then
    if not public.zella_number_order_fits(o.business_id, o.id) then raise exception 'PHONE_NUMBER_LIMIT_REACHED'; end if;
    if public.zella_business_has_main_number(o.business_id) then raise exception 'BUSINESS_HAS_MAIN_NUMBER'; end if;
    update public.number_orders set status = 'approved', decided_by = v_actor, decided_at = now(),
           decision_reason = 'Approved with the signup (D-351)', updated_at = now()
     where id = o.id returning * into o;
    perform public.zella_actor_audit(v_actor, 'telephony.number_order_approved', 'number_order', o.id, o.business_id,
      jsonb_build_object('status', 'requested'),
      jsonb_build_object('status', o.status, 'kind', o.kind, 'e164', o.e164, 'reason', o.decision_reason, 'with_signup', a.id));
  end if;
  perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "number_buying"}');
  return jsonb_build_object('order', o.id, 'status', o.status, 'repeated', coalesce((r ->> 'repeated')::boolean, false));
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
  return jsonb_build_object('job', j.id, 'status', j.status, 'updated_at', j.updated_at, 'can_retry', public.zella_admin_can('businesses.manage'),
    'steps', (select jsonb_agg(jsonb_build_object('key', x ->> 'key', 'state', x ->> 'state', 'attempts', coalesce((x ->> 'attempts')::int, 0),
                'words', public.zella_signup_provision_words(x ->> 'key', x ->> 'state', x ->> 'reason'),
                'retry', x ->> 'state' = 'failed') order by o)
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
  if not exists (select 1 from jsonb_array_elements(j.steps) x where x ->> 'key' = p_step and x ->> 'state' = 'failed') then
    raise exception 'NOT_FAILED';
  end if;
  perform public.zella_signup_provision_set(j.id, p_step, '{"state": "waiting", "reason": null, "attempts": 0, "next_at": null}');
  update public.signup_provision_jobs set status = 'running', next_run_at = now(), alerted_steps = array_remove(alerted_steps, p_step) where id = j.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (j.business_id, auth.uid(), 'signup.provision_retried', 'signup_provision_job', j.id, jsonb_build_object('step', p_step));
  -- the runner (server, no person's session: the saves refuse one) picks it up within a minute
  return public.zella_admin_signup_provision(p_app);
end $$;

-- 11. the cron job, recorded so the rollback removes only what this file made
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
end $$;

-- grants: the runner is server only; the two admin functions are for signed in admins (they check themselves)
do $$
declare f text;
begin
  foreach f in array array['zella_signup_setup_inputs(uuid)', 'zella_signup_provision_actor(public.signup_provision_jobs)',
      'zella_signup_provision_set(uuid,text,jsonb)', 'zella_signup_provision_draft(public.signup_provision_jobs)',
      'zella_signup_provision_words(text,text,text)', 'zella_signup_provision_tick(uuid)', 'zella_signup_provision_sweep(integer)',
      'zella_signup_week_problem(jsonb)', 'zella_signup_automation_inputs(uuid)', 'zella_signup_owner_seat(public.signup_provision_jobs)',
      'zella_signup_number_order(uuid,text)'] loop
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
    'public.zella_signup_number_order(uuid,text)']) s
on conflict (migration, signature) do update set definition_md5 = excluded.definition_md5
  where public.zella_function_archive.definition = 'owned by this migration';
-- after: every function is exactly this file's version (the replaced one too)
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_setup_inputs(uuid)": "27cbaf40562ef9a878c00709dc55e391",
    "public.zella_signup_provision_actor(public.signup_provision_jobs)": "1bfb46e3cfe389c5bc5d92bb954f72cd",
    "public.zella_signup_provision_set(uuid,text,jsonb)": "a0a42533c7bd4e00530d1e54b0de6b08",
    "public.zella_signup_provision_draft(public.signup_provision_jobs)": "02c4c8769e952aa515a3b2ef41f65ff8",
    "public.zella_signup_provision_words(text,text,text)": "125e8251e37438273a1eaacf050791b0",
    "public.zella_signup_provision_tick(uuid)": "ce2f6b576717fe9f0a2853d304b3c9a1",
    "public.zella_signup_provision_sweep(integer)": "d36c18cce613b412bf67473880a6b4f6",
    "public.zella_admin_signup_provision(uuid)": "75cf6a60ded3c862892c0b6a6937e5e6",
    "public.zella_admin_signup_provision_retry(uuid,text)": "f41bcad0265a7820498e7a10d7e0c10b",
    "public.zella_signup_week_problem(jsonb)": "d6f91a323515c6e9e5ceca3886501d69",
    "public.zella_signup_automation_inputs(uuid)": "fa116695e53b09a015ac731d9f11735e",
    "public.zella_signup_owner_seat(public.signup_provision_jobs)": "6977260d47fd98f7d96b217a1eeaf62f",
    "public.zella_signup_number_order(uuid,text)": "841af93653f2b8902b1281ad8a7fde10",
    "public.zella_signup_teach_save(text,jsonb,boolean)": "41a038df306de44d990f650bf120cc4e"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(to_regprocedure(f.key))) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.key;
    end if;
  end loop;
end $$;
commit;
