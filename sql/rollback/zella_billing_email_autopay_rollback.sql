-- Rollback of sql/zella_billing_email_autopay.sql: puts email fixes' zella_billing_email_common back exactly (from the
-- archive). Emails already queued keep their facts (they are the record). Refuses (ROLLBACK_DRIFT) if the function is
-- neither that file's version nor email fixes' version. Read committed only, under the billing chain lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock (docs/admin/DEPLOY_ORDER.md)

do $$
declare d text;
  sig constant text := 'public.zella_billing_email_common(uuid)';
  was constant text := '6ce5944587f224dfceefb5b3e9406e7c';    -- sql/zella_billing_email_fixes.sql
  mine constant text := '1f286658d1c7d0a13e153b2cb74c1235';   -- sql/zella_billing_email_autopay.sql
begin
  if to_regprocedure(sig) is null then return; end if;
  d := md5(pg_get_functiondef(sig::regprocedure));
  if d = was then
    delete from public.zella_function_archive where migration = 'zella_billing_email_autopay';   -- already rolled back
    return;
  end if;
  if d <> mine then raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_email_autopay.sql made', sig; end if;
  execute (select definition from public.zella_function_archive where migration = 'zella_billing_email_autopay' and signature = sig);
  if md5(pg_get_functiondef(sig::regprocedure)) <> was then raise exception 'ROLLBACK_DRIFT: the archived version is not email fixes'' version'; end if;
  delete from public.zella_function_archive where migration = 'zella_billing_email_autopay';
end $$;
commit;
