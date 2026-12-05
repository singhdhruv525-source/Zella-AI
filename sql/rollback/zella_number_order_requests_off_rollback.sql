-- Zella Voice: undo sql/zella_number_order_requests_off.sql exactly (#169 rebuild R1).
-- Restores zella_number_order_request (production's, md5 6b077df1...) and zella_number_order_claim
-- (sql/zella_number_order_approvers.sql's, md5 a1a43457...) from zella_function_archive, then removes the archive rows.
-- Every order and audit row is kept. A function that is neither this file's version nor the earlier one stops it
-- (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under the zella_schema_change lock.
-- Roll this back before sql/rollback/zella_number_order_approvers_rollback.sql, which refuses a changed claim.
-- Verify: tests/number_orders_off/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; h text; a record;
begin
  for f in select * from (values
      ('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)', '6b077df156b56b6b2f12e89b926ff295', '7eeb98fcab1d72c99222738cb3273031'),
      ('public.zella_number_order_claim(uuid,uuid)', 'a1a434572c60e6295af080c577150026', 'b3cb2cc0c6de32875069f5d5db8ba2ec')) v(sig, old_md5, new_md5) loop
    if to_regprocedure(f.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', f.sig; end if;
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    select definition, definition_md5 into a from public.zella_function_archive
     where migration = 'zella_number_order_requests_off' and signature = f.sig;
    if h = f.old_md5 then
      delete from public.zella_function_archive where migration = 'zella_number_order_requests_off' and signature = f.sig;
      continue;
    end if;
    if h <> f.new_md5 then raise exception 'ROLLBACK_DRIFT: % is not the version this migration installed (md5 %)', f.sig, h; end if;
    if a.definition is null or a.definition_md5 <> f.old_md5 or md5(a.definition) <> f.old_md5 then
      raise exception 'ROLLBACK_DRIFT: the archived earlier version of % is missing or changed', f.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.old_md5 then raise exception 'ROLLBACK_DRIFT: % did not restore exactly', f.sig; end if;
    delete from public.zella_function_archive where migration = 'zella_number_order_requests_off' and signature = f.sig;
  end loop;
end $$;
commit;
