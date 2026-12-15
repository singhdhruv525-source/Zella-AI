-- Zella Voice: call recording and transcripts follow each business's plan, with the opening the owner approved
-- (owner, 14 Dec 2026, D-294; PRV-2, PRV-4, AI-7, AI-8, COM-7, BIL-8, P3, P5).
--   1. zella_recording_in_plan(business) (new, server only): the plan includes "Call recordings and transcripts"
--      (pricing_addon_plans 'included' for the business's own plan and price list: Nova, Apex, Custom), or the add-on is
--      active (Core, $19 a month). No plan, a chosen add-on not yet active, or a move to Core without the add-on = false.
--      A downgrade needs nothing else: the next call reads the new plan.
--   2. zella_recording_effective(business) (replaced): the owner's legal approval (unchanged) and the plan (1) and the
--      business's own choice, which defaults to on, and to off for a sensitive industry (industries.sensitive:
--      healthcare, dental, legal, financial services). The team's choice per business (zella_recording_policy_set)
--      overrides the default either way, but never turns on what the plan doesn't include. And (owner, 14 Dec 2026)
--      saved wording for every language the receptionist really speaks for the business (the opening's language and the
--      languages zella_business_language_plan gives it, within the plan's allowance, by base code;
--      zella_recording_disclosure_gaps, new, server only): English needs the English wording, Spanish the
--      Spanish wording, and any other language has no approved wording, so a business that speaks one doesn't record.
--      A caller never hears a recorded call without the disclosure in the call's language. zella_recording_policy_guard
--      (applied, unchanged) still only refuses a switch on before the legal approval and the English wording: the
--      business's choice is its wish, as with the plan, and this function alone decides; a guard can't, because a later
--      language or wording change would need it to rewrite choices.
--   3. zella_recording_legal_set (replaced): withdrawing the legal approval no longer rewrites every business's own
--      choice to off. Nothing records while it is withdrawn (2); a new approval brings back each plan and each choice. It
--      reports how many businesses were recording. The work is now in the new five argument zella_recording_legal_set
--      (8); the four argument call keeps working and leaves the Spanish wording as saved.
--   4. zella_call_greeting(business, saved greeting) (replaced): with no saved greeting, the opening the owner approved,
--      with the receptionist's own name (the business's active AI receptionist; a generic name is not spoken):
--        English: "Thank you for calling {Business}. This is {Name}, the AI receptionist. [recording sentence] How may I
--                 assist you today?"
--        Spanish: "Gracias por llamar a {Business}. Le atiende {Name}, recepcionista de inteligencia artificial.
--                 [recording sentence] ¿En qué puedo ayudarle hoy?"
--      The recording sentence is the wording counsel approved for the call's language, as saved with the legal approval
--      through zella_recording_legal_set: English (recording_disclosure_text) on an English call, Spanish
--      (recording_disclosure_text_es) on a Spanish call (owner, 14 Dec 2026, "Yes spanish as well"), and only while
--      recording is on (2); no fixed sentence, no fallback. No name: "This is the AI receptionist." / "Le atiende la
--      recepcionista de inteligencia artificial." A saved greeting keeps its own words (its own recording lines are
--      removed as before); the AI sentence, when missing, and the approved recording sentence are placed before its
--      closing question, so the caller hears them before being asked anything. The language list's own default opening
--      (zella_language_catalog, which the call path passes when nothing was saved) counts as nothing saved. Other
--      languages: as before.
--   5. zella_assistant_config (replaced, one line, and the tool in 9): Vapi's transcriptPlan.enabled follows the same
--      rule as recording (Vapi keeps a transcript by default).
--   6. zella_calls_recording_plan trigger on calls (new): a transcript or a recording link is first stored only while
--      recording is on for the call's business. Otherwise the transcript becomes "Not kept. Call transcripts are off for
--      this business." (under 60 characters: no AI summary is queued from it, and missed call detection, which reads
--      whether there was a transcript, sees the same as before) and the recording link is not kept. Replacing a kept
--      transcript (retention, erasure) is never blocked. Runs after zella_call_integrity (trigger name order).
--   7. zella_business_recording_status(business) (new, signed in members): whether it is included, on, and why not
--      (not_in_plan, not_approved, off_by_default, turned_off); the owner and admins also get the offer: the add-on's
--      price on their plan and the first plan that includes it (current price list). The CRM shows "Call recording is
--      not included in your plan" and, when they go further, the add-on or the plan (owner, 14 Dec 2026).
--      zella_recording_status(actor, business) (new, server only, businesses.view): the same with the offer, for the
--      admin dashboard. zella_recording_status_body is their shared private part. Both show the English wording, and the
--      Spanish wording only when the business's plan includes Spanish; a business held back only by missing wording for
--      a language says so (no_disclosure_for_language, with languages_without_disclosure).
--   8. The Spanish wording counsel approved (owner, 14 Dec 2026): platform setting recording_disclosure_text_es, added
--      as "" when missing (expand only; the archive notes that this file added it). zella_recording_setting_guard
--      (replaced) protects it like the English one (and a key renamed to or from one of them). Saved only through
--      zella_recording_legal_set(actor, approved, English, Spanish, reason) (new; the same owner check and reason; a null
--      Spanish wording leaves it as saved), audited before and after like the English one. zella_recording_policies
--      (replaced) shows it on the admin Recording policy panel, and now says live_call_path true: calls follow it.
--   9. A caller who asks not to be recorded (owner, 14 Dec 2026, option a; Vapi can't stop a recording part way): while
--      recording is on, zella_assistant_config (one more block) gives the receptionist a do_not_record tool, answered by
--      voice-rules through zella_call_recording_optout(provider call, business) (new, server only). It marks only the
--      call voice-rules verified (signed call id, business of the number called) and only one Zella Voice served this
--      business's assistant to, or that is already recorded for it; never another business's. Idempotent (table
--      call_recording_optouts, new, server only, one row per call), audited with no content. The trigger (6) then
--      keeps no transcript or recording link for that call, whenever its report arrives ("Not kept. The caller asked
--      not to be recorded.", under 60 characters as before), and the mark removes any already kept, with any AI summary
--      of it (waiting, being made or made). The receptionist tells the caller and offers a call back from a person.
--      The mark and the calls trigger take the same per call lock (business and provider call id), so a report and a
--      request saved at the same moment never miss each other (CodeAnt on #826).
--   10. A caller who switches part way to the business's other language (owner, 14 Dec 2026): Vapi's first message is
--      fixed before the caller speaks, so the opening is always in the business's primary language. The instructions
--      zella_assistant_config assembles (one more block, AI-10) then tell the receptionist, on a switch, to say that
--      language's opening once (zella_call_opening, new, shared with zella_call_greeting: that language's recording
--      wording only while recording is on) and carry on in it (zella_language_switch_prompt, new): Spanish for a
--      business that speaks Spanish beside another primary language, English for a Spanish first business that also
--      speaks English ("Same thing should happen").
--   11. A call that ended before the opening finished (owner, 14 Dec 2026): an inbound call shorter than the opening
--      (zella_opening_seconds, new: the opening's words at 2 words a second, rounded up; the provider's own duration,
--      else its start and end times; unknown length is not judged) keeps no transcript ("Not kept. The call ended
--      before the opening finished.") or recording link.
--   12. Vapi's own copy goes straight away (owner, 14 Dec 2026): a call whose caller asked not to be recorded (once it
--      has ended) and a call cut short (11) are queued on the existing deletion queue (zella_queue_provider_deletion)
--      with two new reasons, caller_opt_out and opening_not_finished (provider_deletions_reason_check replaced, version
--      guarded). Nothing is sent while vapi_deletion_live is off; the queued row is the record.
--   13. Owner, 15 Dec 2026 (D-304): nothing records while vapi_deletion_live is off (zella_recording_effective, 2), so
--      a call's recording is never kept at Vapi longer than Zella Voice says; turning a business's recording on is
--      refused then (RECORDING_NEEDS_PROVIDER_DELETION, zella_recording_provider_deletion_guard, new trigger on
--      business_recording_policies), and the status says why (provider_deletion_off). After a request not to be recorded,
--      the AI follow-up tasks made from the call and its emergency notice stay with no words from the call
--      (zella_recording_optout_neutralize, new, server only).
-- Every replaced function must be exactly the version this file was written against, or already this file's;
-- otherwise VERSION_MISMATCH. Each is archived first (zella_function_archive). Safe to run twice. Rows it writes:
-- the archive rows (and its note that this file added the Spanish setting) and the empty Spanish wording setting, when
-- missing; no business data. Read committed,
-- under the zella_schema_change lock. Needs the owner's approval (NN-4); recording itself stays off in production
-- until the owner approves the legal switch separately. Verify: tests/recording_per_plan/run.sh. Rollback:
-- sql/rollback/zella_recording_per_plan_rollback.sql (exact; ROLLBACK_DRIFT if a function changed after this file; the
-- Spanish wording setting goes only if this file added it and it is still empty, saved wording is kept).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.business_recording_policies') is null
     or to_regclass('public.pricing_addon_plans') is null or to_regclass('public.business_addons') is null or to_regclass('public.ai_agents') is null
     or to_regprocedure('public.zella_billing_plan_current(uuid)') is null or to_regprocedure('public.zella_sensitive_industry(uuid)') is null
     or to_regprocedure('public.zella_ai_disclosure(text)') is null or to_regprocedure('public.zella_language_catalog()') is null or to_regprocedure('public.zella_is_member(uuid)') is null
     or to_regprocedure('public.zella_has_role(uuid,text[])') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regclass('public.crm_tasks') is null or to_regclass('public.staff_notifications') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- new functions: absent, or exactly this file's
  for f in select * from (values
      ('public.zella_recording_in_plan(uuid)', 'affbb9c3b40dc02eb2c92887ae457ad5'),
      ('public.zella_recording_calls_trg()', '127fd72e7030df7ca0493b7fe4a71399'),
      ('public.zella_recording_status_body(uuid,boolean)', '45732871b7056760b6fa629f7e4802c3'),
      ('public.zella_business_recording_status(uuid)', 'd29d90e3c0875f5351e1b5a6b2aaa3e8'),
      ('public.zella_recording_status(uuid,uuid)', '34402326522196191fb43be84c1e9d85'),
      ('public.zella_recording_disclosure_gaps(uuid)', 'f4fa65d7d779f640d2515b75a22000fc'),
      ('public.zella_recording_legal_set(uuid,boolean,text,text,text)', 'ff70f890ec79a96c881ff477c73778a5'),
      ('public.zella_call_recording_optout(text,uuid)', '6c083b13cf61ae106a2b3e6e8936791c'),
      ('public.zella_call_opening(uuid,text)', '6383b035ae4c5f70ff51bd9b8f321bb8'), ('public.zella_language_switch_prompt(uuid)', '4cbb01ee41001b7d6ba6e51be57d8a31'),
      ('public.zella_opening_seconds(uuid)', '0e7ce7094c391d75f82742c4a384b3e6'),
      ('public.zella_recording_provider_deletion_guard()', '8117b0f92255192e514ef807fcddf740'),
      ('public.zella_recording_optout_neutralize(uuid)', 'e16490ec1825bf42a8bc6c8e04bc68f8')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if to_regclass('public.call_recording_optouts') is not null and (select count(*) from information_schema.columns
       where table_schema = 'public' and table_name = 'call_recording_optouts' and column_name in ('business_id', 'provider_call_id', 'created_at')) <> 3 then
    raise exception 'VERSION_MISMATCH: a different call_recording_optouts table already exists';
  end if;
  -- the Vapi deletion queue's reasons: production's, or already this file's (two more, owner 14 Dec 2026)
  if to_regclass('public.provider_deletions') is null or to_regprocedure('public.zella_queue_provider_deletion(uuid,text,text)') is null
     or coalesce((select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = 'public.provider_deletions'::regclass and c.conname = 'provider_deletions_reason_check'), '')
        <> all (array[$c$CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text])))$c$, $c$CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text, 'caller_opt_out'::text, 'opening_not_finished'::text])))$c$]) then
    raise exception 'VERSION_MISMATCH: provider_deletions_reason_check is not the version this file was written for';
  end if;
  -- replaced functions: the version this file was written against, or already this file's
  for f in select * from (values
      ('public.zella_recording_effective(uuid)', '104511e50db0dc4c549ce555d2578b74', '58b136f8baa392fd5a55ec05799a18c5'),
      ('public.zella_call_greeting(uuid,text)', '8d458c39b5d6f69f5d51f1891a56cc8d', 'a399adfa1e2d372fa90c24fc6f05abe5'),
      ('public.zella_assistant_config(uuid)', '36ba71051bc6382c08e782d0a9754e20', '8855b416528f1a50618d982fb5ac77cf'),
      ('public.zella_recording_legal_set(uuid,boolean,text,text)', '675ef5b4b57a97652cdf55f2984fb2cb', '094b114e5a1eb19fc3e6c8e78b28b9e5'),
      ('public.zella_recording_setting_guard()', '6d3ebb3ae696080e27205a1f6d326e77', '3afcbcb428b092af5bb5aab69bda972d'),
      ('public.zella_recording_policies(uuid)', '24008889cb73a40039aff433a86b53b8', '50ae7f5ab6a9ef4e3e2f7d388c0903bb')) v(sig, was, want) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) not in (f.was, f.want) then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against', f.sig;
    end if;
  end loop;
end $$;

-- archive the replaced functions (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_recording_per_plan', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_recording_effective(uuid)', 'public.zella_call_greeting(uuid,text)', 'public.zella_assistant_config(uuid)',
                    'public.zella_recording_legal_set(uuid,boolean,text,text)', 'public.zella_recording_setting_guard()',
                    'public.zella_recording_policies(uuid)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) in ('104511e50db0dc4c549ce555d2578b74', '8d458c39b5d6f69f5d51f1891a56cc8d',
                                                       '36ba71051bc6382c08e782d0a9754e20', '675ef5b4b57a97652cdf55f2984fb2cb',
                                                       '6d3ebb3ae696080e27205a1f6d326e77', '24008889cb73a40039aff433a86b53b8')
on conflict (migration, signature) do nothing;

-- 8. the Spanish wording counsel approved: a new setting beside the English one, added empty when missing. The archive
-- notes that this file added it (a row the rollback never executes), so the rollback removes only what this file added
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_recording_per_plan', 'platform_settings:recording_disclosure_text_es', 'added by zella_recording_per_plan', md5('added by zella_recording_per_plan')
 where not exists (select 1 from public.platform_settings where key = 'recording_disclosure_text_es')
on conflict (migration, signature) do nothing;
select set_config('zella.recording_legal', 'on', true);
insert into public.platform_settings (key, value) values ('recording_disclosure_text_es', '""'::jsonb) on conflict (key) do nothing;
select set_config('zella.recording_legal', '', true);

-- 12. Vapi's own copy goes straight away (owner, 14 Dec 2026): two more reasons on the existing deletion queue,
-- caller_opt_out and opening_not_finished; nothing is sent while vapi_deletion_live is off
do $$
begin
  if (select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = 'public.provider_deletions'::regclass and c.conname = 'provider_deletions_reason_check')
     = $c$CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text])))$c$ then
    alter table public.provider_deletions drop constraint provider_deletions_reason_check;
    alter table public.provider_deletions add constraint provider_deletions_reason_check
      check (reason in ('retention', 'customer_erasure', 'business_deletion', 'caller_opt_out', 'opening_not_finished'));
  end if;
end $$;

-- 9. the calls whose caller asked not to be recorded (owner, 14 Dec 2026): server only, one row per call, never deleted
-- by the rollback while it holds a request (DB-4)
create table if not exists public.call_recording_optouts (
  business_id uuid not null references public.businesses(id) on delete cascade,
  provider_call_id text not null check (length(provider_call_id) between 1 and 200),
  created_at timestamptz not null default now(),
  primary key (business_id, provider_call_id)
);
alter table public.call_recording_optouts enable row level security;
revoke all on table public.call_recording_optouts from public, anon, authenticated;
grant all on table public.call_recording_optouts to service_role;

-- 8. only zella_recording_legal_set changes the legal switch and the wording, English and Spanish
CREATE OR REPLACE FUNCTION public.zella_recording_setting_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  -- the legal switch and the wording counsel approved, English and Spanish (zella_recording_per_plan, owner 14 Dec
  -- 2026), change only through zella_recording_legal_set; a key renamed to or from one of them counts too
  if ((tg_op <> 'INSERT' and old.key in ('recording_legal_approved', 'recording_disclosure_text', 'recording_disclosure_text_es'))
      or (tg_op <> 'DELETE' and new.key in ('recording_legal_approved', 'recording_disclosure_text', 'recording_disclosure_text_es')))
     and coalesce(current_setting('zella.recording_legal', true), '') <> 'on' then
    raise exception 'RECORDING_SETTING_OWNER_ONLY: only a Zella Voice owner changes this, through the recording policy';
  end if;
  return coalesce(new, old);
end $function$;

-- 2. the languages the business speaks that have no approved wording (owner, 14 Dec 2026)
CREATE OR REPLACE FUNCTION public.zella_recording_disclosure_gaps(p_business uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- every language the receptionist really speaks for the business needs the wording counsel approved in that language:
  -- English recording_disclosure_text, Spanish recording_disclosure_text_es. No other language has approved wording, so
  -- it is always a gap (zella_recording_per_plan, owner 14 Dec 2026). The languages, by base code: the language the
  -- opening is in (the primary language, English when none is saved, as zella_call_greeting) and those the receptionist
  -- is told to speak (zella_business_language_plan, within the plan's allowance: an extra language a smaller plan no
  -- longer covers isn't spoken, so it doesn't count; CodeAnt on #826)
  select coalesce(array_agg(distinct g.base order by g.base), '{}'::text[])
    from (select lower(btrim(split_part(coalesce((select l.primary_language from public.business_languages l where l.business_id = p_business), 'en-US'), '-', 1))) as base
          union
          select lower(btrim(split_part(e ->> 'code', '-', 1)))
            from jsonb_array_elements(public.zella_language_catalog()) e
           where coalesce(public.zella_business_language_plan(p_business) -> 'languages', '[]'::jsonb) ? (e ->> 'label')) g
   where length(btrim(coalesce(case g.base
           when 'en' then (select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text')
           when 'es' then (select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text_es') end, ''))) = 0;
$function$;

-- 1. the plan
CREATE OR REPLACE FUNCTION public.zella_recording_in_plan(p_business uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.business_plans;
begin
  -- "Call recordings and transcripts" (D-294): included in the business's own plan and price list, or the add-on active
  p := public.zella_billing_plan_current(p_business);
  if p.id is null then return false; end if;
  return exists (select 1 from public.pricing_addon_plans ap
                  where ap.catalog_version = coalesce(p.catalog_version, (select v.version from public.pricing_catalog_versions v where v.is_current limit 1))
                    and ap.addon_code = 'call_recordings' and ap.plan_code = 'plan_' || p.tier and ap.availability = 'included')
      or exists (select 1 from public.business_addons a
                  where a.business_id = p_business and a.addon_code = 'call_recordings' and a.status = 'active' and a.starts_at <= now()
                    and (a.stop_at is null or a.stop_at > now() or a.quantity_after_stop > 0));
end $function$;

-- 2. whether a call is recorded (and its transcript kept)
CREATE OR REPLACE FUNCTION public.zella_recording_effective(p_business uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- the owner's legal approval, the plan (zella_recording_in_plan) and the business's own choice: on by default, off by
  -- default for a sensitive industry, the team's choice either way (zella_recording_per_plan, D-294); and saved wording
  -- for every language the business speaks (owner, 14 Dec 2026: never record without a disclosure in the caller's language)
  -- and only while Zella Voice deletes Vapi's own copy when it should (vapi_deletion_live; owner, 15 Dec 2026, D-304):
  -- otherwise "will not be kept" could not be true of a call Vapi recorded
  select coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'recording_legal_approved'), false)
     and coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'vapi_deletion_live'), false)
     and length(btrim(coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text'), ''))) > 0
     and public.zella_recording_in_plan(p_business)
     and cardinality(public.zella_recording_disclosure_gaps(p_business)) = 0
     and coalesce((select recording_on from public.business_recording_policies where business_id = p_business),
                  not public.zella_sensitive_industry(p_business));
$function$;

-- 2b. turning recording on for a business (owner, 15 Dec 2026, D-304): refused while vapi_deletion_live is off, whoever
-- writes it (zella_recording_policy_set, the team's choice); the exception saves nothing
CREATE OR REPLACE FUNCTION public.zella_recording_provider_deletion_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.recording_on
     and not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'vapi_deletion_live'), false) then
    raise exception 'RECORDING_NEEDS_PROVIDER_DELETION: recording stays off until Zella Voice deletes Vapi''s copy of calls (vapi_deletion_live)';
  end if;
  return new;
end $function$;
drop trigger if exists zella_recording_provider_deletion_guard on public.business_recording_policies;
create trigger zella_recording_provider_deletion_guard before insert or update on public.business_recording_policies
  for each row execute function public.zella_recording_provider_deletion_guard();

-- 4. the opening the owner approved, in English or Spanish, with the receptionist's own name and, while recording is
-- on, the wording counsel approved in that language (also what a caller who switches to Spanish hears, 10)
CREATE OR REPLACE FUNCTION public.zella_call_opening(p_business_id uuid, p_base text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_name text; v_agent text; v_on boolean; v_say text;
begin
  if p_base not in ('en', 'es') then return null; end if;
  select coalesce(nullif(trim(b.name), ''), 'us') into v_name from public.businesses b where b.id = p_business_id;
  v_name := coalesce(v_name, 'us');
  select nullif(btrim(a.name), '') into v_agent from public.ai_agents a
   where a.business_id = p_business_id and a.status = 'active'
   order by a.is_default desc, (a.agent_type = 'receptionist') desc, a.created_at limit 1;
  if lower(coalesce(v_agent, '')) in ('', 'ai receptionist', 'receptionist', 'ai assistant', 'assistant', 'virtual receptionist') then v_agent := null; end if;
  v_on := public.zella_recording_effective(p_business_id);
  v_say := nullif(btrim(coalesce(public.zella_setting(case p_base when 'en' then 'recording_disclosure_text' else 'recording_disclosure_text_es' end, '""'::jsonb) #>> '{}', '')), '');
  if p_base = 'en' then
    return 'Thank you for calling ' || v_name || '. '
        || case when v_agent is null then 'This is the AI receptionist.' else 'This is ' || v_agent || ', the AI receptionist.' end
        || case when v_on and v_say is not null then ' ' || v_say else '' end || ' How may I assist you today?';
  end if;
  return 'Gracias por llamar a ' || v_name || '. '
      || case when v_agent is null then 'Le atiende la recepcionista de inteligencia artificial.' else 'Le atiende ' || v_agent || ', recepcionista de inteligencia artificial.' end
      || case when v_on and v_say is not null then ' ' || v_say else '' end || ' ¿En qué puedo ayudarle hoy?';
end $function$;

-- 10. a caller who switches part way to the business's other language, English or Spanish (owner, 14 Dec 2026: a
-- Spanish caller of an English first business; "Same thing should happen" for an English caller of a Spanish first
-- business): the receptionist says that language's opening once (zella_call_opening, with that language's recording
-- wording while recording is on), then carries on in it. Part of the instructions zella_assistant_config assembles
-- (AI-10); empty for a business that doesn't speak both
CREATE OR REPLACE FUNCTION public.zella_language_switch_prompt(p_business_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_primary text; v_langs jsonb; v_to text; v_label text;
begin
  select lower(split_part(l.primary_language, '-', 1)) into v_primary from public.business_languages l where l.business_id = p_business_id;
  -- a Spanish first business switches to English; any other to Spanish
  v_to := case when coalesce(v_primary, 'en') = 'es' then 'en' else 'es' end;
  v_label := case v_to when 'en' then 'English' else 'Spanish' end;
  -- the languages the receptionist speaks for the business (zella_business_language_plan, within the plan's allowance)
  v_langs := coalesce(public.zella_business_language_plan(p_business_id) -> 'languages', '[]'::jsonb);
  if not exists (select 1 from jsonb_array_elements(public.zella_language_catalog()) e
                  where lower(split_part(e ->> 'code', '-', 1)) = v_to and v_langs ? (e ->> 'label')) then
    return '';
  end if;
  return E'\n\n' || upper(v_label) || E'\n- If the caller switches to ' || v_label || ' after the opening, before going on in ' || v_label
      || ' say exactly this once: "' || public.zella_call_opening(p_business_id, v_to)
      || '" Then carry on in ' || v_label || E', and keep following the caller''s language for the rest of the call.\n';
end $function$;

-- 11. how long the opening takes to say: its words at 2 words a second, rounded up (owner, 14 Dec 2026). A slow rate
-- on purpose (speech is usually faster), so a call that may have ended before the recording sentence was heard counts
-- as one. The opening is what the call path sends Vapi now (zella_call_greeting with the language plan's greeting)
CREATE OR REPLACE FUNCTION public.zella_opening_seconds(p_business_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case when btrim(g) = '' then 0 else ceil(array_length(regexp_split_to_array(btrim(g), '\s+'), 1) / 2.0)::integer end
    from (select coalesce(public.zella_call_greeting(p_business_id, public.zella_business_language_plan(p_business_id) ->> 'greeting'), '') as g) x;
$function$;

-- 4. the opening
CREATE OR REPLACE FUNCTION public.zella_call_greeting(p_business_id uuid, p_greeting text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_name text; v_lang text; v_base text; v_d jsonb; v_g text; v_rec text; v_on boolean; v_agent text; v_say text; v_add text := ''; m text[];
begin
  select coalesce(nullif(trim(b.name), ''), 'us') into v_name from public.businesses b where b.id = p_business_id;
  select l.primary_language into v_lang from public.business_languages l where l.business_id = p_business_id;
  v_lang := coalesce(v_lang, 'en-US');
  v_base := lower(split_part(v_lang, '-', 1));
  v_on := public.zella_recording_effective(p_business_id);
  -- the opening the owner approved (zella_recording_per_plan, D-294), with the receptionist's own name
  select nullif(btrim(a.name), '') into v_agent from public.ai_agents a
   where a.business_id = p_business_id and a.status = 'active'
   order by a.is_default desc, (a.agent_type = 'receptionist') desc, a.created_at limit 1;
  if lower(coalesce(v_agent, '')) in ('', 'ai receptionist', 'receptionist', 'ai assistant', 'assistant', 'virtual receptionist') then v_agent := null; end if;
  -- the recording sentence is the wording counsel approved in the call's language, as saved: English on an English call,
  -- Spanish on a Spanish call (owner, 14 Dec 2026, "Yes spanish as well"). No other language has one, and without saved
  -- wording for each language the business speaks nothing records (zella_recording_effective), so no sentence is ever
  -- made up or spoken in another language
  v_say := case v_base
             when 'en' then nullif(btrim(coalesce(public.zella_setting('recording_disclosure_text', '""'::jsonb) #>> '{}', '')), '')
             when 'es' then nullif(btrim(coalesce(public.zella_setting('recording_disclosure_text_es', '""'::jsonb) #>> '{}', '')), '') end;
  v_g := nullif(trim(coalesce(p_greeting, '')), '');
  if v_g is not null then
    v_g := replace(v_g, '{name}', v_name);
    -- the language list's own default opening for the business's language is not a greeting the business saved, in
    -- English and Spanish, where the approved opening replaces it; another language keeps it, and so do another
    -- language's words saved by an English or Spanish business (CodeAnt on #830 and #826)
    if v_base in ('en', 'es') and exists (select 1 from jsonb_array_elements(public.zella_language_catalog()) g
                                           where lower(split_part(g ->> 'code', '-', 1)) = v_base
                                             and replace(g ->> 'greeting', '{name}', v_name) = v_g) then
      v_g := null;
    end if;
  end if;
  if v_g is null and v_base in ('en', 'es') then
    -- the opening the owner approved, in the business's language (zella_call_opening, shared with the switch to Spanish)
    return public.zella_call_opening(p_business_id, v_base);
  end if;
  if v_g is null then
    v_g := replace('Thank you for calling {name}. I''m the AI receptionist. How can I help you today?', '{name}', coalesce(v_name, 'us'));
  end if;
  -- recording wording is managed here, never kept from a saved greeting: removed, then added only while recording is on
  -- only the clause goes: one after a comma keeps what follows it; one that starts a sentence goes with its end mark
  v_g := regexp_replace(v_g, ',\s*[^.!?,]*\m(this|the|your) call (is|may be|will be) (being )?recorded[^.!?,]*', '', 'gi');
  v_g := btrim(regexp_replace(v_g, '\s*[^.!?,]*\m(this|the|your) call (is|may be|will be) (being )?recorded[^.!?,]*[.!?,]?', '', 'gi'));
  v_d := public.zella_ai_disclosure(v_lang);
  -- the same in the business's own language: a clause or sentence that says the call is recorded (a word for the
  -- call and a word for recording together, so "I can book your appointment" style sentences stay) goes
  if v_d ? 'recording' then
    v_rec := '((' || (v_d ->> 'call') || ')[^.!?。！？,，、]*(' || (v_d ->> 'recording') || ')|(' || (v_d ->> 'recording') || ')[^.!?。！？,，、]*(' || (v_d ->> 'call') || '))';
    v_g := regexp_replace(v_g, '[,，、]\s*[^.!?。！？,，、]*' || v_rec || '[^.!?。！？,，、]*', '', 'gi');
    v_g := btrim(regexp_replace(v_g, '\s*[^.!?。！？,，、]*' || v_rec || '[^.!?。！？,，、]*[.!?。！？,，、]?', '', 'gi'));
    -- then any sentence still holding both, across commas ("Cet appel, qui est enregistré, peut durer"): the whole sentence
    v_rec := '((' || (v_d ->> 'call') || ')[^.!?。！？]*(' || (v_d ->> 'recording') || ')|(' || (v_d ->> 'recording') || ')[^.!?。！？]*(' || (v_d ->> 'call') || '))';
    v_g := btrim(regexp_replace(v_g, '\s*[^.!?。！？]*' || v_rec || '[^.!?。！？]*[.!?。！？]?', '', 'gi'));
  end if;
  if v_g !~* (v_d ->> 'marker') then v_add := v_d ->> 'sentence'; end if;
  if v_on then
    v_add := btrim(v_add || ' ' || coalesce(v_say, ''));
  end if;
  if v_add <> '' then
    -- before a closing question, so the caller hears it before being asked anything
    m := regexp_match(v_g, '^(.*[.!?。！？])\s*([^.!?。！？]+[?？])\s*$');
    if m is not null then v_g := m[1] || ' ' || v_add || ' ' || btrim(m[2]);
    else
      -- the whole greeting is one question: split it at its last comma, else the notices go first (CodeAnt on #826)
      m := regexp_match(v_g, '^([^.!?。！？]*)[,，]\s*([^.!?。！？,，]+[?？])\s*$');
      if m is not null and btrim(m[1]) <> '' then
        m[2] := btrim(m[2]);
        m[2] := case when left(m[2], 1) = '¿' then '¿' || upper(substr(m[2], 2, 1)) || substr(m[2], 3)
                     else upper(left(m[2], 1)) || substr(m[2], 2) end;
        v_g := btrim(m[1]) || '. ' || v_add || ' ' || m[2];
      elsif v_g ~ '^[^.!?。！？]+[?？]\s*$' then v_g := v_add || ' ' || v_g;
      else v_g := v_g || ' ' || v_add; end if;
    end if;
  end if;
  return v_g;
end $function$;

-- 3 and 8: the legal approval with the wording counsel approved, English and Spanish
CREATE OR REPLACE FUNCTION public.zella_recording_legal_set(p_actor uuid, p_approved boolean, p_disclosure text, p_disclosure_es text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_reason text := left(btrim(coalesce(p_reason, '')), 300); v_text text := left(btrim(coalesce(p_disclosure, '')), 500);
        v_es text; v_was boolean; v_old_text text; v_old_es text; v_off int := 0;
begin
  -- the owner records the legal answer with the wording counsel approved: English and, beside it, Spanish (owner, 14 Dec
  -- 2026, zella_recording_per_plan). A null Spanish wording leaves the saved one as it is (the four argument call)
  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  if p_approved is null then raise exception 'DECISION_REQUIRED'; end if;
  if p_approved and length(v_text) = 0 then raise exception 'DISCLOSURE_REQUIRED'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_recording_policy', 0));
  select coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'recording_legal_approved'), false),
         coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text'), ''),
         coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text_es'), '') into v_was, v_old_text, v_old_es;
  v_es := case when p_disclosure_es is null then v_old_es else left(btrim(p_disclosure_es), 500) end;
  if not p_approved then
    -- nothing records while it is withdrawn (zella_recording_effective); each business's own choice is kept, so a new
    -- approval brings back each plan and each choice (zella_recording_per_plan, D-294)
    select count(*) into v_off from public.businesses b where public.zella_recording_effective(b.id);
  end if;
  perform set_config('zella.recording_legal', 'on', true);
  insert into public.platform_settings (key, value, updated_at) values ('recording_legal_approved', to_jsonb(p_approved), now()),
    ('recording_disclosure_text', to_jsonb(v_text), now()), ('recording_disclosure_text_es', to_jsonb(v_es), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform set_config('zella.recording_legal', '', true);
  perform public.zella_actor_audit(p_actor, 'platform.recording_legal_set', 'platform_setting', null, null,
    jsonb_build_object('legal_approved', v_was, 'disclosure', v_old_text, 'disclosure_es', v_old_es),
    jsonb_build_object('legal_approved', p_approved, 'disclosure', v_text, 'disclosure_es', v_es, 'reason', v_reason, 'businesses_switched_off', v_off));
  return jsonb_build_object('legal_approved', p_approved, 'disclosure', v_text, 'disclosure_es', v_es, 'businesses_switched_off', v_off);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_recording_legal_set(p_actor uuid, p_approved boolean, p_disclosure text, p_reason text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- the English wording only: the Spanish wording stays as saved (zella_recording_per_plan, owner 14 Dec 2026)
  select public.zella_recording_legal_set(p_actor, p_approved, p_disclosure, null::text, p_reason);
$function$;

-- 5 and 8: one line each, replaced in the live definition
do $$
declare d text; s text; v_old text; v_new text;
begin
  s := 'public.zella_recording_policies(uuid)';
  d := pg_get_functiondef(to_regprocedure(s));
  v_old := $o$    'disclosure', coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text'), ''),
$o$;
  v_new := $n$    'disclosure', coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text'), ''),
    'disclosure_es', coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text_es'), ''),   /* zella_recording_per_plan */
$n$;
  if position(v_old in d) > 0 and position(v_new in d) = 0 then execute replace(d, v_old, v_new);
  elsif position(v_new in d) = 0 then raise exception 'VERSION_MISMATCH: % does not hold the line this file replaces', s; end if;

  s := 'public.zella_assistant_config(uuid)';
  d := pg_get_functiondef(to_regprocedure(s));
  v_old := $o$'artifactPlan', jsonb_build_object('recordingEnabled', public.zella_recording_effective(p_business_id)),$o$;
  v_new := $n$'artifactPlan', jsonb_build_object('recordingEnabled', public.zella_recording_effective(p_business_id),   /* zella_recording_per_plan */
                                     'transcriptPlan', jsonb_build_object('enabled', public.zella_recording_effective(p_business_id))),$n$;
  if position(v_old in d) > 0 then execute replace(d, v_old, v_new);
  elsif position(v_new in d) = 0 then raise exception 'VERSION_MISMATCH: % does not hold the line this file replaces', s; end if;

  -- 9. the do_not_record tool, only while recording is on
  d := pg_get_functiondef(to_regprocedure(s));
  v_old := $o$    union all
    -- no destinations: Vapi asks the assistant server$o$;
  v_new := $n$    union all
    -- the caller asks not to be recorded (zella_recording_per_plan, owner 14 Dec 2026): only while recording is on
    select 1, jsonb_build_object('type', 'function', 'async', false, 'server', v_server, 'function', jsonb_build_object(
             'name', 'do_not_record',
             'description', 'Call this as soon as the caller asks not to be recorded, or asks that the call not be recorded or transcribed. Then follow its instruction. Never call it otherwise.',
             'parameters', jsonb_build_object('type', 'object', 'properties', '{}'::jsonb)))
     where public.zella_recording_effective(p_business_id)
    union all
    -- no destinations: Vapi asks the assistant server$n$;
  if position(v_old in d) > 0 and position(v_new in d) = 0 then execute replace(d, v_old, v_new);
  elsif position(v_new in d) = 0 then raise exception 'VERSION_MISMATCH: % does not hold the lines this file replaces', s; end if;

  -- 10. the switch to Spanish, in the instructions the server assembles
  d := pg_get_functiondef(to_regprocedure(s));
  v_old := $o$public.zella_brain_prompt(p_business_id) || coalesce(v_lang ->> 'prompt', '')$o$;
  v_new := $n$public.zella_brain_prompt(p_business_id) || coalesce(v_lang ->> 'prompt', '') || coalesce(public.zella_language_switch_prompt(p_business_id), '') /* zella_recording_per_plan */$n$;
  if position(v_new in d) = 0 and position(v_old in d) > 0 then execute replace(d, v_old, v_new);
  elsif position(v_new in d) = 0 then raise exception 'VERSION_MISMATCH: % does not hold the line this file replaces', s; end if;

  -- the platform read: calls now follow the policy (zella_assistant_config and zella_call_greeting read it)
  s := 'public.zella_recording_policies(uuid)';
  d := pg_get_functiondef(to_regprocedure(s));
  v_old := $o$    'live_call_path', false);$o$;
  v_new := $n$    'live_call_path', true);   /* zella_recording_per_plan: calls follow the policy */$n$;
  if position(v_old in d) > 0 then execute replace(d, v_old, v_new);
  elsif position(v_new in d) = 0 then raise exception 'VERSION_MISMATCH: % does not hold the line this file replaces', s; end if;
end $$;

-- 3b. a call whose caller asked not to be recorded (owner, 15 Dec 2026, D-304): the AI follow-up tasks made from its
-- summary and the emergency notice stay, with no words from the call. Run before its AI summary (call_insights) goes:
-- the notice holds that summary and has no call id, so it is found by the business, its kind and that exact text
CREATE OR REPLACE FUNCTION public.zella_recording_optout_neutralize(p_call_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v_sum text;
        v_task constant text := 'Call back requested. The caller asked not to be recorded.';
        v_notice constant text := 'Emergency reported on a call. Details weren''t kept at the caller''s request.';
begin
  select x.business_id, x.created_at into c from public.calls x where x.id = p_call_id;
  if not found then return; end if;
  update public.crm_tasks t set title = v_task, body = v_task
   where t.business_id = c.business_id and t.entity_id = p_call_id and t.source = 'ai'
     and (t.title is distinct from v_task or t.body is distinct from v_task);
  for v_sum in select i.summary from public.call_insights i where i.call_id = p_call_id and nullif(btrim(coalesce(i.summary, '')), '') is not null loop
    update public.staff_notifications n set body = v_notice
     where n.business_id = c.business_id and n.kind = 'call_insight' and n.body = v_sum and n.created_at >= c.created_at;
  end loop;
end $function$;
revoke all on function public.zella_recording_optout_neutralize(uuid) from public, anon, authenticated;

-- 6. what is kept from a call
CREATE OR REPLACE FUNCTION public.zella_recording_calls_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_t boolean; v_r boolean; v_secs integer; v_not_kept constant text := 'Not kept. Call transcripts are off for this business.';
        v_asked constant text := 'Not kept. The caller asked not to be recorded.';
        v_short constant text := 'Not kept. The call ended before the opening finished.';
begin
  -- a transcript or a recording link is first stored only while recording is on (zella_recording_per_plan, D-294);
  -- replacing one already kept (retention, erasure) is never blocked
  if new.business_id is null then return new; end if;
  if nullif(btrim(coalesce(new.external_call_id, '')), '') is not null then
    -- one at a time with zella_call_recording_optout for this call, so a report and a request not to be recorded saved
    -- at the same moment never miss each other (CodeAnt on #826). Only where the opt-out's update can't see the row
    -- yet: a new call, or a call id set or changed now. There no call row lock comes first (the opt-out takes this lock,
    -- then the row; a report here holds no row the opt-out can wait for). Any other update already holds the call's row
    -- before this trigger runs, and that row lock alone orders it with the opt-out's update, so taking this lock there
    -- would wait on it in reverse (deadlock, CodeAnt 4921757470)
    if tg_op = 'INSERT' or old.external_call_id is distinct from new.external_call_id then
      perform pg_advisory_xact_lock(hashtextextended('zella_call_recording_optout:' || new.business_id::text || ':' || new.external_call_id, 0));
    end if;
    -- the caller asked not to be recorded (zella_call_recording_optout, owner 14 Dec 2026): nothing of this call is
    -- kept, whenever its report arrives; a short placeholder stays, so missed call detection and AI summaries behave as
    -- before; Vapi's own copy is queued for deletion as soon as the call has ended
    if exists (select 1 from public.call_recording_optouts o where o.business_id = new.business_id and o.provider_call_id = new.external_call_id) then
      if nullif(btrim(coalesce(new.transcript, '')), '') is not null and new.transcript not in (v_not_kept, v_asked, v_short) then new.transcript := v_asked; end if;
      new.recording_url := null;
      -- nor the call's summary, an AI summary of the call (D-294; CodeAnt 4921757488): a placeholder, never empty, so the
      -- hourly check for finished calls without a summary (zella_verify_calls) doesn't alert on it
      new.summary := v_asked;
      if new.ended_at is not null then perform public.zella_queue_provider_deletion(new.business_id, new.external_call_id, 'caller_opt_out'); end if;
      -- nor an AI summary from a transcript kept before (CodeAnt on #826); its tasks and emergency notice keep no words
      -- from the call (D-304)
      if tg_op = 'UPDATE' then
        perform public.zella_recording_optout_neutralize(new.id);
        delete from public.call_insights i where i.call_id = new.id;
      end if;
      return new;
    end if;
  end if;
  -- a call that ended before its opening finished (owner, 14 Dec 2026): the caller may not have heard the recording
  -- sentence, so nothing is kept and Vapi's own copy is queued for deletion. Inbound calls only (the opening is theirs);
  -- the provider's own duration, else its start and end times; a call of unknown length is not judged
  if new.direction = 'inbound' and new.ended_at is not null then
    v_secs := coalesce(new.duration_seconds, case when new.started_at is not null and new.ended_at >= new.started_at
                                                  then round(extract(epoch from new.ended_at - new.started_at))::integer end);
    if v_secs is not null and v_secs < public.zella_opening_seconds(new.business_id) then
      v_t := nullif(btrim(coalesce(new.transcript, '')), '') is not null and new.transcript not in (v_not_kept, v_asked, v_short);
      v_r := nullif(btrim(coalesce(new.recording_url, '')), '') is not null;
      if v_t then new.transcript := v_short; end if;
      new.recording_url := null;
      -- nor the call's summary (CodeAnt 4921757488)
      if nullif(btrim(coalesce(new.summary, '')), '') is not null and new.summary not in (v_not_kept, v_asked, v_short) then new.summary := v_short; end if;
      -- Vapi's own copy goes whatever Zella Voice kept (CodeAnt 4921040031): Vapi records and transcribes the call itself;
      -- queued once per call (the queue ignores a repeat)
      if nullif(btrim(coalesce(new.external_call_id, '')), '') is not null then
        perform public.zella_queue_provider_deletion(new.business_id, new.external_call_id, 'opening_not_finished');
      end if;
      if tg_op = 'UPDATE' then delete from public.call_insights i where i.call_id = new.id; end if;
      return new;
    end if;
  end if;
  v_t := nullif(btrim(coalesce(new.transcript, '')), '') is not null and new.transcript not in (v_not_kept, v_asked, v_short);
  v_r := nullif(btrim(coalesce(new.recording_url, '')), '') is not null;
  if tg_op = 'UPDATE' then
    v_t := v_t and (nullif(btrim(coalesce(old.transcript, '')), '') is null or old.transcript in (v_not_kept, v_asked, v_short));
    v_r := v_r and nullif(btrim(coalesce(old.recording_url, '')), '') is null;
  end if;
  if (v_t or v_r) and not public.zella_recording_effective(new.business_id) then
    if v_t then new.transcript := v_not_kept; end if;
    if v_r then new.recording_url := null; end if;
  end if;
  return new;
end $function$;
drop trigger if exists zella_calls_recording_plan on public.calls;
create trigger zella_calls_recording_plan before insert or update of transcript, recording_url, summary, external_call_id, ended_at, duration_seconds on public.calls
  for each row execute function public.zella_recording_calls_trg();

-- 9. the caller asks not to be recorded (owner, 14 Dec 2026, option a): the receptionist's do_not_record tool, answered
-- by voice-rules for the call it verified (signed request; business by its registered number)
CREATE OR REPLACE FUNCTION public.zella_call_recording_optout(p_provider_call_id text, p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_call text := btrim(coalesce(p_provider_call_id, '')); v_new boolean; v_ids uuid[];
        v_not_kept constant text := 'Not kept. Call transcripts are off for this business.';
        v_asked constant text := 'Not kept. The caller asked not to be recorded.';
        v_short constant text := 'Not kept. The call ended before the opening finished.';
        v_no constant text := 'This could not be noted. Tell the caller you cannot stop the recording on this call, and offer to have a person from the team call them back instead.';
begin
  -- bound to the verified call: Zella Voice served this business's assistant to this call (assistant_deliveries), or the
  -- call is already recorded for this business; never a call recorded for another business. Nothing from the model's
  -- arguments is used (zella_recording_per_plan, owner 14 Dec 2026)
  if v_call = '' or length(v_call) > 200 or p_business_id is null
     or not exists (select 1 from public.businesses b where b.id = p_business_id)
     or exists (select 1 from public.calls c where c.external_call_id = v_call and c.business_id is distinct from p_business_id)
     or not (exists (select 1 from public.assistant_deliveries d where d.business_id = p_business_id and d.provider_call_id = left(v_call, 120) and d.outcome = 'served')
             or exists (select 1 from public.calls c where c.external_call_id = v_call and c.business_id = p_business_id)) then
    return jsonb_build_object('ok', false, 'status', 'not_verified', 'say', v_no);
  end if;
  -- one at a time with the calls trigger for this call (CodeAnt on #826): a report being saved now is waited for, so
  -- the update below sees it; a report saved after this commits sees the mark. The order is always this lock, then the
  -- call's row (the update below); the trigger takes this lock only where it holds no call row (CodeAnt 4921757470)
  perform pg_advisory_xact_lock(hashtextextended('zella_call_recording_optout:' || p_business_id::text || ':' || v_call, 0));
  -- then the call's row, whatever it holds yet: a report updating it waits for this request and then sees the mark (the
  -- trigger takes no lock of its own there); a report holding it now is waited for, and holds no lock this waits on
  perform 1 from public.calls c where c.business_id = p_business_id and c.external_call_id = v_call order by c.id for update;
  insert into public.call_recording_optouts (business_id, provider_call_id) values (p_business_id, v_call) on conflict do nothing;
  v_new := found;
  -- anything this call already kept goes (zella_recording_calls_trg puts the placeholder in), and an AI summary still
  -- waiting to read its transcript is not made
  with u as (
    update public.calls c set transcript = case when nullif(btrim(coalesce(c.transcript, '')), '') is null then c.transcript else v_asked end, recording_url = null,
           summary = v_asked
     where c.business_id = p_business_id and c.external_call_id = v_call
       and (c.recording_url is not null or (nullif(btrim(coalesce(c.transcript, '')), '') is not null and c.transcript not in (v_not_kept, v_asked, v_short))
            or (nullif(btrim(coalesce(c.summary, '')), '') is not null and c.summary not in (v_not_kept, v_asked, v_short)))
    returning c.id)
  select coalesce(array_agg(id), '{}') into v_ids from u;
  -- and nothing an AI made, or is making, from its transcript: a summary waiting, being made (its worker's answer then
  -- finds nothing to save) or made (CodeAnt on #826)
  -- the AI follow-up tasks and the emergency notice made from it stay, with no words from the call (D-304)
  perform public.zella_recording_optout_neutralize(c.id) from public.calls c where c.business_id = p_business_id and c.external_call_id = v_call;
  delete from public.call_insights i using public.calls c
   where i.call_id = c.id and c.business_id = p_business_id and c.external_call_id = v_call;
  -- a call that has ended: Vapi's own copy is queued for deletion straight away (owner, 14 Dec 2026); a call still going
  -- on is queued by the trigger when its report arrives
  perform public.zella_queue_provider_deletion(p_business_id, v_call, 'caller_opt_out')
     from public.calls c where c.business_id = p_business_id and c.external_call_id = v_call and c.ended_at is not null;
  -- audited with no content (DB-13, PRV-2): which call, and whether something already kept was removed
  if v_new or cardinality(v_ids) > 0 then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, null, 'call.recording_optout', 'call',
            (select c.id from public.calls c where c.business_id = p_business_id and c.external_call_id = v_call limit 1), null,
            jsonb_build_object('provider_call_id', v_call, 'first_request', v_new, 'removed_from_call', cardinality(v_ids) > 0));
  end if;
  return jsonb_build_object('ok', true, 'status', 'noted', 'repeated', not v_new,
    'say', 'Noted. This call''s recording and transcript will not be kept. Tell the caller that, and offer to have a person from the team call them back. If they want that, use request_follow_up or take_message. Then carry on helping them.');
end $function$;

-- 7. the status, for the CRM and the admin dashboard
CREATE OR REPLACE FUNCTION public.zella_recording_status_body(p_business uuid, p_offer boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.business_plans; v_in boolean; v_legal boolean; v_row boolean; v_on boolean; v_cur text; v_offer jsonb; v_gaps text[];
begin
  p := public.zella_billing_plan_current(p_business);
  v_gaps := public.zella_recording_disclosure_gaps(p_business);
  v_in := public.zella_recording_in_plan(p_business);
  v_legal := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'recording_legal_approved'), false);
  select recording_on into v_row from public.business_recording_policies where business_id = p_business;
  v_on := public.zella_recording_effective(p_business);
  if p_offer and not v_in then
    select v.version into v_cur from public.pricing_catalog_versions v where v.is_current limit 1;
    v_offer := jsonb_build_object(
      'addon_price_cents', (select ap.price_cents from public.pricing_addon_plans ap where ap.catalog_version = v_cur and ap.addon_code = 'call_recordings'
                              and ap.plan_code = 'plan_' || p.tier and ap.availability = 'price'),
      'upgrade_tier', (select replace(ap.plan_code, 'plan_', '') from public.pricing_addon_plans ap where ap.catalog_version = v_cur and ap.addon_code = 'call_recordings'
                         and ap.availability = 'included' and ap.plan_code = any (array['plan_core', 'plan_nova', 'plan_apex', 'plan_custom'])
                         and array_position(array['plan_core', 'plan_nova', 'plan_apex', 'plan_custom'], ap.plan_code) > coalesce(array_position(array['plan_core', 'plan_nova', 'plan_apex', 'plan_custom'], 'plan_' || p.tier), 0)
                       order by array_position(array['plan_core', 'plan_nova', 'plan_apex', 'plan_custom'], ap.plan_code) limit 1),
      'currency', 'usd');
  end if;
  return jsonb_strip_nulls(jsonb_build_object('tier', p.tier, 'in_plan', v_in, 'legal_approved', v_legal, 'recording_on', v_on,
    'setting', case when v_row is null then 'default' when v_row then 'on' else 'off' end,
    'default_on', not public.zella_sensitive_industry(p_business),
    'reason', case when v_on then null when not v_in then 'not_in_plan' when not v_legal then 'not_approved'
                   when not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'vapi_deletion_live'), false) then 'provider_deletion_off'
                   when not coalesce(v_row, not public.zella_sensitive_industry(p_business)) then case when v_row is null then 'off_by_default' else 'turned_off' end
                   when cardinality(v_gaps) > 0 then 'no_disclosure_for_language' else 'not_approved' end,
    -- the wording callers hear (owner, 14 Dec 2026): English, and Spanish only when the plan includes Spanish
    'disclosure', coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text'), ''),
    'disclosure_es', case when 'es' = any (coalesce(p.languages, '{}'::text[]))
                          then coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text_es'), '') end,
    'languages_without_disclosure', case when cardinality(v_gaps) > 0 then to_jsonb(v_gaps) end,
    'offer', v_offer));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_business_recording_status(p_business uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- any active member sees whether it is included and on; only the owner and admins see the offer and its price
  if auth.uid() is null or not coalesce(public.zella_is_member(p_business), false) then raise exception 'NOT_ALLOWED'; end if;
  return public.zella_recording_status_body(p_business, coalesce(public.zella_has_role(p_business, array['owner', 'admin']), false));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_recording_status(p_actor uuid, p_business uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not coalesce(public.zella_actor_can(p_actor, 'businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  return public.zella_recording_status_body(p_business, true) || jsonb_build_object('business_id', p_business);
end $function$;

revoke all on function public.zella_recording_in_plan(uuid) from public, anon, authenticated;
revoke all on function public.zella_recording_calls_trg() from public, anon, authenticated;
revoke all on function public.zella_recording_status_body(uuid, boolean) from public, anon, authenticated;
revoke all on function public.zella_recording_status(uuid, uuid) from public, anon, authenticated;
revoke all on function public.zella_business_recording_status(uuid) from public, anon;
revoke all on function public.zella_recording_disclosure_gaps(uuid) from public, anon, authenticated;
revoke all on function public.zella_call_recording_optout(text, uuid) from public, anon, authenticated;
revoke all on function public.zella_call_opening(uuid, text) from public, anon, authenticated;
revoke all on function public.zella_language_switch_prompt(uuid) from public, anon, authenticated;
revoke all on function public.zella_opening_seconds(uuid) from public, anon, authenticated;
grant execute on function public.zella_call_recording_optout(text, uuid) to service_role;
revoke all on function public.zella_recording_legal_set(uuid, boolean, text, text, text) from public, anon, authenticated;
grant execute on function public.zella_recording_legal_set(uuid, boolean, text, text, text) to service_role;
grant execute on function public.zella_recording_in_plan(uuid) to service_role;
grant execute on function public.zella_recording_status(uuid, uuid) to service_role;
grant execute on function public.zella_business_recording_status(uuid) to authenticated, service_role;

-- every function is now exactly this file's, and the deletion reasons too
do $$ begin
  if (select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = 'public.provider_deletions'::regclass and c.conname = 'provider_deletions_reason_check')
     is distinct from $c$CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text, 'caller_opt_out'::text, 'opening_not_finished'::text])))$c$ then
    raise exception 'VERSION_MISMATCH: provider_deletions_reason_check is not this file''s version after applying it';
  end if;
end $$;
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_recording_in_plan(uuid)', 'affbb9c3b40dc02eb2c92887ae457ad5'), ('public.zella_recording_calls_trg()', '127fd72e7030df7ca0493b7fe4a71399'),
      ('public.zella_recording_status_body(uuid,boolean)', '45732871b7056760b6fa629f7e4802c3'), ('public.zella_business_recording_status(uuid)', 'd29d90e3c0875f5351e1b5a6b2aaa3e8'),
      ('public.zella_recording_status(uuid,uuid)', '34402326522196191fb43be84c1e9d85'), ('public.zella_recording_effective(uuid)', '58b136f8baa392fd5a55ec05799a18c5'),
      ('public.zella_call_greeting(uuid,text)', 'a399adfa1e2d372fa90c24fc6f05abe5'), ('public.zella_assistant_config(uuid)', '8855b416528f1a50618d982fb5ac77cf'),
      ('public.zella_recording_legal_set(uuid,boolean,text,text)', '094b114e5a1eb19fc3e6c8e78b28b9e5'), ('public.zella_recording_setting_guard()', '3afcbcb428b092af5bb5aab69bda972d'),
      ('public.zella_recording_policies(uuid)', '50ae7f5ab6a9ef4e3e2f7d388c0903bb'), ('public.zella_recording_disclosure_gaps(uuid)', 'f4fa65d7d779f640d2515b75a22000fc'),
      ('public.zella_recording_legal_set(uuid,boolean,text,text,text)', 'ff70f890ec79a96c881ff477c73778a5'),
      ('public.zella_call_recording_optout(text,uuid)', '6c083b13cf61ae106a2b3e6e8936791c'),
      ('public.zella_call_opening(uuid,text)', '6383b035ae4c5f70ff51bd9b8f321bb8'), ('public.zella_language_switch_prompt(uuid)', '4cbb01ee41001b7d6ba6e51be57d8a31'),
      ('public.zella_opening_seconds(uuid)', '0e7ce7094c391d75f82742c4a384b3e6'),
      ('public.zella_recording_provider_deletion_guard()', '8117b0f92255192e514ef807fcddf740'),
      ('public.zella_recording_optout_neutralize(uuid)', 'e16490ec1825bf42a8bc6c8e04bc68f8')) v(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.sig;
    end if;
  end loop;
end $$;
commit;
