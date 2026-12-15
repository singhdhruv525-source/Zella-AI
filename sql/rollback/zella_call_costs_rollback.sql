-- Rollback of sql/zella_call_costs.sql: refuses while any call's cost is recorded (COSTS_RECORDED: a rollback never
-- deletes data, DB-4); otherwise drops the three functions (each only while it is this file's version: ROLLBACK_DRIFT),
-- the trigger and the empty table. Read committed, under the zella_schema_change lock. Safe to run twice. The voice-rules
-- edge function's cost step then answers unknown and changes nothing; redeploy the earlier voice-rules to remove it.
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
  if to_regclass('public.call_costs') is not null then
    if exists (select 1 from public.call_costs) then raise exception 'COSTS_RECORDED: call costs are recorded; nothing was rolled back'; end if;
  end if;
  for f in select * from (values
      ('public.zella_record_call_cost(text,bigint,bigint,bigint,bigint,bigint,bigint,text,integer)', '5a140f5540bd37f72ecc297db42cd2bc'),
      ('public.zella_call_costs_business()', '4c32f8501318a6137c725e7b46a005a9'),
      ('public.zella_owner_call_costs(timestamp with time zone,timestamp with time zone)', '436592f06347ac0aeca86723d74afb56')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null then
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
        raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
      end if;
    end if;
  end loop;
end $$;
drop table if exists public.call_costs;
drop function if exists public.zella_call_costs_business();
drop function if exists public.zella_record_call_cost(text, bigint, bigint, bigint, bigint, bigint, bigint, text, integer);
drop function if exists public.zella_owner_call_costs(timestamptz, timestamptz);
commit;
