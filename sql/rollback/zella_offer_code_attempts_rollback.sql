-- Undoes sql/zella_offer_code_attempts.sql exactly: zella_offer_check_code and zella_offer_claim come back from
-- zella_function_archive (production's definitions), then the helper zella_offer_code_attempt_allowed is dropped.
-- This reopens the finding: claims with a code are not limited again. The rejection records (offer_events) stay.
-- Refuses (ROLLBACK_DRIFT) when a function is neither this migration's version nor production's, or its archived
-- definition is missing or changed. Safe to run twice. Run with sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare r record; d text; a record; h regprocedure := to_regprocedure('public.zella_offer_code_attempt_allowed(uuid)');
begin
  if h is not null and md5(pg_get_functiondef(h)) <> '5a6ad3f615e8c4b568fe1d2e791bdd76' then
    raise exception 'ROLLBACK_DRIFT: zella_offer_code_attempt_allowed(uuid) is not this migration''s version';
  end if;
  for r in select * from (values
      ('public.zella_offer_check_code(uuid,text)', 'f0d8cf10d922fd242839fecf566b05e4', 'd3cffabad4780d807fe8d6fbb12702e8'),
      ('public.zella_offer_claim(uuid,uuid,text,text)', 'a41d5ac3b9f97869574860948e97110d', '194a80a25ba0623e5d2b768bb66044f0')
  ) v(sig, live_md5, target_md5)
  loop
    d := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if d = r.live_md5 then continue; end if;   -- already rolled back
    if d is distinct from r.target_md5 then raise exception 'ROLLBACK_DRIFT: % is not this migration''s version', r.sig; end if;
    select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_offer_code_attempts' and signature = r.sig;
    if not found or a.definition_md5 <> r.live_md5 or md5(a.definition) <> a.definition_md5 then
      raise exception 'ROLLBACK_DRIFT: the archived definition of % is missing or changed', r.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.live_md5 then
      raise exception 'ROLLBACK_DRIFT: % did not come back as production''s version', r.sig;
    end if;
  end loop;
  -- nothing calls the helper any more
  drop function if exists public.zella_offer_code_attempt_allowed(uuid);
  delete from public.zella_function_archive where migration = 'zella_offer_code_attempts';
end $$;
commit;
