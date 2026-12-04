-- Restore the exact gateway definition archived by sql/zella_caller_lead_match_guard.sql.
begin;
do $$
declare
  sig constant text := 'public.zella_ai_tool(text,uuid,text,jsonb,text)';
  d text := pg_get_functiondef(to_regprocedure(sig));
  prior text;
begin
  select definition into prior from public.zella_function_archive
   where migration = 'zella_caller_lead_match_guard' and signature = sig;
  if prior is null and md5(d) = '292cb59edd14074f69b90a74572ac16b' then return; end if;
  if md5(d) is distinct from 'd15295ffc36bc0773fea77c6a7aedee0'
     or md5(prior) is distinct from '292cb59edd14074f69b90a74572ac16b' then
    raise exception 'ROLLBACK_DRIFT: unexpected definition or missing archive for %', sig;
  end if;
  execute prior;
  delete from public.zella_function_archive where migration = 'zella_caller_lead_match_guard' and signature = sig;
end $$;
commit;
