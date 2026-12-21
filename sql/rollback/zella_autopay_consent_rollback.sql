-- Zella Voice: undo sql/zella_autopay_consent.sql exactly: its three functions are dropped and the old switch is callable
-- by signed in people again (as production had it). The audit rows it wrote stay (a record of what owners agreed to).
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
drop function if exists public.zella_owner_autopay_set_consent(uuid,boolean,text,text);
drop function if exists public.zella_billing_autopay_consent_text(boolean);
drop function if exists public.zella_billing_customer_email(uuid);
do $$ begin
  if to_regprocedure('public.zella_owner_autopay_set(uuid,boolean,text)') is not null then
    grant execute on function public.zella_owner_autopay_set(uuid,boolean,text) to authenticated;
  end if;
end $$;
commit;
