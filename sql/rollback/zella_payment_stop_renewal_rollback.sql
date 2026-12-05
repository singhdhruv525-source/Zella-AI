-- Zella Voice: undo sql/zella_payment_stop_renewal.sql exactly (D-137, G-01): zella_payment_stop, the notice job
-- zella_payment_stop_notify_due and zella_payment_stop_state go back to the R12a, R12e and R12d versions (from the
-- archive), and the index subscriptions_payment_stop_renewal_idx is dropped. payment_stop_events keeps every record
-- (DB-4); its reason check goes back to past_due and paused_nonpayment only when no record uses renewal_unpaid, otherwise
-- the wider check stays with those records. Notices and notifications already made stay. Each function must be this
-- file's version (or already the earlier one), otherwise ROLLBACK_DRIFT and nothing changes. Safe to run twice. Read
-- committed only, under the zella_schema_change lock and then the zella_billing_chain lock.
-- Verify: tests/payment_stop_renewal/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_payment_stop(uuid)": ["4ee94156889eee3793d870e53dcabb94", "813673f0127900cc9b20cf873ac65c90"],
    "public.zella_payment_stop_notify_due(integer)": ["490bb6027bb8e7d385dedefa538c4051", "5104596d6c441451f5a4f575d1f42448"],
    "public.zella_payment_stop_state(uuid)": ["eda0102fbb76c48652a04c45eae1f231", "5c18e5d16c84b5208e9823b8166c86a9"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then continue; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_renewal.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_payment_stop_renewal' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the earlier version', s;
      end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_payment_stop_renewal';
  if to_regclass('public.payment_stop_events') is not null
     and not exists (select 1 from public.payment_stop_events where reason = 'renewal_unpaid') then
    alter table public.payment_stop_events drop constraint if exists payment_stop_events_reason_check;
    alter table public.payment_stop_events add constraint payment_stop_events_reason_check check (reason in ('past_due', 'paused_nonpayment'));
  end if;
end $$;
drop index if exists public.subscriptions_payment_stop_renewal_idx;
commit;
