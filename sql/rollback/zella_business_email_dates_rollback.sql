-- Rollback of sql/zella_business_email_dates.sql: puts the three business email functions back exactly as archived
-- (dates "15 Dec 2026" again). Refuses (ROLLBACK_DRIFT) and changes nothing if a function is neither that file's version
-- nor the archived one. No row is touched (DB-4); emails already written keep their words. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_business_email_mailbox_link_issue(uuid,uuid,text)": ["4024104d6eb7a859b47dc7b1319140d2", "ba2e9029fc285455064b09c915be1ce2"],
    "public.zella_business_email_pending_domains_run()": ["d3c7164ac643a4b61ba892f8a9725ac0", "b01f062d1248fe2d425d243d2f1403d9"],
    "public.zella_business_email_status(uuid)": ["15745e93ec89f04f6fa22fa20b85228c", "1a81a6d6ce0f866d84ae3fdee30d19c9"]
  }';
begin
  for s in select jsonb_object_keys(known) loop   -- check all first, so a drift changes nothing
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_business_email_dates.sql made', s;
    end if;
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1
       and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_business_email_dates' and a.signature = s
                         and a.definition_md5 = known -> s ->> 0) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    continue when md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0;   -- already back
    select a.definition into d from public.zella_function_archive a
     where a.migration = 'zella_business_email_dates' and a.signature = s and a.definition_md5 = known -> s ->> 0;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_business_email_dates';
end $$;

commit;
