-- Zella Voice: undo sql/zella_number_order_requests_off.sql exactly (#169 rebuild R1).
-- Restores zella_number_order_request (production's, md5 6b077df1...) and zella_number_order_claim
-- (sql/zella_number_order_approvers.sql's, md5 a1a43457...) from zella_function_archive, then removes the archive rows.
-- Every order and audit row is kept. A function that is neither this file's version nor the earlier one stops it
-- (ROLLBACK_DRIFT) and nothing changes. The archived text runs only when it is exactly the paired original (its stored
-- md5 and the md5 of its text both equal it): a missing archive row stops it with ROLLBACK_ARCHIVE_MISSING, any other
-- archived text with ROLLBACK_DRIFT. A dropped function is never recreated (ROLLBACK_DRIFT). Safe to run twice. Read committed only, under the zella_schema_change lock.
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
      ('public.zella_number_order_claim(uuid,uuid)', 'a1a434572c60e6295af080c577150026', 'ff2d0d849b23ec127366d02e034a5901')) v(sig, old_md5, new_md5) loop
    if to_regprocedure(f.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', f.sig; end if;
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    select definition, definition_md5 into a from public.zella_function_archive
     where migration = 'zella_number_order_requests_off' and signature = f.sig;
    if h = f.old_md5 then
      -- already the earlier version: a leftover archive row goes only when it is exactly the paired original
      -- (CodeAnt nitpick on #401); anything else is drift, never silently discarded
      if found and (a.definition_md5 is distinct from f.old_md5 or md5(a.definition) is distinct from f.old_md5) then
        raise exception 'ROLLBACK_DRIFT: the leftover archived version of % is not % (stored %, text %)', f.sig, f.old_md5, a.definition_md5, md5(a.definition);
      end if;
      delete from public.zella_function_archive where migration = 'zella_number_order_requests_off' and signature = f.sig;
      continue;
    end if;
    if h <> f.new_md5 then raise exception 'ROLLBACK_DRIFT: % is not the version this migration installed (md5 %)', f.sig, h; end if;
    if not found then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived earlier version of % is missing', f.sig;
    end if;
    -- the archived text runs only when it is exactly the paired original: its stored md5 and the md5 of its text
    if a.definition_md5 is distinct from f.old_md5 or md5(a.definition) is distinct from f.old_md5 then
      raise exception 'ROLLBACK_DRIFT: the archived earlier version of % is not % (stored %, text %)', f.sig, f.old_md5, a.definition_md5, md5(a.definition);
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.old_md5 then raise exception 'ROLLBACK_DRIFT: % did not restore exactly', f.sig; end if;
    delete from public.zella_function_archive where migration = 'zella_number_order_requests_off' and signature = f.sig;
  end loop;
end $$;
commit;
