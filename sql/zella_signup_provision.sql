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
--                  number_orders_enabled (off: "Waiting for number buying to be turned on"); on, a person picks and
--                  approves the number on Numbers (number orders stay two people, AP4); never bought here (NN-3).
--   receptionist   behind dedicated_receptionist_live: asks the existing receptionist sync for the business's own
--                  receptionist (zella_assistant_mark_wanted); the voice provider is reached only by the sync worker.
--   number_link    done when the number and the receptionist are both connected (the sync links them).
--   texting        10DLC registration: not part of provisioning, a "Finish setting up" card after approval (hook only).
--   automations    a "Finish setting up" card: the business reviews its industry's defaults there.
--   welcome_email  A1 was recorded by the capture; sent only while email_live is on.
--   go_live_checks waits for the steps above, then a person runs the existing go live checks (REQ-LC-14). The business
--                  is never made live here and never calls, texts or emails a customer (BIZ-9).
-- Failures: a step that raises is tried again after 1, 5 and 15 minutes; the third failure marks it failed and raises one
-- urgent alert for the owners (signup_provision_failed, one per job and step). Retry (zella_admin_signup_provision_retry,
-- businesses.manage, audited) puts it back. The runner (zella_signup_provision_sweep, every minute) takes due jobs with
-- FOR UPDATE SKIP LOCKED, so two workers never run one job. The saves need an actor (zella_setup_save_authorize): the
-- person who approved, or for an automatic approval the owner who switched signup_auto_approve_live on (D-351).
-- Adds: signup_provision_jobs.next_run_at and .alerted_steps; zella_signup_setup_inputs(uuid),
-- zella_signup_provision_actor(public.signup_provision_jobs), zella_signup_provision_set(uuid,text,jsonb),
-- zella_signup_provision_draft(public.signup_provision_jobs), zella_signup_provision_tick(uuid),
-- zella_signup_provision_sweep(integer), zella_signup_provision_words(text,text,text), zella_admin_signup_provision(uuid),
-- zella_admin_signup_provision_retry(uuid,text); the cron job zella_signup_provision_sweep. Replaces nothing.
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
    "public.zella_signup_setup_inputs(uuid)": "8394c162ccc89eb908f7ae8a0adae587",
    "public.zella_signup_provision_actor(public.signup_provision_jobs)": "1bfb46e3cfe389c5bc5d92bb954f72cd",
    "public.zella_signup_provision_set(uuid,text,jsonb)": "a0a42533c7bd4e00530d1e54b0de6b08",
    "public.zella_signup_provision_draft(public.signup_provision_jobs)": "86b35e4a511eb8e500b1db773d5806e9",
    "public.zella_signup_provision_words(text,text,text)": "aab6a351fde474e9fa752b03d47a7255",
    "public.zella_signup_provision_tick(uuid)": "0b639181154bfc500801565c7ffc0101",
    "public.zella_signup_provision_sweep(integer)": "d36c18cce613b412bf67473880a6b4f6",
    "public.zella_admin_signup_provision(uuid)": "75cf6a60ded3c862892c0b6a6937e5e6",
    "public.zella_admin_signup_provision_retry(uuid,text)": "f41bcad0265a7820498e7a10d7e0c10b"
  }';
begin
  -- what this file builds on: the sign-up chain and Create Business's saves (production, read only, 22 Dec 2026)
  if to_regclass('public.signup_provision_jobs') is null or to_regclass('public.signup_applications') is null
     or to_regprocedure('public.zella_signup_provision_start(public.signup_applications,text,uuid)') is null
     or to_regprocedure('public.zella_signup_job_step(uuid,text,text)') is null
     or to_regprocedure('public.zella_setup_save_business(uuid,uuid,jsonb,uuid,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_owner(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_receptionist(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setup_save_integrations(uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_assistant_mark_wanted(uuid)') is null
     or to_regprocedure('public.zella_business_has_main_number(uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_admin_can(text)') is null
     or to_regclass('public.live_switch_requests') is null then
    raise exception 'VERSION_MISMATCH: the sign-up chain or the setup saves this file builds on are missing';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(to_regprocedure(f.key))) <> f.value then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s (md5 %)', f.key, md5(pg_get_functiondef(to_regprocedure(f.key)));
    end if;
  end loop;
end $$;

-- 1. the job's runner columns (expand only)
alter table public.signup_provision_jobs add column if not exists next_run_at timestamptz not null default now();
alter table public.signup_provision_jobs add column if not exists alerted_steps text[] not null default '{}';
create index if not exists signup_provision_jobs_due on public.signup_provision_jobs (next_run_at) where status in ('waiting', 'running');

-- 2. the sign-up's answers as Create Business's save inputs: exactly what owner-provision-business sends for the setup
-- wizard (index.ts saveBusiness, saveOwner, saveReceptionist, saveIntegrations; onboarding.ts saveOperations), the
-- wizard's own defaults where sign-up asks nothing (web/src/wizard/setupData.js emptySetup). Server only.
create or replace function public.zella_signup_setup_inputs(p_app uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; b public.businesses; u record; t jsonb; v jsonb; v_lang text; v_faqs jsonb; v_area text;
  v_emerg text; v_name text; v_mode text; v_when text;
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
    -- the hours card is words ("Monday to Friday", "8:00 AM to 6:00 PM"): kept as Ava's words, no opening times are
    -- guessed from them (the business sets them on Hours and services; D-351)
    'operations', jsonb_build_object('hours', '[]'::jsonb,
      'setup', jsonb_build_object('details', '[]'::jsonb, 'booking', jsonb_build_object('default_minutes', 30, 'buffer_minutes', 0,
        'min_notice_hours', 2, 'max_days_ahead', 60, 'arrival_window_minutes', 0), 'appointments', true),
      'about', '',
      'knowledge', jsonb_build_object('about', '',
        'hours', jsonb_build_object('mon', '{"not_set": true}'::jsonb, 'tue', '{"not_set": true}'::jsonb, 'wed', '{"not_set": true}'::jsonb,
          'thu', '{"not_set": true}'::jsonb, 'fri', '{"not_set": true}'::jsonb, 'sat', '{"not_set": true}'::jsonb, 'sun', '{"not_set": true}'::jsonb),
        'hours_words', (select coalesce(jsonb_agg(jsonb_build_object('days', btrim(x ->> 'days'), 'hours', btrim(x ->> 'hours'))), '[]'::jsonb)
                          from jsonb_array_elements(coalesce(t #> '{hours,content,items}', '[]'::jsonb)) x
                         where coalesce(btrim(x ->> 'days'), '') <> '' or coalesce(btrim(x ->> 'hours'), '') <> ''),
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
    when p_reason = 'number_pick' then 'A person picks and approves the number on Numbers'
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
      else
        perform public.zella_signup_provision_set(j.id, 'number', '{"state": "waiting", "reason": "number_pick"}');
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
    perform public.zella_signup_provision_set(j.id, 'automations', '{"state": "later", "reason": "finish_setting_up"}');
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
      'zella_signup_provision_words(text,text,text)', 'zella_signup_provision_tick(uuid)', 'zella_signup_provision_sweep(integer)'] loop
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
    'public.zella_admin_signup_provision_retry(uuid,text)']) s
on conflict (migration, signature) do update set definition_md5 = excluded.definition_md5
  where public.zella_function_archive.definition = 'owned by this migration';
-- after: every function is exactly this file's version
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_setup_inputs(uuid)": "8394c162ccc89eb908f7ae8a0adae587",
    "public.zella_signup_provision_actor(public.signup_provision_jobs)": "1bfb46e3cfe389c5bc5d92bb954f72cd",
    "public.zella_signup_provision_set(uuid,text,jsonb)": "a0a42533c7bd4e00530d1e54b0de6b08",
    "public.zella_signup_provision_draft(public.signup_provision_jobs)": "86b35e4a511eb8e500b1db773d5806e9",
    "public.zella_signup_provision_words(text,text,text)": "aab6a351fde474e9fa752b03d47a7255",
    "public.zella_signup_provision_tick(uuid)": "0b639181154bfc500801565c7ffc0101",
    "public.zella_signup_provision_sweep(integer)": "d36c18cce613b412bf67473880a6b4f6",
    "public.zella_admin_signup_provision(uuid)": "75cf6a60ded3c862892c0b6a6937e5e6",
    "public.zella_admin_signup_provision_retry(uuid,text)": "f41bcad0265a7820498e7a10d7e0c10b"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(to_regprocedure(f.key))) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.key;
    end if;
  end loop;
end $$;
commit;
