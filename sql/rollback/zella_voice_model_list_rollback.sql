-- Undoes sql/zella_voice_model_list.sql: zella_assistant_config gets back the exact definition saved in
-- zella_function_archive when the file ran (production's version, which writes the model list in its body; the list
-- comes back from the database's archive, so this file names no model). Only this file's version is restored; a
-- function changed since stops the rollback (VERSION_MISMATCH) so a later change is never overwritten. Read committed
-- and the zella_schema_change lock first. Safe to run twice: a function already back is skipped. The archive row and
-- the platform setting voice_llm_vapi_models are kept (configuration data, unused after the rollback).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  sig constant text := 'public.zella_assistant_config(uuid)';
  v_mine constant text := '6e2b144629b2d5b9adae64d2f0700e98';
  a record; v_have text;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  select * into a from public.zella_function_archive where migration = 'zella_voice_model_list' and signature = sig;
  if not found then return; end if;
  if to_regprocedure(sig) is null then raise exception 'VERSION_MISMATCH: % is missing', sig; end if;
  v_have := md5(pg_get_functiondef(to_regprocedure(sig)));
  if v_have = a.definition_md5 then return; end if;
  if v_have <> v_mine then
    raise exception 'VERSION_MISMATCH: % has changed since zella_voice_model_list; not restored', sig;
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> a.definition_md5 then
    raise exception 'VERSION_MISMATCH: % did not restore exactly', sig;
  end if;
end $$;
commit;
