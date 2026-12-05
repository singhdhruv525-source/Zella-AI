-- Exact rollback of sql/zella_emergency_callback_late_failure.sql (DB-4, NN-10): zella_calls_to_callbacks and
-- zella_create_callback go back to the versions archived by that file (production's trigger function, and
-- zella_one_callback_per_transfer.sql's writer), and that file's archive rows are removed. Safe to run twice: with those
-- versions in place and nothing archived it changes nothing. Refuses any other version (ROLLBACK_DRIFT). No callback
-- row is changed or deleted. Run it before #278's rollback (newest first).
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  t constant text := 'public.zella_calls_to_callbacks()';
  s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)';
  t_old constant text := 'd806852d3bbdfa0a6e8e99e80ac7f370';
  t_new constant text := '0c55bd05c3063df786fc7606814b6faa';
  -- this file's writer version -> the one it replaced
  s_back constant jsonb := '{"e78a800fec56aca3a06f17948a86c40b": "ec3f0e9970104a025bacea3aef99770f", "d5b00833d3d27f8ff09826915814bd4b": "2b572c080084f3d1a6e3b9a9bd7e8084"}';
  th text := md5(pg_get_functiondef(t::regprocedure));
  sh text := md5(pg_get_functiondef(s::regprocedure));
  ta text; sa text;
begin
  select definition into ta from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure' and signature = t;
  select definition into sa from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure' and signature = s;
  if ta is null and sa is null and th = t_old and sh in (select value from jsonb_each_text(s_back)) then
    return;   -- not applied, or already rolled back
  end if;
  if th <> t_new or not s_back ? sh then
    raise exception 'ROLLBACK_DRIFT: % (%) or % (%) is not the version zella_emergency_callback_late_failure installed', t, th, s, sh;
  end if;
  if ta is null or sa is null or md5(ta) <> t_old or md5(sa) <> s_back ->> sh then
    raise exception 'ROLLBACK_DRIFT: the archived versions are missing or changed';
  end if;
  execute ta;
  execute sa;
  if md5(pg_get_functiondef(t::regprocedure)) <> t_old or md5(pg_get_functiondef(s::regprocedure)) <> s_back ->> sh then
    raise exception 'ROLLBACK_DRIFT: the functions were not restored exactly';
  end if;
  delete from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure';
end $$;
commit;
