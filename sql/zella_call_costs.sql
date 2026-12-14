-- Zella Voice: each call's cost as Vapi reports it, kept per business (owner, 14 Dec 2026, D-293: "Cartesia should also
-- be used separately for every business": each business's voice use and cost counted on its own, through one account;
-- CST-1, CST-3). The voice-rules edge function reads the cost from Vapi's end-of-call report (_shared/vapi-call-events.js
-- planCallCost) and calls 1 after recording the call.
--   1. zella_record_call_cost(provider call id, total, transport, stt, llm, tts, vapi, voice provider, tts characters)
--      (server only): money in whole millionths of a US dollar (DB-11: integers); a part Vapi didn't report stays null.
--      The business is the call's own (found by its provider call id, never given, TEN-3, TEN-11); the first report is
--      kept and a repeat answers 'already' (BE-4); an unknown call stores nothing ('unknown_call'); a negative or huge
--      value is INVALID_COST.
--   2. call_costs: one row per call, business_id not null (TEN-1), row security on, no policies, no grants (server only).
--      A trigger sets business_id from the row's call, so a row can never sit under another business (TEN-5; calls has
--      no (business_id, id) key to point a composite foreign key at, and adding one would lock the calls table).
--   3. zella_owner_call_costs(from, to): the owner or the partner, with a two step sign in (O3, like
--      zella_owner_billing_costs): per business, the calls with a cost, the totals per part, and per voice provider the
--      calls, voice cost and characters. The 500 costliest businesses, and more: true when there were more.
-- Every function is new: absent or exactly this file's, otherwise VERSION_MISMATCH. Safe to run twice. Read committed,
-- under the zella_schema_change lock. Needs the owner's approval (NN-4). Verify: tests/call_costs/run.sh. Rollback:
-- sql/rollback/zella_call_costs_rollback.sql (refuses while costs are recorded, DB-4).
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
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_record_call_cost(text,bigint,bigint,bigint,bigint,bigint,bigint,text,integer)', '5a140f5540bd37f72ecc297db42cd2bc'),
      ('public.zella_call_costs_business()', '4c32f8501318a6137c725e7b46a005a9'),
      ('public.zella_owner_call_costs(timestamp with time zone,timestamp with time zone)', '436592f06347ac0aeca86723d74afb56')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null then
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
        raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
      end if;
    end if;
  end loop;
end $$;

create table if not exists public.call_costs (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  call_id uuid not null references public.calls(id) on delete cascade,
  provider_call_id text not null unique check (length(provider_call_id) between 1 and 200),
  currency text not null default 'USD' check (currency = 'USD'),
  total_micros bigint check (total_micros between 0 and 100000000000),
  transport_micros bigint check (transport_micros between 0 and 100000000000),
  stt_micros bigint check (stt_micros between 0 and 100000000000),
  llm_micros bigint check (llm_micros between 0 and 100000000000),
  tts_micros bigint check (tts_micros between 0 and 100000000000),
  vapi_micros bigint check (vapi_micros between 0 and 100000000000),
  voice_provider text check (voice_provider is null or voice_provider ~ '^[a-z0-9-]{1,30}$'),
  tts_characters integer check (tts_characters is null or tts_characters >= 0),
  recorded_at timestamptz not null default now()
);
comment on table public.call_costs is 'Each call''s cost as Vapi reported it, in millionths of a US dollar, under the call''s own business (sql/zella_call_costs.sql): server only';
create index if not exists call_costs_business_recorded_idx on public.call_costs (business_id, recorded_at);
create index if not exists call_costs_call_idx on public.call_costs (call_id);
alter table public.call_costs enable row level security;
revoke all on table public.call_costs from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.zella_call_costs_business()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  -- the row's business is always its call's (TEN-5)
  select c.business_id into new.business_id from public.calls c where c.id = new.call_id;
  if new.business_id is null then raise exception 'CALL_NOT_FOUND'; end if;
  return new;
end $function$;
drop trigger if exists zella_call_costs_business on public.call_costs;
create trigger zella_call_costs_business before insert or update of call_id, business_id on public.call_costs
  for each row execute function public.zella_call_costs_business();

CREATE OR REPLACE FUNCTION public.zella_record_call_cost(p_provider_call_id text, p_total_micros bigint, p_transport_micros bigint,
  p_stt_micros bigint, p_llm_micros bigint, p_tts_micros bigint, p_vapi_micros bigint, p_voice_provider text, p_tts_characters integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v_id uuid;
begin
  if p_provider_call_id is null or length(p_provider_call_id) not between 1 and 200 then raise exception 'INVALID_COST'; end if;
  if least(coalesce(p_total_micros, 0), coalesce(p_transport_micros, 0), coalesce(p_stt_micros, 0), coalesce(p_llm_micros, 0),
           coalesce(p_tts_micros, 0), coalesce(p_vapi_micros, 0), coalesce(p_tts_characters, 0)) < 0
     or greatest(coalesce(p_total_micros, 0), coalesce(p_transport_micros, 0), coalesce(p_stt_micros, 0), coalesce(p_llm_micros, 0),
           coalesce(p_tts_micros, 0), coalesce(p_vapi_micros, 0)) > 100000000000
     or (p_voice_provider is not null and p_voice_provider !~ '^[a-z0-9-]{1,30}$') then
    raise exception 'INVALID_COST';
  end if;
  select id, business_id into c from public.calls where external_call_id = p_provider_call_id;
  if c.id is null then return jsonb_build_object('result', 'unknown_call'); end if;
  insert into public.call_costs (business_id, call_id, provider_call_id, total_micros, transport_micros, stt_micros, llm_micros,
                                 tts_micros, vapi_micros, voice_provider, tts_characters)
  values (c.business_id, c.id, p_provider_call_id, p_total_micros, p_transport_micros, p_stt_micros, p_llm_micros,
          p_tts_micros, p_vapi_micros, p_voice_provider, p_tts_characters)
  on conflict (provider_call_id) do nothing returning id into v_id;
  return jsonb_build_object('result', case when v_id is null then 'already' else 'recorded' end);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_owner_call_costs(p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('from', p_from, 'to', p_to, 'currency', 'USD', 'unit', 'micros',
    'businesses', coalesce((select jsonb_agg(x order by (x ->> 'total_micros')::bigint desc nulls last) from (
      select jsonb_build_object('business_id', b.id, 'business_name', b.name, 'calls', count(*),
               'total_micros', sum(k.total_micros), 'transport_micros', sum(k.transport_micros), 'stt_micros', sum(k.stt_micros),
               'llm_micros', sum(k.llm_micros), 'tts_micros', sum(k.tts_micros), 'vapi_micros', sum(k.vapi_micros),
               'voice', coalesce((select jsonb_object_agg(v.voice_provider, jsonb_build_object('calls', v.n, 'tts_micros', v.tts, 'tts_characters', v.chars))
                 from (select k2.voice_provider, count(*) n, sum(k2.tts_micros) tts, sum(k2.tts_characters) chars from public.call_costs k2
                        where k2.business_id = b.id and k2.recorded_at >= p_from and k2.recorded_at < p_to and k2.voice_provider is not null
                        group by k2.voice_provider) v), '{}'::jsonb)) x
        from public.call_costs k join public.businesses b on b.id = k.business_id
       where k.recorded_at >= p_from and k.recorded_at < p_to
       group by b.id, b.name
       order by sum(k.total_micros) desc nulls last, b.id
       limit 500) s), '[]'::jsonb),
    -- the 500 costliest are kept, and the answer says when there were more (CodeAnt on #824)
    'more', (select count(distinct k.business_id) from public.call_costs k where k.recorded_at >= p_from and k.recorded_at < p_to) > 500);
end $function$;

revoke all on function public.zella_call_costs_business(), public.zella_record_call_cost(text, bigint, bigint, bigint, bigint, bigint, bigint, text, integer),
  public.zella_owner_call_costs(timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.zella_record_call_cost(text, bigint, bigint, bigint, bigint, bigint, bigint, text, integer) to service_role;
grant execute on function public.zella_owner_call_costs(timestamptz, timestamptz) to authenticated;

commit;
