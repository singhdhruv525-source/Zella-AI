-- Zella Voice: undo sql/zella_signup_checkout.sql exactly. zella_stripe_grant_subscription_create comes back from
-- zella_function_archive (production's version 29290a15..., the file was applied over); everything the file made is
-- dropped. Refuses, changing nothing:
--   ROLLBACK_DRIFT            the binding is neither this file's version (9f700502...) nor the original
--   ROLLBACK_ARCHIVE_MISSING  this file's version is installed but its archived original is gone or changed
--   ROLLBACK_IN_USE           a sign-up checkout exists (money may be taken or in flight: a person decides first), or
--                             self_signup_live is on
-- Read committed only, under the zella_schema_change and zella_billing_chain locks; waits 2 seconds at most for a table
-- lock. Safe to run twice. Verify: tests/signup_checkout/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$
declare s constant text := 'public.zella_stripe_grant_subscription_create(jsonb,jsonb)'; a record; v_live text; v_busy boolean;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  v_live := md5(pg_get_functiondef(s::regprocedure));
  if v_live = '9f700502f42e37fcdfd92e5b4995d83a' then
    if to_regclass('public.zella_function_archive') is null then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archive table is missing'; end if;
    select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_signup_checkout' and signature = s;
    if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing', s; end if;
    if a.definition_md5 is distinct from '29290a1596d10b6e9bd9a83acc886ef9' or md5(a.definition) is distinct from '29290a1596d10b6e9bd9a83acc886ef9' then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived original of % is not the version this file was applied over', s;
    end if;
  elsif v_live <> '29290a1596d10b6e9bd9a83acc886ef9' then
    raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', s, v_live;
  end if;
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'ROLLBACK_IN_USE: self_signup_live is on; switch it off first';
  end if;
  if to_regclass('public.signup_checkouts') is not null then
    execute 'select exists (select 1 from public.signup_checkouts)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: a sign-up checkout exists; a person decides what happens to it first'; end if;
  end if;
  if v_live = '9f700502f42e37fcdfd92e5b4995d83a' then
    execute a.definition;
    if md5(pg_get_functiondef(s::regprocedure)) <> '29290a1596d10b6e9bd9a83acc886ef9' then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    delete from public.zella_function_archive where migration = 'zella_signup_checkout';
  end if;
end $$;
drop trigger if exists zella_signup_checkout_paid on public.billing_checkouts;
drop function if exists public.zella_signup_on_checkout_paid();
drop function if exists public.zella_signup_checkout_status();
drop function if exists public.zella_signup_checkout_continue(uuid,boolean);
drop function if exists public.zella_signup_checkout_start(text,bigint);
drop function if exists public.zella_signup_checkout_agree(text,bigint);
drop function if exists public.zella_signup_checkout_preview();
drop function if exists public.zella_signup_checkout_quote(public.signup_applications);
drop function if exists public.zella_signup_refund_promise();
drop table if exists public.billing_checkout_plan_addons;
drop table if exists public.signup_checkouts;
commit;
