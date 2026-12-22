-- Zella Voice: undo sql/zella_signup_provision.sql exactly (self sign-up step 6, D-351, D-356): its two cron jobs, its
-- functions, the audit trigger zella_audit_system_actor, the setting signup_number_worker_url (only if this file made
-- it), the two runner columns and their index go; zella_signup_teach_save and zella_number_orders_list come back as
-- production had them (from the archive). The jobs and their
-- steps stay (they belong to the approval file); a step this runner moved keeps its last state. Refuses, changing nothing:
--   ROLLBACK_DRIFT    one of this file's functions, or the replaced one, is not this file's version (changed since)
--   ROLLBACK_ARCHIVE  a replaced function is this file's version but its original is not in the archive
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
-- a purchase whose outcome isn't settled is what stops a second one: settle it first (record it on Numbers)
do $$ declare v boolean := false; begin
  if to_regclass('public.number_order_attempts') is not null then
    lock table public.number_order_attempts in access exclusive mode;
    execute 'select exists (select 1 from public.number_order_attempts a join public.number_orders o on o.id = a.order_id where o.status in (''placing'', ''needs_check''))' into v;
  end if;
  if v then raise exception 'ROLLBACK_IN_USE: a number purchase is not settled yet; record its outcome on Numbers first'; end if;
end $$;
-- the replaced functions: this file's version comes back as the archived original; already the original, left alone
do $$
declare f record; v_now text; v_orig record;
begin
  for f in select * from (values
      ('public.zella_signup_teach_save(text,jsonb,boolean)', '8122306fe4de648ce172893902980554', '41a038df306de44d990f650bf120cc4e'),
      ('public.zella_number_orders_list(uuid,integer,uuid)', '7ad690bfbdf14f324c7ab877f1d4e060', 'f6aeac4f964861248a3c2eaf34865a47')) x(sig, orig, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', f.sig; end if;
    v_now := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if v_now = f.orig then continue; end if;
    if v_now <> f.mine then raise exception 'ROLLBACK_DRIFT: % is not this file''s version', f.sig; end if;
    select definition, definition_md5 into v_orig from public.zella_function_archive
     where migration = 'zella_signup_provision' and signature = f.sig;
    if v_orig.definition is null or v_orig.definition = 'owned by this migration' then
      raise exception 'ROLLBACK_ARCHIVE: the original % is not archived', f.sig;
    end if;
    execute v_orig.definition;
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> v_orig.definition_md5 then
      raise exception 'ROLLBACK_ARCHIVE: % did not come back as it was', f.sig;
    end if;
  end loop;
end $$;
do $$ begin
  if to_regnamespace('cron') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_signup_provision' and signature = 'created: cron zella_signup_provision_sweep') then
    if exists (select 1 from cron.job where jobname = 'zella_signup_provision_sweep') then perform cron.unschedule('zella_signup_provision_sweep'); end if;
  end if;
  if to_regnamespace('cron') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_signup_provision' and signature = 'created: cron zella_signup_number_worker') then
    if exists (select 1 from cron.job where jobname = 'zella_signup_number_worker') then perform cron.unschedule('zella_signup_number_worker'); end if;
  end if;
  if exists (select 1 from public.zella_function_archive
       where migration = 'zella_signup_provision' and signature = 'created: setting signup_number_worker_url') then
    delete from public.platform_settings where key = 'signup_number_worker_url';
  end if;
end $$;
drop trigger if exists zella_audit_system_actor on public.audit_logs;
drop function if exists public.zella_audit_system_actor_trg();
drop function if exists public.zella_dispatch_signup_number();
drop function if exists public.zella_number_order_watch();
drop function if exists public.zella_number_order_settle(uuid, text, text, text, text, text);
drop function if exists public.zella_number_order_check_result(uuid, uuid, text, text, text);
drop function if exists public.zella_number_order_check_claim(integer);
drop function if exists public.zella_number_order_attempt_unresolved(uuid, text, text);
drop function if exists public.zella_number_order_attempt_start(uuid);
drop function if exists public.zella_number_order_check_alert(uuid, text);
drop table if exists public.number_order_attempts;
drop function if exists public.zella_signup_number_worker_check(text);
drop function if exists public.zella_signup_number_place_finish(uuid, uuid, text, text, text, text, text);
drop function if exists public.zella_signup_number_place_claim(integer);
drop function if exists public.zella_signup_number_error(uuid, uuid, text);
drop function if exists public.zella_signup_number_none(uuid, uuid, jsonb);
drop function if exists public.zella_signup_number_found(uuid, uuid, text, text, text);
drop function if exists public.zella_signup_number_search_of(uuid, uuid);
drop function if exists public.zella_signup_number_claim(integer);
drop function if exists public.zella_signup_area_code(public.signup_applications);
drop function if exists public.zella_signup_number_key(public.signup_provision_jobs);
drop function if exists public.zella_signup_provision_context(public.signup_provision_jobs);
drop function if exists public.zella_signup_number_order(uuid, text, text, text);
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
alter table public.signup_provision_jobs drop column if exists system_xact;
alter table public.signup_provision_jobs drop column if exists next_run_at;
delete from public.zella_function_archive where migration = 'zella_signup_provision';
commit;
