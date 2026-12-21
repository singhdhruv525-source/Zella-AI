-- Zella Voice: undo sql/zella_renewal_change_invoice.sql exactly. zella_stripe_grant_subscription_update comes back from
-- zella_function_archive (production's version 9c569e32... the file was applied over); the table and the function the
-- file made are dropped. Refuses, changing nothing:
--   ROLLBACK_DRIFT            the router is neither this file's version (884a143d...) nor the original
--   ROLLBACK_ARCHIVE_MISSING  this file's version is installed but its archived original is gone or changed
--   ROLLBACK_IN_USE           a renewal plan change invoice was granted through it (its record would be lost: a person decides)
-- Read committed only, under the zella_schema_change and zella_billing_chain locks; waits 2 seconds at most for a table
-- lock. Safe to run twice. Verify: tests/renewal_change_invoice/run.sh.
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
declare s constant text := 'public.zella_stripe_grant_subscription_update(jsonb,jsonb)'; a record; v_live text; v_busy boolean;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  v_live := md5(pg_get_functiondef(s::regprocedure));
  if v_live = '884a143da2028b0d938fd90c8945fcbb' then
    if to_regclass('public.zella_function_archive') is null then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archive table is missing'; end if;
    select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_renewal_change_invoice' and signature = s;
    if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing', s; end if;
    if a.definition_md5 is distinct from '9c569e3284c13cd3c2df0f028e9d57c3' or md5(a.definition) is distinct from '9c569e3284c13cd3c2df0f028e9d57c3' then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived original of % is not the version this file was applied over', s;
    end if;
  elsif v_live <> '9c569e3284c13cd3c2df0f028e9d57c3' then
    raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', s, v_live;
  end if;
  if to_regclass('public.renewal_change_invoices') is not null then
    execute 'select exists (select 1 from public.renewal_change_invoices)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: a renewal plan change invoice was granted through this file; a person decides first'; end if;
  end if;
  if v_live = '884a143da2028b0d938fd90c8945fcbb' then
    execute a.definition;
    if md5(pg_get_functiondef(s::regprocedure)) <> '9c569e3284c13cd3c2df0f028e9d57c3' then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    delete from public.zella_function_archive where migration = 'zella_renewal_change_invoice';
  end if;
end $$;
drop function if exists public.zella_renewal_change_invoice(jsonb,jsonb);
drop table if exists public.renewal_change_invoices;
commit;
