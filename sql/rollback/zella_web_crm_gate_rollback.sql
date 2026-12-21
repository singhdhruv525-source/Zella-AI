-- Rollback of sql/zella_web_crm_gate.sql: drops zella_web_crm(uuid), exactly the version that file made. Refuses
-- (ROLLBACK_DRIFT) and changes nothing if the function is any other version. Nothing else was changed by the file, so
-- nothing else is put back; no row is touched (DB-4). Safe to run twice (absent: nothing to do).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$ begin
  if to_regprocedure('public.zella_web_crm(uuid)') is null then return; end if;   -- already rolled back
  if md5(pg_get_functiondef(to_regprocedure('public.zella_web_crm(uuid)'))) <> 'b8236a8c8a7c31b13d89bdfb07f2a7fc' then
    raise exception 'ROLLBACK_DRIFT: zella_web_crm(uuid) is not the version zella_web_crm_gate.sql made';
  end if;
  drop function public.zella_web_crm(uuid);
end $$;

commit;
