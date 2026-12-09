-- Rollback of sql/zella_billing_email_autopay.sql: puts email fixes' zella_billing_email_common back exactly (from the
-- archive). Emails already queued keep their facts (they are the record). Refuses (ROLLBACK_DRIFT) if the function is
-- neither that file's version nor email fixes' version, or if the archived text is not email fixes' version exactly;
-- with no archived version it refuses with ROLLBACK_ARCHIVE_MISSING. It drops the trigger zella_billing_mode_new_subscription
-- and its function (refused, ROLLBACK_DRIFT, if that function is not the file's version). A collection_method the
-- trigger removed is not put back: it was a replaced Stripe subscription's, and the next customer.subscription.updated
-- records the current one's.
-- Read committed only, under the schema change lock and then the billing chain lock (one lock order, PR #742). Safe to
-- run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
-- one lock order for every file (PR #742): the schema change lock first, then the billing chain lock
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock (docs/admin/DEPLOY_ORDER.md)
-- DROP TRIGGER takes ACCESS EXCLUSIVE on subscriptions, which blocks every read, and the call gate reads subscriptions
-- on every call (sql/zella_call_limits.sql); DROP INDEX takes ACCESS EXCLUSIVE on billing_events. Wait at most 2 seconds
-- for any lock from here (the value of the other call-path files), never queue for long behind a Stripe webhook's
-- update and hold every reader up behind this rollback (AI-12, backend review on #687); on a timeout nothing changes,
-- run it again
set local lock_timeout = '2s';

do $$
declare d text; arch_def text; arch_md5 text;
  sig constant text := 'public.zella_billing_email_common(uuid)';
  was constant text := '6ce5944587f224dfceefb5b3e9406e7c';    -- sql/zella_billing_email_fixes.sql
  mine constant text := 'f90bf2663623a381bb1c281cb0564d90';   -- sql/zella_billing_email_autopay.sql
  t constant text := 'public.zella_billing_mode_new_subscription()';
  t_mine constant text := 'a432439e7988d0081119cc4638d99a0f';   -- sql/zella_billing_email_autopay.sql's trigger function
  i_def constant text := $i$CREATE INDEX billing_events_subscription_reported_idx ON public.billing_events USING btree (ordering_key) WHERE ((pipeline = 'stripe_v2'::text) AND (type = 'customer.subscription.updated'::text) AND (status = 'processed'::text) AND (error IS NULL))$i$;   -- its index
begin
  -- the index only when it is the file's own definition (checked before anything changes)
  if to_regclass('public.billing_events_subscription_reported_idx') is not null
     and pg_get_indexdef(to_regclass('public.billing_events_subscription_reported_idx')) <> i_def then
    raise exception 'ROLLBACK_DRIFT: public.billing_events_subscription_reported_idx is not the index zella_billing_email_autopay.sql made';
  end if;
  -- the trigger and its function first, in every case: only this file's version is dropped (checked before anything changes)
  if to_regprocedure(t) is not null and md5(pg_get_functiondef(t::regprocedure)) <> t_mine then
    raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_email_autopay.sql made', t;
  end if;
  if to_regprocedure(sig) is not null and md5(pg_get_functiondef(sig::regprocedure)) not in (was, mine) then
    raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_email_autopay.sql made', sig;
  end if;
  drop trigger if exists zella_billing_mode_new_subscription on public.subscriptions;
  drop function if exists public.zella_billing_mode_new_subscription();
  drop index if exists public.billing_events_subscription_reported_idx;
  if to_regprocedure(sig) is null then return; end if;
  d := md5(pg_get_functiondef(sig::regprocedure));
  if d = was then
    delete from public.zella_function_archive where migration = 'zella_billing_email_autopay';   -- already rolled back
    return;
  end if;
  if d <> mine then raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_email_autopay.sql made', sig; end if;
  -- the archived text runs only if it is email fixes' version exactly (tenant review on #687, as #731's rollback): a
  -- changed text, or one with anything after the definition, is refused before any of it runs
  select a.definition, a.definition_md5 into arch_def, arch_md5 from public.zella_function_archive a
   where a.migration = 'zella_billing_email_autopay' and a.signature = sig;
  if not found or arch_def is null then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: no archived version of % from zella_billing_email_autopay; nothing changed', sig;
  end if;
  if arch_md5 is distinct from was or md5(arch_def) is distinct from was then
    raise exception 'ROLLBACK_DRIFT: the archived % is not email fixes'' version (md5 %)', sig, was;
  end if;
  execute arch_def;
  if md5(pg_get_functiondef(sig::regprocedure)) <> was then raise exception 'ROLLBACK_DRIFT: the archived version is not email fixes'' version'; end if;
  delete from public.zella_function_archive where migration = 'zella_billing_email_autopay';
end $$;
commit;
