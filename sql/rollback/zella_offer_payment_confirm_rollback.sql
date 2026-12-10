-- Rollback of sql/zella_offer_payment_confirm.sql: puts production's zella_offer_on_payment back exactly as archived
-- (any succeeded payment of a business again confirms every pending claim). Refuses (ROLLBACK_DRIFT) if the function is
-- neither that file's version nor production's, and changes nothing then. Claims, payments and events are never touched
-- (DB-4). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; v_md5 text := md5(pg_get_functiondef('public.zella_offer_on_payment()'::regprocedure));
begin
  if v_md5 = '931a3274cc7cd69ab1e532eb4fa878a8' then
    delete from public.zella_function_archive where migration = 'zella_offer_payment_confirm';
    return;
  end if;
  if v_md5 <> 'fd58d2ee4b0af82932d6149cd41398f2' then
    raise exception 'ROLLBACK_DRIFT: zella_offer_on_payment is not the version zella_offer_payment_confirm.sql made';
  end if;
  select definition into d from public.zella_function_archive
   where migration = 'zella_offer_payment_confirm' and signature = 'public.zella_offer_on_payment()' and definition_md5 = '931a3274cc7cd69ab1e532eb4fa878a8';
  if d is null then raise exception 'ROLLBACK_DRIFT: the archived zella_offer_on_payment is missing'; end if;
  execute d;
  delete from public.zella_function_archive where migration = 'zella_offer_payment_confirm';
end $$;

commit;
