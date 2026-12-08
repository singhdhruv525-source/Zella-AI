-- Exact rollback of sql/zella_emergency_callback_late_failure.sql (DB-4, NN-10): zella_calls_to_callbacks and
-- zella_create_callback go back to the versions archived by that file (production's trigger function, and
-- zella_one_callback_per_transfer.sql's writer), and that file's archive rows are removed. Safe to run twice: with those
-- versions in place it changes nothing. Refuses any other version (ROLLBACK_DRIFT). The archived texts run only when
-- each is exactly the original paired with the version found (its stored md5 and the md5 of its text both equal it); a
-- missing archive row stops it with ROLLBACK_ARCHIVE_MISSING, any other archived text with ROLLBACK_DRIFT. No callback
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
  -- exact pairs, as in the file: s_from[i] became s_to[i]
  s_from constant text[] := array['b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705'];
  s_to constant text[] := array['0c1142fb262d5883b2b7545d9766ec3f', '5f43e8e3122f1e88f58bd4f3d1d92bd4'];
  th text := md5(pg_get_functiondef(t::regprocedure));
  sh text := md5(pg_get_functiondef(s::regprocedure));
  i integer; ta record; sa record;
begin
  i := array_position(s_to, sh);
  if th = t_new and i is not null then
    select * into ta from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure' and signature = t;
    select * into sa from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure' and signature = s;
    if ta.definition is null or sa.definition is null then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: an archived version of zella_emergency_callback_late_failure is missing';
    end if;
    if ta.definition_md5 is distinct from t_old or md5(ta.definition) is distinct from t_old
       or sa.definition_md5 is distinct from s_from[i] or md5(sa.definition) is distinct from s_from[i] then
      raise exception 'ROLLBACK_DRIFT: the archived versions are not % and %', t_old, s_from[i];
    end if;
    execute ta.definition;
    execute sa.definition;
    if md5(pg_get_functiondef(t::regprocedure)) is distinct from t_old or md5(pg_get_functiondef(s::regprocedure)) is distinct from s_from[i] then
      raise exception 'ROLLBACK_DRIFT: the functions were not restored exactly';
    end if;
  elsif th is distinct from t_old or array_position(s_from, sh) is null then
    raise exception 'ROLLBACK_DRIFT: % (%) or % (%) is not the version zella_emergency_callback_late_failure installed', t, th, s, sh;
  end if;
  delete from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure';
end $$;
commit;
