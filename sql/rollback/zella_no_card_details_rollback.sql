-- Undoes sql/zella_no_card_details.sql exactly: zella_brain_prompt(uuid) goes back to production's version
-- (md5(pg_get_functiondef) 87466ed3ae42a7f4767fbcae7de238c0, sql/zella_automation_completion.sql), with its grants.
-- After it, the receptionist's instructions no longer end with the PAYMENT DETAILS section. No rows change.
-- When the file was applied on sql/zella_ai_dates.sql's version (50db56ff2d0d602076aae88460a4e740, ai_dates first in
-- deploy order), that version comes back instead, exactly, from zella_function_archive, so ai_dates' own rollback can
-- run after it. The function must be exactly one of the migration's versions (f422c62d04b901e71e31db037da6a3a7,
-- bd1a67bb9d06f3bff2395e2d02149bb2; the owner's wording of 8 Dec 2026, D-260), or the first draft's on production's
-- (291dd344249d98c486c88edde1327297, the fixed English sentence, which kept no archive), or already one it was written
-- for, otherwise ROLLBACK_DRIFT and nothing changes.
-- Runs at read committed only, under the schema change lock. Safe to run twice. Run with sql/rollback/run.sh, with the owner's
-- approval (it changes the live receptionist's instructions).
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s constant text := 'public.zella_brain_prompt(uuid)'; h text; a text;
  -- this file's version -> the version it was applied to
  back constant jsonb := '{"f422c62d04b901e71e31db037da6a3a7": "87466ed3ae42a7f4767fbcae7de238c0",
                           "bd1a67bb9d06f3bff2395e2d02149bb2": "50db56ff2d0d602076aae88460a4e740",
                           "291dd344249d98c486c88edde1327297": "87466ed3ae42a7f4767fbcae7de238c0"}';
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if h in (select value from jsonb_each_text(back)) then   -- not applied, or already rolled back
    delete from public.zella_function_archive where migration = 'zella_no_card_details';
    return;
  end if;
  if not back ? h then
    raise exception 'ROLLBACK_DRIFT: % has changed since this migration (%)', s, h;
  end if;
  select definition into a from public.zella_function_archive where migration = 'zella_no_card_details' and signature = s;
  if a is not null then
    if md5(a) <> back ->> h then raise exception 'ROLLBACK_DRIFT: the archived % is not the version this file was applied to', s; end if;
    execute a;
  elsif h = '291dd344249d98c486c88edde1327297' then
    -- applied by this file's first draft (the fixed English sentence), which kept no archive: production's definition,
    -- as that version wrote it
    execute $def$CREATE OR REPLACE FUNCTION public.zella_brain_prompt(p_business_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare t text; n text;
begin
  t := public.zella_brain_prompt_base(p_business_id);
  select string_agg('- ' || message, E'\n' order by created_at) into n
    from public.live_notices where business_id = p_business_id and cleared_at is null and ends_at > now();
  if n is not null then
    t := t || E'\nRIGHT NOW (this overrides anything above about availability; tell callers when it matters)\n' || n
           || E'\nDo not offer or confirm a booking or table that conflicts with this. Offer another day, a callback, or take a message.\n';
  end if;
  return t;
end $function$
$def$;
  else
    raise exception 'ROLLBACK_DRIFT: the archived % is missing', s;
  end if;
  if md5(pg_get_functiondef(s::regprocedure)) <> back ->> h then
    raise exception 'ROLLBACK_DRIFT: % was not restored exactly', s;
  end if;
  delete from public.zella_function_archive where migration = 'zella_no_card_details';
  revoke execute on function public.zella_brain_prompt(uuid) from public, anon, authenticated;
  grant execute on function public.zella_brain_prompt(uuid) to service_role;
end $$;
commit;
