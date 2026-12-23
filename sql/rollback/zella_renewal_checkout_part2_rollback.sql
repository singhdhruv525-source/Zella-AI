-- Zella Voice: undo sql/zella_renewal_checkout_part2.sql exactly: its three functions are dropped, and the
-- zella_renewal_link job only when it is this file's (its command); a same-named job that runs something else stays.
-- The grant on zella_renewal_link_due goes back to none (part 1 gave it to nobody). Read committed only, under the
-- zella_schema_change and zella_billing_chain locks. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
do $$
declare v_id bigint;
begin
  if to_regnamespace('cron') is not null then
    execute $q$select jobid from cron.job where jobname = 'zella_renewal_link' and command = 'select public.zella_renewal_link_due(50)'$q$ into v_id;
    if v_id is not null then perform cron.unschedule('zella_renewal_link'); end if;
  end if;
  if to_regprocedure('public.zella_renewal_link_due(integer)') is not null then
    revoke execute on function public.zella_renewal_link_due(integer) from service_role;
  end if;
end $$;
drop function if exists public.zella_owner_renewal_checkout_status(uuid,uuid);
drop function if exists public.zella_billing_renewal_checkout_row(uuid,uuid);
drop function if exists public.zella_billing_renewal_next_command(uuid);
commit;
