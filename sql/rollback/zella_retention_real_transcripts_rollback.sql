-- Rollback of sql/zella_retention_real_transcripts.sql: zella_retention_candidates and zella_retention_auto_run go back
-- exactly to the versions before it, from the archive, and zella_transcript_kept is dropped. No call is touched; what a
-- run removed stays removed. With it the fault returns: turn retention_purge_enabled off first (it was off when that file
-- was written). Each function must be that file's version (or already the earlier one), and no other function may use
-- zella_transcript_kept, otherwise ROLLBACK_DRIFT and nothing changes. Safe to run twice. Read committed only, under the
-- zella_schema_change lock. Verify: tests/retention_real_transcripts/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$
declare s text; d text; v_users text;
  known constant jsonb := '{
    "public.zella_retention_candidates(text,timestamp with time zone)": ["ff113528f6cb3638216e8d9ccad55f26", "676e0ec9566fd3d43cebcd5d8158819a"],
    "public.zella_retention_auto_run()": ["28be9e3396fbe993c2925160a9424db5", "6c517b8953125620b79408d9ec584854"]
  }';
  c_helper constant text := '8be27c5a02e34453ada4e10d1bef6d28';
begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_transcript_kept(text)'))) <> c_helper then   -- absent: null, passes
    raise exception 'ROLLBACK_DRIFT: zella_transcript_kept is not the version sql/zella_retention_real_transcripts.sql made';
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into v_users from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prosrc like '%zella_transcript_kept%'
     and p.proname not in ('zella_transcript_kept', 'zella_retention_candidates', 'zella_retention_auto_run');
  if v_users is not null then raise exception 'ROLLBACK_DRIFT: % use(s) zella_transcript_kept; roll that back first', v_users; end if;
  for s in select jsonb_object_keys(known) loop
    d := case when to_regprocedure(s) is not null then md5(pg_get_functiondef(s::regprocedure)) end;
    if d is null or not (known -> s ? d) then raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_retention_real_transcripts.sql made', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      select definition into d from public.zella_function_archive where migration = 'zella_retention_real_transcripts' and signature = s;
      if d is null or md5(d) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: the archived % is missing or not the earlier version', s; end if;
      execute d;
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not come back as it was', s; end if;
    end if;
  end loop;
  drop function if exists public.zella_transcript_kept(text);
  delete from public.zella_function_archive where migration = 'zella_retention_real_transcripts';
end $$;
commit;
