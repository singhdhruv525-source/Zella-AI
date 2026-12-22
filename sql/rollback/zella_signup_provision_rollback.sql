-- Zella Voice: undo sql/zella_signup_provision.sql exactly (self sign-up step 6, D-351): its cron job, its thirteen
-- functions, the two runner columns and their index go; zella_signup_teach_save comes back as production had it (from
-- the archive). The jobs and their
-- steps stay (they belong to the approval file); a step this runner moved keeps its last state. Refuses, changing nothing:
--   ROLLBACK_DRIFT    one of this file's functions, or the replaced one, is not this file's version (changed since)
--   ROLLBACK_ARCHIVE  the replaced function is this file's version but its original is not in the archive
-- Read committed only, under the zella_schema_change lock. Safe to run twice. Verify: tests/signup_provision/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local client_min_messages = warning;
do $$
declare f record;
begin
  for f in select signature, definition_md5 from public.zella_function_archive
            where migration = 'zella_signup_provision' and definition = 'owned by this migration' loop
    if to_regprocedure(f.signature) is not null and md5(pg_get_functiondef(to_regprocedure(f.signature))) <> f.definition_md5 then
      raise exception 'ROLLBACK_DRIFT: % is not this file''s version', f.signature;
    end if;
  end loop;
end $$;
-- the replaced function: this file's version comes back as the archived original; already the original, left alone
do $$
declare v_now text; v_orig record;
begin
  if to_regprocedure('public.zella_signup_teach_save(text,jsonb,boolean)') is null then
    raise exception 'ROLLBACK_DRIFT: public.zella_signup_teach_save(text,jsonb,boolean) is missing';
  end if;
  v_now := md5(pg_get_functiondef('public.zella_signup_teach_save(text,jsonb,boolean)'::regprocedure));
  select definition, definition_md5 into v_orig from public.zella_function_archive
   where migration = 'zella_signup_provision' and signature = 'public.zella_signup_teach_save(text,jsonb,boolean)';
  if v_now = '8122306fe4de648ce172893902980554' then return; end if;
  if v_now <> '41a038df306de44d990f650bf120cc4e' then
    raise exception 'ROLLBACK_DRIFT: public.zella_signup_teach_save(text,jsonb,boolean) is not this file''s version';
  end if;
  if v_orig.definition is null then raise exception 'ROLLBACK_ARCHIVE: the original zella_signup_teach_save is not archived'; end if;
  execute v_orig.definition;
  if md5(pg_get_functiondef('public.zella_signup_teach_save(text,jsonb,boolean)'::regprocedure)) <> v_orig.definition_md5 then
    raise exception 'ROLLBACK_ARCHIVE: zella_signup_teach_save did not come back as it was';
  end if;
end $$;
do $$ begin
  if to_regnamespace('cron') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_signup_provision' and signature = 'created: cron zella_signup_provision_sweep') then
    if exists (select 1 from cron.job where jobname = 'zella_signup_provision_sweep') then perform cron.unschedule('zella_signup_provision_sweep'); end if;
  end if;
end $$;
drop function if exists public.zella_signup_number_order(uuid, text);
drop function if exists public.zella_signup_owner_seat(public.signup_provision_jobs);
drop function if exists public.zella_signup_automation_inputs(uuid);
drop function if exists public.zella_signup_week_problem(jsonb);
drop function if exists public.zella_admin_signup_provision_retry(uuid, text);
drop function if exists public.zella_admin_signup_provision(uuid);
drop function if exists public.zella_signup_provision_sweep(integer);
drop function if exists public.zella_signup_provision_tick(uuid);
drop function if exists public.zella_signup_provision_words(text, text, text);
drop function if exists public.zella_signup_provision_draft(public.signup_provision_jobs);
drop function if exists public.zella_signup_provision_set(uuid, text, jsonb);
drop function if exists public.zella_signup_provision_actor(public.signup_provision_jobs);
drop function if exists public.zella_signup_setup_inputs(uuid);
drop index if exists public.signup_provision_jobs_due;
alter table public.signup_provision_jobs drop column if exists alerted_steps;
alter table public.signup_provision_jobs drop column if exists next_run_at;
delete from public.zella_function_archive where migration = 'zella_signup_provision';
commit;
