-- Zella Voice: transfer and fallback numbers are US numbers only at launch (ADMIN_GAPS #7, gaps-B AI-4; owner decision
-- D3; AI-14, BIZ-8). Toll fraud guard.
-- Before: zella_admin_routing_save accepted any E.164 number of 8 to 15 digits (zella_normalize_e164), so +44, +882,
-- the Caribbean's +1 876 or 809 and premium rate 900 numbers could be saved as the place callers are transferred to;
-- the setup wizard's sync wrote escalation_rules directly (service role) with the same shape check only.
-- Now:
--   zella_us_destination_problem(p_number) -> null when the number is a US number Zella Voice may transfer to, else a
--     stable code: NOT_A_NUMBER (not a valid North American number: N11 or 0/1 area codes, 0/1 exchanges, junk),
--     INTERNATIONAL (any country code other than +1), NOT_US (+1 numbers outside the United States: Canada, the
--     Caribbean and Bermuda, and 456 inbound international), PREMIUM (the 900 area code, the 976 exchange in any area
--     code, and 976 as an area code). US territories on +1 (Puerto Rico, US Virgin Islands, Guam, Northern Mariana
--     Islands, American Samoa) and toll free numbers are allowed. The +1 lists follow the North American Numbering Plan
--     administrator's assignments as known on 2 Dec 2026; a new non-US area code must be added here and in the edge
--     function's copy (web/supabase/functions/owner-provision-business/us_number.ts; a test compares the two on all
--     900 area codes).
--   trigger zella_agent_routing_guard_trg (before insert or update of escalation_rules on ai_agent_configs) refuses a
--     transfer number (transfer_number, or the older transfer_to.phone) with TRANSFER_NUMBER_NOT_ALLOWED and a fallback
--     number with FALLBACK_NUMBER_NOT_ALLOWED, whenever the number is new or changed. Every writer is covered:
--     zella_admin_routing_save (the database function the admin's Call routing saves through), the setup wizard's
--     sync and any other service role write.
--   zella_admin_routing_save keeps a number that comes back exactly as saved and checks a new or changed one
--     (INVALID_TRANSFER_NUMBER, INVALID_FALLBACK_NUMBER), so the admin's Call routing, which resubmits the saved numbers
--     with every edit, still saves hours, route and fallback changes next to a number saved before.
--   zella_us_e164(p_number): a transfer or fallback number as a valid US number in E.164, or null (L8). The admin's
--     Call routing, the setup migration (preview and apply) and zella_transfer_destination use it. A plus sign anywhere
--     but first is refused before the formatting is removed, so "(+33) 12345678" is never read as +1 331 234 5678.
--   Surrounding spaces, tabs and line breaks are removed before the country code is read.
--   zella_normalize_e164 is not changed: inbound number matching (zella_business_for_number, and its check that a
--     paused or stopped registered number never falls back to another business), registering a Zella Voice number and
--     on call phones keep production's version. L8 covers outbound transfer and fallback destinations only.
-- Existing rows are not rewritten (DB-5), but owner decision L8 decides what they do: at call time
-- zella_transfer_destination reads a saved transfer or fallback number through zella_us_e164, which accepts valid US
-- numbers only, so a saved non-US transfer or fallback number (another country, Canada, the Caribbean, Bermuda) stops working:
-- the receptionist says it can't connect the caller and takes a message (reason no_valid_number). A saved premium
-- number (900, 976) is still a valid US number there and keeps working until a person replaces it. Other
-- routing changes on that receptionist still save: the trigger and zella_admin_routing_save check a number only when it
-- is new or changed. Applying it reports how many receptionists hold such a number (a count only, never the numbers);
-- the owner reviews them, and replaces each one, with this read only query:
--   select ag.business_id, k.key, public.zella_us_destination_problem(k.val)
--     from public.ai_agent_configs c join public.ai_agents ag on ag.id = c.agent_id
--     cross join lateral (values ('transfer_number', c.escalation_rules ->> 'transfer_number'),
--       ('fallback_number', c.escalation_rules ->> 'fallback_number'), ('transfer_to.phone', c.escalation_rules #>> '{transfer_to,phone}')) k(key, val)
--    where nullif(k.val, '') is not null and public.zella_us_destination_problem(k.val) is not null;
-- Not covered here: the on call phone (zella_on_call_now, zella_on_call_save, and zella_transfer_destination when it
-- hands a call to the on call person keep zella_normalize_e164), a follow up for the owner to decide.
-- Who can do what after it: unchanged (telephony.manage for call routing); fewer numbers are accepted. The new
-- functions are executable by service_role only (SEC-6); the rollback drops them, grants included.
-- Safe to run twice. Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_transfer_numbers_us_rollback.sql. Tests: tests/transfer_numbers_us/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- ai_agent_configs carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';
set local client_min_messages = notice;

do $$
declare s text; known constant jsonb := '{
  "public.zella_nanp_area_not_us(text)": "a11498fa5b592b98367a0af2e94e324f",
  "public.zella_nanp_digits(text)": "fc429f6ee95e3dff88179da065d764ef",
  "public.zella_us_e164(text)": "54d94af16fdcd82d659555029766e22c",
  "public.zella_us_destination_problem(text)": "fbb10fbf9e0660953403dfc643b93bcc",
  "public.zella_agent_routing_guard()": "fcfca0e93f867feb99a5dff4d5715d24"
}';
  -- functions this file replaces: [production's md5, this file's md5]
  replaced constant jsonb := '{
  "public.zella_config_migration_preview(uuid)": ["d26eb557c9c7eba9aad6b88051f0316b", "281d35c434635897b73a6f6bd91c39b0"],
  "public.zella_config_migration_apply(uuid)": ["0e3657452f967fca3d57aae6a31043e5", "edd0318b1634a2ac89bfeb3214d6977a"],
  "public.zella_admin_routing_save(uuid,jsonb,text)": ["481212ddb7e82c833347b276ae5110cd", "73926182e0ff0a8c3432ca64a5aa511d"],
  "public.zella_transfer_destination(text,text,text,text)": ["fdf4a4dabb2e55b1d82237c6be2deb9f", "9d3e7323b6afb696564d1fbad550ed9d"]
}';
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'ai_agent_configs' and column_name = 'escalation_rules') then
    raise exception 'VERSION_MISMATCH: ai_agent_configs.escalation_rules is missing';
  end if;
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(to_regprocedure(s))) not in (replaced -> s ->> 0, replaced -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
    if md5(pg_get_functiondef(to_regprocedure(s))) = replaced -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_transfer_numbers_us', s, pg_get_functiondef(to_regprocedure(s)), replaced -> s ->> 0) on conflict (migration, signature) do nothing;
    end if;
  end loop;
end $$;

-- +1 area codes outside the United States: the one list (the edge function's copy is compared by the test)
create or replace function public.zella_nanp_area_not_us(p_area text)
returns boolean language sql immutable set search_path = public as $$
  select p_area = any (array[
       -- Canada
       '204','226','236','249','250','257','263','273','289','306','343','354','365','367','368','382','387','403','416',
       '418','428','431','437','438','450','460','468','474','506','514','519','537','548','579','581','584','587','600',
       '604','613','622','639','647','672','683','705','709','742','753','778','780','782','807','819','825','867','873',
       '879','902','905','942',
       -- the Caribbean and Bermuda
       '242','246','264','268','284','345','441','473','649','658','664','721','758','767','784','809','829','849','868',
       '869','876',
       -- inbound international services
       '456'])
$$;

-- the digits of a North American number, 1 and ten digits when it has that shape; null for any other country code
-- (a number typed with + and a code other than 1 is never read as a US number: +33 1234 5678 is not +1 331 234 5678),
-- and null for a plus sign anywhere but first, before the formatting is removed ((+33) 12345678 is not +1 331 234 5678)
create or replace function public.zella_nanp_digits(p_number text)
returns text language sql immutable set search_path = public as $$
  select case
    when v = '' then null
    when v ~ '.\+' then null
    when v ~ '^\+' and v !~ '^\+1' then null
    when v ~ '^\+1' then nullif(regexp_replace(v, '[^0-9]', '', 'g'), '')
    when length(regexp_replace(v, '[^0-9]', '', 'g')) = 10 then '1' || regexp_replace(v, '[^0-9]', '', 'g')
    else nullif(regexp_replace(v, '[^0-9]', '', 'g'), '') end
  from (select regexp_replace(coalesce(p_number, ''), '^\s+|\s+$', '', 'g') v) x   -- spaces, tabs and line breaks around it
$$;

-- L8 (owner, 2 Dec 2026): a transfer or fallback number as a valid US number in E.164, or null. Callers refuse null
-- with their own code (INVALID_TRANSFER_NUMBER, INVALID_FALLBACK_NUMBER; at call time reason no_valid_number). Premium
-- numbers are valid US numbers here; zella_us_destination_problem refuses them as transfer destinations.
-- zella_normalize_e164 is not changed: inbound number matching (zella_business_for_number), registering a Zella Voice
-- number and on call phones keep it, as L8 covered outbound transfer and fallback destinations only.
create or replace function public.zella_us_e164(p_number text)
returns text language sql immutable set search_path = public as $$
  select case when d ~ '^1[2-9][0-9]{2}[2-9][0-9]{6}$' and substr(d, 2, 3) !~ '^[2-9]11$'
                   and not public.zella_nanp_area_not_us(substr(d, 2, 3)) then '+' || d end
  from (select public.zella_nanp_digits(p_number) d) x;
$$;
revoke all on function public.zella_us_e164(text) from public, anon, authenticated;
grant execute on function public.zella_us_e164(text) to service_role;

create or replace function public.zella_us_destination_problem(p_number text)
returns text language plpgsql immutable set search_path = public as $$
declare v text := regexp_replace(coalesce(p_number, ''), '^\s+|\s+$', '', 'g'); d text; v_npa text; v_nxx text;
begin
  if v ~ '^\+' and v !~ '^\+1' then return 'INTERNATIONAL'; end if;
  d := public.zella_nanp_digits(v);
  if d is null or d !~ '^1[2-9][0-9]{2}[2-9][0-9]{6}$' then return 'NOT_A_NUMBER'; end if;
  v_npa := substr(d, 2, 3); v_nxx := substr(d, 5, 3);
  if v_npa ~ '^[2-9]11$' then return 'NOT_A_NUMBER'; end if;
  if v_npa in ('900', '976') or v_nxx = '976' then return 'PREMIUM'; end if;
  if public.zella_nanp_area_not_us(v_npa) then return 'NOT_US'; end if;
  return null;
end $$;
-- SEC-6: execute is revoked from everyone and granted to service_role only. The callers are security definer functions
-- (zella_admin_routing_save, zella_agent_routing_guard, the setup migration's preview and apply,
-- zella_transfer_destination), which run as their owner; no signed in user, web code or edge code calls these directly
-- (the edge function has its own copy, us_number.ts)
revoke all on function public.zella_nanp_area_not_us(text) from public, anon, authenticated;
revoke all on function public.zella_nanp_digits(text) from public, anon, authenticated;
revoke all on function public.zella_us_destination_problem(text) from public, anon, authenticated;
grant execute on function public.zella_nanp_area_not_us(text) to service_role;
grant execute on function public.zella_nanp_digits(text) to service_role;
grant execute on function public.zella_us_destination_problem(text) to service_role;

-- the setup migration preview's words for a refused number
do $$
declare d text := pg_get_functiondef('public.zella_config_migration_preview(uuid)'::regprocedure);
begin
  if md5(d) = 'd26eb557c9c7eba9aad6b88051f0316b' then
    if position('public.zella_normalize_e164(v_pick)' in d) = 0 then raise exception 'VERSION_MISMATCH: zella_config_migration_preview lacks the text this file changes'; end if;
    d := replace(d, 'The setup number is not a valid phone number with country code.', 'The setup number is not a valid US phone number. Transfers go to US numbers only.');
    d := replace(d, 'public.zella_normalize_e164(v_pick)', 'public.zella_us_e164(v_pick)');
    execute d;
  end if;
end $$;

-- the setup migration's apply writes the setup transfer number through the same US check (the preview calls one that
-- isn't a US number needs_fix)
do $$
declare d text := pg_get_functiondef('public.zella_config_migration_apply(uuid)'::regprocedure);
begin
  if md5(d) = '0e3657452f967fca3d57aae6a31043e5' then
    if position('public.zella_normalize_e164(v_pick)' in d) = 0 then raise exception 'VERSION_MISMATCH: zella_config_migration_apply lacks the text this file changes'; end if;
    d := replace(d, 'public.zella_normalize_e164(v_pick)', 'public.zella_us_e164(v_pick)');
    execute d;
  end if;
end $$;

-- at call time a saved transfer or fallback number must be a valid US number (L8: a saved non-US one is not dialed,
-- reason no_valid_number); the on call phone keeps zella_normalize_e164 (on call policy is the owner's follow up)
do $$
declare d text := pg_get_functiondef('public.zella_transfer_destination(text,text,text,text)'::regprocedure);
  o constant text := E'  v_e164 := public.zella_normalize_e164(v_number);\n';
begin
  if md5(d) = 'fdf4a4dabb2e55b1d82237c6be2deb9f' then
    if position(o in d) = 0 then raise exception 'VERSION_MISMATCH: zella_transfer_destination lacks the text this file changes'; end if;
    d := replace(d, o, E'  -- zella_transfer_numbers_us (L8): a transfer or fallback number must be a valid US number; the on call phone keeps\n'
                    || E'  -- the earlier check\n'
                    || E'  v_e164 := case when v_on_call then public.zella_normalize_e164(v_number) else public.zella_us_e164(v_number) end;\n');
    execute d;
  end if;
end $$;

-- the admin's Call routing resubmits the saved numbers with every edit: a number that comes back exactly as saved is
-- kept as it is (the older transfer_to.phone too, left in its key), so hours, route or fallback edits still save next
-- to a number saved before L8; a new or changed number
-- must be a valid US number (INVALID_TRANSFER_NUMBER, INVALID_FALLBACK_NUMBER), as the trigger below checks for every writer
do $$
declare s constant text := 'public.zella_admin_routing_save(uuid,jsonb,text)'; d text := pg_get_functiondef(s::regprocedure);
  r jsonb;
  edits constant jsonb := jsonb_build_array(
    jsonb_build_array(
      E'  if v_num is not null and public.zella_normalize_e164(v_num) is null then raise exception \'INVALID_TRANSFER_NUMBER\'; end if;\n  if v_fb is not null and public.zella_normalize_e164(v_fb) is null then raise exception \'INVALID_FALLBACK_NUMBER\'; end if;\n',
      E'  -- zella_transfer_numbers_us: a number resubmitted exactly as saved is kept; a new or changed one must be a valid US\n  -- number (L8). The older transfer_to.phone, which zella_admin_routing_get shows when transfer_number is empty, stays\n  -- where it is when it comes back unchanged\n  if v_num is not null and nullif(v_old ->> \'transfer_number\', \'\') is null and v_num = btrim(v_old #>> \'{transfer_to,phone}\') then\n    v_num := null;\n  elsif v_num is not null and v_num is distinct from (v_old ->> \'transfer_number\') then\n    v_num := public.zella_us_e164(v_num);\n    if v_num is null then raise exception \'INVALID_TRANSFER_NUMBER\'; end if;\n  end if;\n  if v_fb is not null and v_fb is distinct from (v_old ->> \'fallback_number\') then\n    v_fb := public.zella_us_e164(v_fb);\n    if v_fb is null then raise exception \'INVALID_FALLBACK_NUMBER\'; end if;\n  end if;\n'),
    jsonb_build_array(E'\'transfer_number\', coalesce(public.zella_normalize_e164(v_num), \'\'),', E'\'transfer_number\', coalesce(v_num, \'\'),'),
    jsonb_build_array(E'\'fallback_number\', coalesce(public.zella_normalize_e164(v_fb), \'\'),', E'\'fallback_number\', coalesce(v_fb, \'\'),'));
begin
  if md5(d) = '481212ddb7e82c833347b276ae5110cd' then
    for r in select value from jsonb_array_elements(edits) loop
      if position(r ->> 0 in d) = 0 then raise exception 'VERSION_MISMATCH: % lacks the text this file changes', s; end if;
      d := replace(d, r ->> 0, r ->> 1);
    end loop;
    execute d;
  end if;
  if md5(pg_get_functiondef(s::regprocedure)) <> '73926182e0ff0a8c3432ca64a5aa511d' then
    raise exception 'VERSION_MISMATCH: % did not come out as expected', s;
  end if;
end $$;

create or replace function public.zella_agent_routing_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  n jsonb := coalesce(new.escalation_rules, '{}'::jsonb);
  o jsonb := case when tg_op = 'UPDATE' then coalesce(old.escalation_rules, '{}'::jsonb) else '{}'::jsonb end;
begin
  if nullif(n ->> 'transfer_number', '') is not null and (n ->> 'transfer_number') is distinct from (o ->> 'transfer_number')
     and public.zella_us_destination_problem(n ->> 'transfer_number') is not null then
    raise exception 'TRANSFER_NUMBER_NOT_ALLOWED';
  end if;
  if nullif(n #>> '{transfer_to,phone}', '') is not null and (n #>> '{transfer_to,phone}') is distinct from (o #>> '{transfer_to,phone}')
     and public.zella_us_destination_problem(n #>> '{transfer_to,phone}') is not null then
    raise exception 'TRANSFER_NUMBER_NOT_ALLOWED';
  end if;
  if nullif(n ->> 'fallback_number', '') is not null and (n ->> 'fallback_number') is distinct from (o ->> 'fallback_number')
     and public.zella_us_destination_problem(n ->> 'fallback_number') is not null then
    raise exception 'FALLBACK_NUMBER_NOT_ALLOWED';
  end if;
  return new;
end $$;
revoke all on function public.zella_agent_routing_guard() from public, anon, authenticated;
drop trigger if exists zella_agent_routing_guard_trg on public.ai_agent_configs;
create trigger zella_agent_routing_guard_trg before insert or update of escalation_rules on public.ai_agent_configs
  for each row execute function public.zella_agent_routing_guard();

-- the saved numbers this rule would refuse: a count for the owner, never the numbers (PRV-7)
do $$
declare v integer;
begin
  select count(distinct c.id) into v
    from public.ai_agent_configs c
    cross join lateral (values (c.escalation_rules ->> 'transfer_number'), (c.escalation_rules ->> 'fallback_number'),
                               (c.escalation_rules #>> '{transfer_to,phone}')) k(val)
   where nullif(k.val, '') is not null and public.zella_us_destination_problem(k.val) is not null;
  raise notice 'receptionists whose saved transfer or fallback number this rule would refuse: %', v;
end $$;

commit;
