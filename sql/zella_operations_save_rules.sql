-- Zella Voice: the Hours and services step's rules, in the database (Create Business, owner, 16 Dec 2026: "build it",
-- layout B; ARC-2, NN-6: the service rules were in the edge function only, which cut long text and dropped extra
-- services without a word).
--   zella_service_problem (new): the one rule for a service, as a stable code (DB-12): SERVICE_NAME_REQUIRED (an empty
--     name), SERVICE_NAME_TOO_LONG (over 120 characters), SERVICE_DETAIL_TOO_LONG (a description over 600 characters,
--     or a price or a usual length over 60). Empty description, price and usual length are fine.
--   zella_setup_save_operations (replaced): refuses, saving nothing,
--     SERVICES_TOO_MANY (over 100 services), a service by its rule above or SERVICE_DUPLICATE (two services with the same
--     name, ignoring case and spaces at the ends), with the service's place in the list (from 0) in the error's detail;
--     HOURS_CLOSE_BEFORE_OPEN (a time range that closes at or before it opens), with the weekday (0 Sunday) in the
--     detail; INVALID_INPUT (a weekday outside 0 to 6, or services that aren't a list); ABOUT_TOO_LONG (a description
--     of the business over 3000 characters); BOOKING_INVALID (a booking sent as anything but an object or null, a choice the step doesn't offer, or not a number:
--     usual length 15, 30, 45, 60, 90 or 120 minutes; gap 0, 5, 10, 15 or 30 minutes; shortest notice 0, 1, 2, 4, 24 or
--     48 hours; book up to 7, 14, 30, 60, 90 or 180 days; arrival window 0, 60, 120, 180 or 240 minutes). The hours' own rules (at most 3 a day, no overlap) stay in zella_replace_business_hours.
--     Everything else is unchanged.
-- Who can do what after it: unchanged. The save stays server only (an admin with businesses.manage); the rule function
-- is callable by the server only. Production, read only, 16 Dec 2026: the save is the version this file was written
-- against (md5 e45c1bba3ccbbe1776b94e8d72c39a92). No data is changed: services saved before stay as they are.
-- The replaced save must be exactly that version, or already this file's; otherwise VERSION_MISMATCH. It is archived
-- first (zella_function_archive). Safe to run twice. Read committed, under the zella_schema_change lock. Needs the owner's
-- approval (NN-4), together with the owner-provision-business deploy that puts the refusals in words.
-- Verify: tests/operations_save_rules/run.sh.
-- Rollback: sql/rollback/zella_operations_save_rules_rollback.sql (exact; ROLLBACK_DRIFT if anything changed after it).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_replace_business_hours(uuid, jsonb)') is null then raise exception 'VERSION_MISMATCH: zella_replace_business_hours is missing'; end if;
  if to_regprocedure('public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)') is null
     or md5(pg_get_functiondef('public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)'::regprocedure)) not in ('e45c1bba3ccbbe1776b94e8d72c39a92', '8190a660a6b95b4ec9f16a13afd08384') then
    raise exception 'VERSION_MISMATCH: zella_setup_save_operations is missing or not the version this file was written against';
  end if;
  if to_regprocedure('public.zella_service_problem(jsonb)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_service_problem(jsonb)'))) <> '16d81728f51e71f70616b180fc72aee6' then
    raise exception 'VERSION_MISMATCH: zella_service_problem exists and is not this file''s';
  end if;
end $$;

-- archive the replaced save (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_operations_save_rules', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = 'e45c1bba3ccbbe1776b94e8d72c39a92'
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_service_problem(p_service jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case
    when jsonb_typeof(p_service) is distinct from 'object' then 'SERVICE_NAME_REQUIRED'
    when nullif(btrim(coalesce(p_service ->> 'name', ''), E' \t\n\r\f\x0b'), '') is null then 'SERVICE_NAME_REQUIRED'
    when length(btrim(p_service ->> 'name', E' \t\n\r\f\x0b')) > 120 then 'SERVICE_NAME_TOO_LONG'
    when length(coalesce(p_service ->> 'description', '')) > 600 or length(coalesce(p_service ->> 'price', '')) > 60
      or length(coalesce(p_service ->> 'duration', '')) > 60 then 'SERVICE_DETAIL_TOO_LONG'
  end
$function$;
revoke all on function public.zella_service_problem(jsonb) from public, anon, authenticated;
grant execute on function public.zella_service_problem(jsonb) to service_role;

CREATE OR REPLACE FUNCTION public.zella_setup_save_operations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_agent uuid; c public.ai_agent_configs;
  v_booking jsonb := case when jsonb_typeof(p_input -> 'booking') = 'object' then p_input -> 'booking' end;
  v_services jsonb; v_problem text; r record;
begin
  if jsonb_typeof(p_input -> 'hours') is distinct from 'array' or jsonb_typeof(p_input -> 'knowledge') is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  -- the step's rules (zella_operations_save_rules): hours, services, the description and booking, before anything is written
  for r in select (h.e ->> 'weekday') wd, (h.e ->> 'opens') o, (h.e ->> 'closes') cl from jsonb_array_elements(p_input -> 'hours') h(e) loop
    -- a missing time, or one that isn't a time of day (99:99, 24:30), is bad input too: never an unknown that slips past
    -- the check, nor a raw cast error (CodeAnt on #852)
    if coalesce(r.wd, '') !~ '^[0-6]$' or coalesce(r.o, '') !~ '^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$'
       or coalesce(r.cl, '') !~ '^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$' then raise exception 'INVALID_INPUT'; end if;
    if r.cl::time <= r.o::time then raise exception 'HOURS_CLOSE_BEFORE_OPEN' using detail = r.wd; end if;
  end loop;
  v_services := p_input #> '{knowledge,services}';
  if v_services is not null and jsonb_typeof(v_services) <> 'array' then raise exception 'INVALID_INPUT'; end if;
  if coalesce(jsonb_array_length(v_services), 0) > 100 then raise exception 'SERVICES_TOO_MANY'; end if;
  for r in select s.e, s.n - 1 as idx from jsonb_array_elements(coalesce(v_services, '[]'::jsonb)) with ordinality s(e, n) loop
    v_problem := public.zella_service_problem(r.e);
    if v_problem is not null then raise exception '%', v_problem using detail = r.idx::text; end if;
    if exists (select 1 from jsonb_array_elements(v_services) with ordinality o(e, n)
                where o.n - 1 < r.idx and lower(btrim(o.e ->> 'name', E' \t\n\r\f\x0b')) = lower(btrim(r.e ->> 'name', E' \t\n\r\f\x0b'))) then
      raise exception 'SERVICE_DUPLICATE' using detail = r.idx::text;
    end if;
  end loop;
  if length(coalesce(p_input ->> 'about', '')) > 3000 then raise exception 'ABOUT_TOO_LONG'; end if;
  -- no booking (absent or null) is a business that doesn't take bookings; anything but an object is bad input, never
  -- read as opting out (CodeAnt on #852)
  if coalesce(jsonb_typeof(p_input -> 'booking'), 'null') not in ('object', 'null') then raise exception 'BOOKING_INVALID'; end if;
  -- a choice that is missing or null is refused too, never an unknown that slips past (CodeAnt on #852)
  if v_booking is not null and not coalesce((
       -- exactly the step's choices (web/src/onboardingConfig.js LENGTHS and ARRIVAL_WINDOW_OPTIONS, hoursSummary.js),
       -- each a JSON number
       jsonb_typeof(v_booking -> 'default_minutes') = 'number' and v_booking ->> 'default_minutes' in ('15', '30', '45', '60', '90', '120')
       and jsonb_typeof(v_booking -> 'buffer_minutes') = 'number' and v_booking ->> 'buffer_minutes' in ('0', '5', '10', '15', '30')
       and jsonb_typeof(v_booking -> 'min_notice_hours') = 'number' and v_booking ->> 'min_notice_hours' in ('0', '1', '2', '4', '24', '48')
       and jsonb_typeof(v_booking -> 'max_days_ahead') = 'number' and v_booking ->> 'max_days_ahead' in ('7', '14', '30', '60', '90', '180')
       and coalesce(jsonb_typeof(v_booking -> 'arrival_window_minutes'), 'number') = 'number'
       and coalesce(v_booking ->> 'arrival_window_minutes', '0') in ('0', '60', '120', '180', '240')), false) then
    raise exception 'BOOKING_INVALID';
  end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select a.id into v_agent from public.ai_agents a where a.business_id = p_business_id and a.agent_type = 'receptionist'
   order by a.is_default desc nulls last, a.created_at limit 1;
  if v_agent is null then raise exception 'NO_RECEPTIONIST'; end if;
  select * into c from public.ai_agent_configs where agent_id = v_agent;
  perform public.zella_replace_business_hours(p_business_id, p_input -> 'hours');
  update public.businesses set description = nullif(p_input ->> 'about', ''),
         setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('operations', coalesce(p_input -> 'setup', '{}'::jsonb)), updated_at = now()
   where id = p_business_id;
  if c.id is not null then
    update public.ai_agent_configs set knowledge_base = coalesce(knowledge_base, '{}'::jsonb) || (p_input -> 'knowledge'),
           appointment_rules = coalesce(appointment_rules, '{}'::jsonb) || coalesce(v_booking, '{}'::jsonb) || jsonb_build_object('takes_bookings', v_booking is not null),
           updated_at = now() where id = c.id;
  else
    insert into public.ai_agent_configs (agent_id, business_id, business_context, knowledge_base, appointment_rules, updated_at)
    values (v_agent, p_business_id, jsonb_build_object('business_name', b.name, 'industry_id', b.industry_id, 'timezone', b.timezone),
            p_input -> 'knowledge', coalesce(v_booking, '{}'::jsonb) || jsonb_build_object('takes_bookings', v_booking is not null), now());
  end if;
  perform public.zella_setup_save_done(p_business_id, 'operations', b.onboarding_status, 'industry_setup', v_actor, 'business.operations_updated',
    jsonb_build_object('entity_type', 'business', 'entity_id', p_business_id,
      'new_data', jsonb_build_object('hours', jsonb_array_length(p_input -> 'hours'),
        'services', coalesce(jsonb_array_length(v_services), 0),
        'details', coalesce(jsonb_array_length(case when jsonb_typeof(p_input #> '{setup,details}') = 'array' then p_input #> '{setup,details}' end), 0))), p_context);
  return jsonb_build_object('businessId', p_business_id, 'hours', jsonb_array_length(p_input -> 'hours'),
    'services', coalesce(jsonb_array_length(v_services), 0),
    'details', coalesce(jsonb_array_length(case when jsonb_typeof(p_input #> '{setup,details}') = 'array' then p_input #> '{setup,details}' end), 0));
end $function$;

-- each function is now exactly this file's (the save's grants are unchanged: CREATE OR REPLACE keeps them)
do $$ begin
  if md5(pg_get_functiondef('public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)'::regprocedure)) <> '8190a660a6b95b4ec9f16a13afd08384'
     or md5(pg_get_functiondef('public.zella_service_problem(jsonb)'::regprocedure)) <> '16d81728f51e71f70616b180fc72aee6' then
    raise exception 'VERSION_MISMATCH: the hours and services rules are not this file''s after applying it';
  end if;
end $$;
commit;
