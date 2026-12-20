-- Rollback of sql/zella_provider_checks_more.sql: zella_record_provider_check() and zella_claim_provider_checks() back
-- exactly as archived (production's versions of 16 Dec 2026), and zella_provider_bill_set() and zella_provider_bills()
-- dropped. Refuses (ROLLBACK_DRIFT) and changes nothing if either function is neither its old nor this file's version.
-- No archive row for a function means the file didn't change it (it was already this file's version) or this rollback
-- already ran; the file writes the row in the same transaction as its change.
-- Kept on purpose (DB-4, a rollback never deletes data): the provider_bills table and its rows (the bills the owners
-- typed in), and any provider_health rows the new services wrote (they then show in the health summary as before the
-- next check; nothing reads them otherwise). Applying the file again finds the table as it was and keeps its rows.
-- Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; m text; r record;
begin
  for r in select * from (values
      ('public.zella_record_provider_check(text,boolean,text)', 'a1e326e19d39c53ea4d742e913afd203', '24b0012d34c008cd332d64cd2a6a2a68'),
      ('public.zella_claim_provider_checks(integer)', '42a5d0a4d4b45d42336e8e1865c33dac', '76b861f076df11ff157d51748e5b1161')
    ) v(sig, old_md5, new_md5)
  loop
    if to_regprocedure(r.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', r.sig; end if;
    m := md5(pg_get_functiondef(r.sig::regprocedure));
    if m not in (r.old_md5, r.new_md5) then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', r.sig; end if;
  end loop;
  for r in select * from (values
      ('public.zella_record_provider_check(text,boolean,text)', 'a1e326e19d39c53ea4d742e913afd203', '24b0012d34c008cd332d64cd2a6a2a68'),
      ('public.zella_claim_provider_checks(integer)', '42a5d0a4d4b45d42336e8e1865c33dac', '76b861f076df11ff157d51748e5b1161')
    ) v(sig, old_md5, new_md5)
  loop
    select a.definition into d from public.zella_function_archive a
     where a.migration = 'zella_provider_checks_more' and a.signature = r.sig and a.definition_md5 = r.old_md5;
    if md5(pg_get_functiondef(r.sig::regprocedure)) = r.new_md5 and d is not null then
      execute d;
      if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.old_md5 then raise exception 'ROLLBACK_DRIFT: % came out different', r.sig; end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_provider_checks_more';
end $$;

drop function if exists public.zella_provider_bill_set(uuid, text, date, bigint, text, text);
drop function if exists public.zella_provider_bills(uuid, date);

commit;
