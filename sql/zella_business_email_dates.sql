-- Zella Voice: American dates in the business email setup (AA27). Owner, 15 Dec 2026 ("fix it").
-- Before: three functions applied on 13 Dec 2026 (sql/zella_business_email_send.sql) write a date day before month,
-- "15 Dec 2026": zella_business_email_mailbox_link_issue (expires_on of a "Connect your mailbox" link),
-- zella_business_email_pending_domains_run (the date a pending domain is removed, twice) and zella_business_email_status
-- (expires_on of a link and domain_expires_on). Found by tests/datetime in the deploy queue repair.
-- After: each writes "Dec 15, 2026" ('Mon FMDD, YYYY'), the American style every other date uses. One exact text
-- change in each (to_char's format only; the zone, the instant and everything else unchanged). No table or row change.
-- Each function must be production's version (md5 below) or exactly this file's, otherwise VERSION_MISMATCH and nothing
-- changes; the earlier versions are archived in zella_function_archive for the rollback. Safe to run twice.
-- Who: no grant changes (create or replace keeps them). Display words only; nothing is sent (NN-3).
-- Needs the owner's approval before production (NN-4). Rollback: sql/rollback/zella_business_email_dates_rollback.sql.
-- Tests: tests/business_email_dates/run.sh. Verify:
--   select count(*) from pg_proc where proname like 'zella_business_email_%' and prosrc like '%FMDD Mon YYYY%';   -- 0
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text; n integer;
  -- signature: [production's md5, this file's md5, how many dates it writes]
  known constant jsonb := '{
    "public.zella_business_email_mailbox_link_issue(uuid,uuid,text)": ["4024104d6eb7a859b47dc7b1319140d2", "ba2e9029fc285455064b09c915be1ce2", 1],
    "public.zella_business_email_pending_domains_run()": ["d3c7164ac643a4b61ba892f8a9725ac0", "b01f062d1248fe2d425d243d2f1403d9", 2],
    "public.zella_business_email_status(uuid)": ["15745e93ec89f04f6fa22fa20b85228c", "1a81a6d6ce0f866d84ae3fdee30d19c9", 2]
  }';
  c_old constant text := $f$'FMDD Mon YYYY')$f$;
  c_new constant text := $f$'Mon FMDD, YYYY')$f$;
begin
  -- every function checked before any is changed
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    continue when md5(d) = known -> s ->> 1;   -- already this file's
    n := (length(d) - length(replace(d, c_old, ''))) / length(c_old);
    if n <> (known -> s ->> 2)::integer then raise exception 'VERSION_MISMATCH: % has % dates, not %', s, n, known -> s ->> 2; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_business_email_dates', s, d, md5(d)) on conflict (migration, signature) do nothing;
    execute replace(d, c_old, c_new);
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % came out different', s; end if;
  end loop;
end $$;

commit;
