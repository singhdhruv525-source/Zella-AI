-- Zella Voice: undo sql/zella_renewal_checkout.sql exactly. zella_stripe_on_payment_intent_succeeded comes back from
-- zella_function_archive (production's version f48448d7... the file was applied over); everything the file made is
-- dropped. Refuses, changing nothing:
--   ROLLBACK_DRIFT            the handler is neither this file's version (e23581f3...) nor the original
--   ROLLBACK_ARCHIVE_MISSING  this file's version is installed but its archived original is gone or changed
--   ROLLBACK_IN_USE           a renewal checkout is paid or waiting (money taken or in flight: a person decides), or
--                             sql/zella_payment_stop_renewal.sql is still applied (its CHECKOUT_MISSING gate needs the
--                             entry point; roll that back first)
-- Read committed only, under the zella_schema_change and zella_billing_chain locks; waits 2 seconds at most for a table
-- lock. Safe to run twice. Verify: tests/renewal_checkout/run.sh.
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
declare s constant text := 'public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'; d text; a record; v_live text; v_busy boolean;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  v_live := md5(pg_get_functiondef(s::regprocedure));
  if v_live = 'e23581f356b3bf09c0f116b2cee6b1f3' then
    if to_regclass('public.zella_function_archive') is null then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archive table is missing'; end if;
    select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_renewal_checkout' and signature = s;
    if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing', s; end if;
    if a.definition_md5 is distinct from 'f48448d764a011c9724e5cfc388415bc' or md5(a.definition) is distinct from 'f48448d764a011c9724e5cfc388415bc' then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived original of % is not the version this file was applied over', s;
    end if;
  elsif v_live <> 'f48448d764a011c9724e5cfc388415bc' then
    raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', s, v_live;
  end if;
  -- read only when the table is there (a second rollback finds it gone)
  if to_regclass('public.renewal_checkouts') is not null then
    execute 'select exists (select 1 from public.renewal_checkouts where status in (''paid'', ''pending'', ''cancelling''))' into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: a renewal checkout is paid or waiting; a person decides what happens to it first'; end if;
  end if;
  -- the renewal stop's version of zella_payment_stop names the renewal checkout: roll it back first
  if to_regprocedure('public.zella_payment_stop(uuid)') is not null
     and md5(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure)) = '36a01986d367e6cae1eb0b62d7be2f29' then
    raise exception 'ROLLBACK_IN_USE: sql/zella_payment_stop_renewal.sql is applied; roll it back first';
  end if;
  if v_live = 'e23581f356b3bf09c0f116b2cee6b1f3' then
    execute a.definition;
    if md5(pg_get_functiondef(s::regprocedure)) <> 'f48448d764a011c9724e5cfc388415bc' then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    delete from public.zella_function_archive where migration = 'zella_renewal_checkout';
  end if;
end $$;
drop function if exists public.zella_owner_renewal_checkout_start(uuid,text,text,jsonb,text,text);
drop function if exists public.zella_owner_renewal_checkout(uuid);
drop function if exists public.zella_billing_renewal_paid(public.billing_events,jsonb,public.billing_stripe_links);
drop function if exists public.zella_stripe_after_renewal_payment(public.billing_outbox);
drop function if exists public.zella_stripe_failed_renewal_payment(public.billing_outbox);
drop function if exists public.zella_stripe_after_renewal_price(public.billing_outbox);
drop function if exists public.zella_stripe_after_renewal_schedule(public.billing_outbox);
drop function if exists public.zella_stripe_after_renewal_phases(public.billing_outbox);
drop function if exists public.zella_stripe_after_renewal_switch(public.billing_outbox);
drop function if exists public.zella_stripe_failed_renewal_price(public.billing_outbox);
drop function if exists public.zella_stripe_failed_renewal_schedule(public.billing_outbox);
drop function if exists public.zella_stripe_failed_renewal_phases(public.billing_outbox);
drop function if exists public.zella_stripe_failed_renewal_switch(public.billing_outbox);
drop function if exists public.zella_renewal_change_failed(public.billing_outbox);
drop function if exists public.zella_renewal_link_due(integer);
drop function if exists public.zella_renewal_price(uuid,text,text);
drop function if exists public.zella_renewal_unused(uuid);
drop function if exists public.zella_renewal_checkout_retire(uuid);
drop function if exists public.zella_renewal_plan_limits(text,text);
drop function if exists public.zella_renewal_choice(jsonb,jsonb,jsonb,text,text,bigint);
drop function if exists public.zella_renewal_addon_on_plan(public.business_addons,text);
drop function if exists public.zella_renewal_running_addons(uuid,timestamptz);
drop function if exists public.zella_stripe_after_renewal_cancel(public.billing_outbox);
drop function if exists public.zella_stripe_failed_renewal_cancel(public.billing_outbox);
drop function if exists public.zella_renewal_plan_values(text,text,text);
drop function if exists public.zella_renewal_window(uuid);
drop function if exists public.zella_renewal_current(uuid);
drop function if exists public.zella_renewal_custom_plan(uuid);
drop function if exists public.zella_renewal_catalog();
drop function if exists public.zella_renewal_quote_record(uuid,text,text,bigint,boolean);
drop function if exists public.zella_renewal_upgrade_need(uuid,text,text);
drop table if exists public.renewal_upgrade_quotes;
drop table if exists public.renewal_link_notices;
drop table if exists public.renewal_checkouts;
commit;
