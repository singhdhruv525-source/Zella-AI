-- Zella Voice: Create Business saves places in the United States only (Create Business step 1, D-298; BIZ-8 "United
-- States only at launch"; ARC-2/NN-6: the rule was on the screen only, now the database decides).
--   1. zella_launch_place_problem(country, state, time zone) (new): the one list of what Create Business offers. It
--      answers COUNTRY_NOT_OFFERED, STATE_NOT_OFFERED or TIMEZONE_NOT_OFFERED (DB-12), or null when every given value is
--      offered. A null value is not checked. Country: US. State: the 50 state codes and DC, upper case. Time zone: the
--      eight US zones step 1 offers (web/src/wizard/usPlaces.js; web/tests/usPlacesDb.test.mjs keeps the two lists equal).
--      Not callable by signed in people or the public (SEC-6); only the save below uses it.
--   2. zella_setup_save_business (replaced): before anything is written, a country, state or time zone the save sets or
--      changes must be offered; a refusal saves nothing. A value saved before this rule (one production business has
--      Asia/Calcutta) is kept while it isn't changed, so opening and saving an older business never breaks.
--   Not changed: the CRM's own settings save (zella_save_business_profile) still takes any valid country and time zone;
--   it adopts this list when the CRM settings screen is rebuilt (D-298). The platform stays multi-country ready: a new
--   country is a reviewed change to this list (BIZ-8).
-- Who can do what after it: unchanged (the save is still server only, for an admin with businesses.manage).
-- The replaced function must be exactly the version this file was written against, or already this file's; otherwise
-- VERSION_MISMATCH. It is archived first (zella_function_archive). Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4), together with the owner-provision-business deploy that
-- puts the new refusals in words. No data is changed. Verify: tests/us_places/run.sh.
-- Rollback: sql/rollback/zella_us_places_rollback.sql (exact; ROLLBACK_DRIFT if the save changed after this file).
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
  if to_regprocedure('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)') is null
     or md5(pg_get_functiondef('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'::regprocedure))
        not in ('ac9bc046f557b87537d2e3126b354e29', 'b5af95c4f26a61702793069324b2bc20') then
    raise exception 'VERSION_MISMATCH: zella_setup_save_business is missing or not the version this file was written against';
  end if;
end $$;

-- archive the replaced save (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_us_places', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = 'ac9bc046f557b87537d2e3126b354e29'
on conflict (migration, signature) do nothing;

-- 1. the one list of places Create Business offers
CREATE OR REPLACE FUNCTION public.zella_launch_place_problem(p_country text, p_state text, p_timezone text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p_country is not null and p_country <> 'US' then 'COUNTRY_NOT_OFFERED'
    when p_state is not null and p_state <> all (array[
      'AL', 'AK', 'AZ', 'AR', 'CA', 'CO', 'CT', 'DE', 'DC', 'FL', 'GA', 'HI', 'ID', 'IL', 'IN', 'IA', 'KS', 'KY', 'LA', 'ME', 'MD',
      'MA', 'MI', 'MN', 'MS', 'MO', 'MT', 'NE', 'NV', 'NH', 'NJ', 'NM', 'NY', 'NC', 'ND', 'OH', 'OK', 'OR', 'PA', 'RI', 'SC',
      'SD', 'TN', 'TX', 'UT', 'VT', 'VA', 'WA', 'WV', 'WI', 'WY']) then 'STATE_NOT_OFFERED'
    when p_timezone is not null and p_timezone <> all (array[
      'America/New_York', 'America/Chicago', 'America/Denver', 'America/Phoenix', 'America/Los_Angeles', 'America/Anchorage',
      'America/Adak', 'Pacific/Honolulu']) then 'TIMEZONE_NOT_OFFERED'
  end
$function$;
revoke all on function public.zella_launch_place_problem(text, text, text) from public, anon, authenticated;

-- 2. Create Business's save checks a place it sets or changes
CREATE OR REPLACE FUNCTION public.zella_setup_save_business(p_actor uuid, p_business_id uuid, p_values jsonb, p_creation_key uuid, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor);
  v_id uuid := p_business_id; v_before text; b public.businesses; v_draft jsonb; v_industry uuid; v_changed boolean;
  v_old jsonb := '{}'; v_new jsonb := '{}'; v_contacts text[] := '{}'; k text; v_was jsonb; v_now jsonb; v_problem text;
  -- named only in the audit, never their values (DB-13, PRV-2); the website too, since a URL can carry credentials (CWE-532)
  v_contact constant text[] := array['email', 'phone', 'website', 'address_line_1', 'address_line_2', 'postal_code'];
  v_cols constant text[] := array['name', 'legal_name', 'industry_id', 'email', 'phone', 'website', 'address_line_1', 'address_line_2',
                                  'city', 'state', 'postal_code', 'country', 'timezone'];
begin
  if jsonb_typeof(p_values) is distinct from 'object' or nullif(p_values ->> 'name', '') is null then raise exception 'INVALID_INPUT'; end if;
  begin v_industry := (p_values ->> 'industry_id')::uuid; exception when others then raise exception 'INDUSTRY_NOT_FOUND'; end;
  -- the United States only at launch (BIZ-8, D-298): a country, state or time zone this save sets or changes must be one
  -- Create Business offers; a value saved before the rule is kept while it isn't changed. Nothing is saved on a refusal.
  if v_id is not null then select * into b from public.businesses where id = v_id for update;   -- a new business: b is empty
  -- a retry of a first save (a creation key already used) compares with the draft it made, so a draft saved before the
  -- rule comes back as any retry does (CodeAnt on #831); the draft lookup below still decides what is returned
  elsif p_creation_key is not null then select * into b from public.businesses where creation_key = p_creation_key;
  end if;
  v_problem := public.zella_launch_place_problem(
    case when nullif(p_values ->> 'country', '') is distinct from b.country then nullif(p_values ->> 'country', '') end,
    case when nullif(p_values ->> 'state', '') is distinct from b.state then nullif(p_values ->> 'state', '') end,
    case when nullif(p_values ->> 'timezone', '') is distinct from b.timezone then nullif(p_values ->> 'timezone', '') end);
  if v_problem is not null then raise exception '%', v_problem; end if;
  if v_id is null then
    begin
      v_draft := case when p_creation_key is null then public.zella_create_business_draft(p_values) || jsonb_build_object('existing', false)
                      else public.zella_create_business_draft(p_values, p_creation_key) end;
    exception when others then
      if sqlerrm like '%INDUSTRY_NOT_FOUND%' then raise exception 'INDUSTRY_NOT_FOUND'; end if;
      raise;
    end;
    v_id := (v_draft ->> 'business_id')::uuid;
    if coalesce((v_draft ->> 'existing')::boolean, false) then
      -- a retry of the first save (BIZ-14): a draft made with this key is returned as it is, nothing written; a key whose
      -- business is past the draft stage is never used to change it (CREATION_KEY_USED)
      select * into b from public.businesses where id = v_id;
      if not found or b.cancelled_at is not null or coalesce(b.is_active, false)
         or b.onboarding_status not in ('started', 'business_info', 'owner_setup', 'industry_setup', 'ai_setup', 'communications_setup', 'automation_setup') then
        raise exception 'CREATION_KEY_USED';
      end if;
      perform set_config('zella.actor', '', true);
      return jsonb_build_object('businessId', v_id, 'created', false, 'industryChanged', false,
        'values', (select jsonb_object_agg(c.col, coalesce(to_jsonb(b) ->> c.col, '')) from unnest(v_cols) as c(col)));   -- as stored, read only
    else
      select * into b from public.businesses where id = v_id for update;
      foreach k in array v_cols loop
        v_now := nullif(p_values -> k, '""'::jsonb);
        if k = any (v_contact) then if v_now is not null then v_contacts := v_contacts || k; end if; continue; end if;
        v_new := v_new || jsonb_build_object(k, v_now);
      end loop;
      if cardinality(v_contacts) > 0 then v_new := v_new || jsonb_build_object('contact_fields_changed', to_jsonb(v_contacts)); end if;
      perform public.zella_setup_save_done(v_id, 'business', null, null, v_actor, 'business.draft_created',
        jsonb_build_object('entity_type', 'business', 'entity_id', v_id, 'new_data', v_new), p_context);
      return jsonb_build_object('businessId', v_id, 'created', true, 'industryChanged', false, 'values', p_values);
    end if;
  end if;

  select * into b from public.businesses where id = v_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_before := case when p_business_id is null then null else b.onboarding_status end;
  v_changed := b.industry_id is distinct from v_industry;
  if v_changed then
    if b.onboarding_status in ('testing', 'ready', 'active') then raise exception 'INDUSTRY_LOCKED'; end if;
    begin
      perform public.zella_change_business_industry(v_id, v_industry);
    exception when others then
      if sqlerrm like '%INDUSTRY_NOT_FOUND%' then raise exception 'INDUSTRY_NOT_FOUND'; end if;
      raise;
    end;
  end if;
  update public.businesses set
    name = nullif(p_values ->> 'name', ''), legal_name = nullif(p_values ->> 'legal_name', ''), email = nullif(p_values ->> 'email', ''),
    phone = nullif(p_values ->> 'phone', ''), website = nullif(p_values ->> 'website', ''), address_line_1 = nullif(p_values ->> 'address_line_1', ''),
    address_line_2 = nullif(p_values ->> 'address_line_2', ''), city = nullif(p_values ->> 'city', ''), state = nullif(p_values ->> 'state', ''),
    postal_code = nullif(p_values ->> 'postal_code', ''), country = nullif(p_values ->> 'country', ''), timezone = nullif(p_values ->> 'timezone', ''),
    updated_at = now()
   where id = v_id;
  -- what changed (BIZ-17): before and after of each field, a contact field named only (DB-13, PRV-2)
  foreach k in array v_cols loop
    v_was := coalesce(to_jsonb(b) -> k, 'null'::jsonb);
    v_now := coalesce(nullif(p_values -> k, '""'::jsonb), 'null'::jsonb);
    if v_was = v_now or (jsonb_typeof(v_was) = 'string' and jsonb_typeof(v_now) = 'string' and v_was #>> '{}' = v_now #>> '{}') then continue; end if;
    if k = any (v_contact) then v_contacts := v_contacts || k; continue; end if;
    v_old := v_old || jsonb_build_object(k, v_was); v_new := v_new || jsonb_build_object(k, v_now);
  end loop;
  if cardinality(v_contacts) > 0 then v_new := v_new || jsonb_build_object('contact_fields_changed', to_jsonb(v_contacts)); end if;
  perform public.zella_setup_save_done(v_id, 'business', v_before, null, v_actor, case when v_changed then 'business.industry_changed' else 'business.updated' end,
    jsonb_build_object('entity_type', 'business', 'entity_id', v_id, 'old_data', v_old, 'new_data', v_new), p_context);
  return jsonb_build_object('businessId', v_id, 'created', false, 'industryChanged', v_changed, 'values', p_values);
end $function$;

-- the save is now exactly this file's (grants are unchanged: CREATE OR REPLACE keeps them)
do $$ begin
  if md5(pg_get_functiondef('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'::regprocedure)) <> 'b5af95c4f26a61702793069324b2bc20' then
    raise exception 'VERSION_MISMATCH: zella_setup_save_business is not this file''s version after applying it';
  end if;
  if public.zella_launch_place_problem('US', 'TX', 'America/Chicago') is not null
     or public.zella_launch_place_problem('CA', null, null) is distinct from 'COUNTRY_NOT_OFFERED' then
    raise exception 'VERSION_MISMATCH: the list of places does not answer as written';
  end if;
end $$;
commit;
