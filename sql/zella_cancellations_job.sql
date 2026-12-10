-- Zella Voice: overdue cancellations run from their own scheduled database job (owner decision E11, 1 Dec 2026;
-- ARC-5, SCL-2). Before: zella_process_cancellations() ran when an admin opened Overview or Businesses, or inside the
-- hourly and daily job groups, which are off in production; it cancelled every due business in one go, unbounded.
-- Now:
--   - zella_cancel_due_batch(p_limit): the same full cancellation (AI receptionist and automations off,
--     subscription cancelled, business cancelled and inactive, one business.cancelled audit row each) for at most
--     p_limit due businesses (1 to 1,000; under 1 or null does nothing), oldest cancel_at first, each locked first
--     (FOR UPDATE SKIP LOCKED) so overlapping runs never cancel or audit one twice. Returns how many it cancelled.
--   - zella_process_cancellations(): one batch of 200 (the page open path and the job groups keep calling it).
--   - the pg_cron job zella_cancellations_due, every 15 minutes, one batch of 200. It is created switched OFF: nothing
--     runs in production until the owner switches it on (cron.alter_job(job_id, active := true)). Re-running this file
--     never switches it off again. The page open path in owner-provision-business stays as the fallback.
-- Who can do what after it: only the server (service_role) runs either function; nothing changes for signed in users.
-- Guarded: zella_process_cancellations() must be production's version (sql/zella_cancellations_scheduled.sql,
-- archived for the rollback) or this file's; an existing zella_cancel_due_batch(integer) must be this file's;
-- otherwise VERSION_MISMATCH and nothing changes. Safe to run twice. Needs the owner's approval before it is applied
-- to production, and again to switch the job on.
-- Verify: select jobname, schedule, active from cron.job where jobname = 'zella_cancellations_due'; (active false)
-- Rollback: sql/rollback/zella_cancellations_job_rollback.sql. Tests: tests/cancellations_job/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s constant text := 'public.zella_process_cancellations()'; b constant text := 'public.zella_cancel_due_batch(integer)'; d text;
begin
  if to_regprocedure(s) is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: zella_process_cancellations() or zella_function_archive is missing';
  end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = 'b1a22069683d0d849428a79e6488fde1' then          -- production's version: archive it for the rollback
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_cancellations_job', s, d, md5(d)) on conflict (migration, signature) do nothing;
  elsif md5(d) <> '97d90ad43187f85a09792e7a6a544150' then                          -- nor exactly this file's version (already applied)
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
  end if;
  if to_regprocedure(b) is not null then
    if md5(pg_get_functiondef(to_regprocedure(b))) <> '21fd7824dbfac4f12192e7788456ef64' then
      raise exception 'VERSION_MISMATCH: a different % already exists', b;
    end if;
  end if;
end $$;

-- at most p_limit due businesses, oldest cancel_at first; one already being cancelled by another run is skipped
create or replace function public.zella_cancel_due_batch(p_limit integer) returns integer
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_ids uuid[];
begin
  if p_limit is null or p_limit < 1 then return 0; end if;
  select coalesce(array_agg(id), '{}') into v_ids
  from (select id from businesses
        where cancel_at is not null and cancel_at <= now() and cancelled_at is null
        order by cancel_at, id
        limit least(p_limit, 1000)
        for update skip locked) due;

  if cardinality(v_ids) = 0 then return 0; end if;

  update ai_agents set status = 'disabled', updated_at = now()
  where business_id = any(v_ids) and status <> 'disabled';

  update automations set status = 'disabled', updated_at = now()
  where business_id = any(v_ids) and status <> 'disabled';

  update subscriptions set status = 'cancelled'
  where business_id = any(v_ids)
    and status in ('trial', 'active', 'renewal_due', 'past_due', 'grace_period');

  update businesses
  set cancelled_at = now(),
      is_active = false,
      updated_at = now()
  where id = any(v_ids);

  insert into audit_logs (action, business_id, entity_type, entity_id, new_data)
  select 'business.cancelled', id, 'business', id,
         jsonb_build_object('cancel_at', cancel_at, 'reason', cancellation_reason)
  from businesses where id = any(v_ids);

  return cardinality(v_ids);
end;
$function$;

-- the callers without a limit (the page open path, the job groups) get one batch
create or replace function public.zella_process_cancellations() returns integer
language sql security definer set search_path to 'public' as $function$
  select public.zella_cancel_due_batch(200);
$function$;

revoke all on function public.zella_cancel_due_batch(integer) from public, anon, authenticated;
grant execute on function public.zella_cancel_due_batch(integer) to service_role;
revoke all on function public.zella_process_cancellations() from public, anon, authenticated;
grant execute on function public.zella_process_cancellations() to service_role;

-- the timed job, created switched OFF (the owner's switch); Supabase edits jobs with cron.alter_job. An existing job is
-- left as it is, so a re-run never undoes the owner's switch.
do $$ declare v_id bigint; begin
  if to_regnamespace('cron') is not null and not exists (select 1 from cron.job where jobname = 'zella_cancellations_due') then
    v_id := cron.schedule('zella_cancellations_due', '*/15 * * * *', 'select public.zella_cancel_due_batch(200)');
    if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
      perform cron.alter_job(job_id := v_id, active := false);
    else
      update cron.job set active = false where jobid = v_id;
    end if;
  end if;
end $$;

commit;
