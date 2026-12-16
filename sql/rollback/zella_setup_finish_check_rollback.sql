-- Undoes sql/zella_setup_finish_check.sql exactly: drops zella_setup_finish_problems and zella_finish_e164, so the
-- finish rules are the edge function's only again. It refuses (ROLLBACK_DRIFT, nothing undone) when either function
-- changed after that file. Nothing else is touched (the functions only read). Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$ begin
  if coalesce(md5(pg_get_functiondef(to_regprocedure('public.zella_setup_finish_problems(uuid)'))), '8ef6502f6dc346cd31e20b88209af516') <> '8ef6502f6dc346cd31e20b88209af516'
     or coalesce(md5(pg_get_functiondef(to_regprocedure('public.zella_finish_e164(text)'))), 'e006dcd43b4b6af06277f828a73cb1b4') <> 'e006dcd43b4b6af06277f828a73cb1b4' then
    raise exception 'ROLLBACK_DRIFT: the finish check changed after zella_setup_finish_check; nothing was undone';
  end if;
  drop function if exists public.zella_setup_finish_problems(uuid);
  drop function if exists public.zella_finish_e164(text);
end $$;
commit;
