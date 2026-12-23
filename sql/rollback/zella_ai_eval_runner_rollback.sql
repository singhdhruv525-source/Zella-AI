-- Zella Voice: rollback of sql/zella_ai_eval_runner.sql. Removes the four harness functions and the three columns it
-- added to ai_eval_runs; the admin runs stay. Refuses (HARNESS_RUNS_EXIST) while any harness run is stored, because a
-- rollback never deletes data: those runs are evidence for the assistant they tested. Refuses (VERSION_MISMATCH) when
-- a function isn't the file's version. Read committed only, under the zella_schema_change lock. Safe to run twice. Verify: tests/ai_eval_runner/run.sh.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record; v_runs boolean := false;
begin
  for f in select * from (values
      ('public.zella_eval_rule_checks()', '3910722aaf6831c7d4eb6f9d3776f347'),
      ('public.zella_eval_harness_input(uuid)', 'fe7de1dc6b282cf5eac2318770040185'),
      ('public.zella_eval_tool(uuid,text,jsonb)', '223c3e2f82f477ae51bcbd4942174f09'),
      ('public.zella_eval_harness_record(uuid,text,jsonb,jsonb)', '36e78bb54e3221fbddb57f54890641f6')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not sql/zella_ai_eval_runner.sql''s version; nothing was rolled back', f.sig;
    end if;
  end loop;
  -- dynamic: after a first rollback the column is gone, and a static reference would stop the second run
  if exists (select 1 from pg_attribute where attrelid = 'public.ai_eval_runs'::regclass and attname = 'mode' and not attisdropped) then
    execute 'select exists (select 1 from public.ai_eval_runs where mode = ''harness'')' into v_runs;
  end if;
  if v_runs then
    raise exception 'HARNESS_RUNS_EXIST: harness runs are stored; a rollback never deletes them. Nothing was rolled back';
  end if;
end $$;
drop function if exists public.zella_eval_harness_record(uuid, text, jsonb, jsonb);
drop function if exists public.zella_eval_tool(uuid, text, jsonb);
drop function if exists public.zella_eval_harness_input(uuid);
drop function if exists public.zella_eval_rule_checks();
alter table public.ai_eval_runs drop column if exists checks, drop column if exists config_hash, drop column if exists mode;
commit;
