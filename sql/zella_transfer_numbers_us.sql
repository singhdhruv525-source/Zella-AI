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
-- Existing rows are untouched (DB-5): a number saved before this file keeps working until a person changes it (other
-- routing changes on that receptionist still save). Applying it reports how many receptionists hold such a number
-- (a count only, never the numbers); the owner reviews them with this read only query:
--   select ag.business_id, k.key, public.zella_us_destination_problem(k.val)
--     from public.ai_agent_configs c join public.ai_agents ag on ag.id = c.agent_id
--     cross join lateral (values ('transfer_number', c.escalation_rules ->> 'transfer_number'),
--       ('fallback_number', c.escalation_rules ->> 'fallback_number'), ('transfer_to.phone', c.escalation_rules #>> '{transfer_to,phone}')) k(key, val)
--    where nullif(k.val, '') is not null and public.zella_us_destination_problem(k.val) is not null;
-- Not covered here: the on call phone (zella_on_call_now) and zella_transfer_destination at call time (it still
-- transfers to a saved number that predates this file); both are follow ups for the owner to decide.
-- Who can do what after it: unchanged (telephony.manage for call routing); fewer numbers are accepted.
-- Safe to run twice. Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_transfer_numbers_us_rollback.sql. Tests: tests/transfer_numbers_us/run.sh.
begin;
set local client_min_messages = notice;

do $$
declare s text; known constant jsonb := '{
  "public.zella_us_destination_problem(text)": "31193651d3ace0d13756f84b0b2b3777",
  "public.zella_agent_routing_guard()": "fcfca0e93f867feb99a5dff4d5715d24"
}';
begin
  if to_regprocedure('public.zella_normalize_e164(text)') is null then raise exception 'VERSION_MISMATCH: zella_normalize_e164 is missing'; end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'ai_agent_configs' and column_name = 'escalation_rules') then
    raise exception 'VERSION_MISMATCH: ai_agent_configs.escalation_rules is missing';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_us_destination_problem(p_number text)
returns text language plpgsql immutable set search_path = public as $$
declare n text := public.zella_normalize_e164(nullif(btrim(coalesce(p_number, '')), '')); v_npa text; v_nxx text;
begin
  -- a number typed with a country code other than +1 is international, even when zella_normalize_e164 would read its
  -- ten digits as a US number (+33 1234 5678 is not +1 331 234 5678)
  if btrim(coalesce(p_number, '')) ~ '^\+' and btrim(p_number) !~ '^\+1' then return 'INTERNATIONAL'; end if;
  if n is null then return 'NOT_A_NUMBER'; end if;
  if n !~ '^\+1' then return 'INTERNATIONAL'; end if;
  if n !~ '^\+1[2-9][0-9]{2}[2-9][0-9]{6}$' then return 'NOT_A_NUMBER'; end if;
  v_npa := substr(n, 3, 3); v_nxx := substr(n, 6, 3);
  if v_npa ~ '^[2-9]11$' then return 'NOT_A_NUMBER'; end if;
  if v_npa in ('900', '976') or v_nxx = '976' then return 'PREMIUM'; end if;
  if v_npa = any (array[
       -- Canada
       '204','226','236','249','250','257','263','273','289','306','343','354','365','367','368','382','387','403','416',
       '418','428','431','437','438','450','460','468','474','506','514','519','537','548','579','581','584','587','600',
       '604','613','622','639','647','672','683','705','709','742','753','778','780','782','807','819','825','867','873',
       '879','902','905','942',
       -- the Caribbean and Bermuda
       '242','246','264','268','284','345','441','473','649','658','664','721','758','767','784','809','829','849','868',
       '869','876',
       -- inbound international services
       '456']) then
    return 'NOT_US';
  end if;
  return null;
end $$;
revoke all on function public.zella_us_destination_problem(text) from public, anon;
grant execute on function public.zella_us_destination_problem(text) to authenticated, service_role;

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
