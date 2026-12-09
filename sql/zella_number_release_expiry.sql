-- Zella Voice: number release requests expire on their own while number ordering is off (owner decisions of 3 Dec 2026,
-- PR #169 review, and D-114 of 5 Dec 2026; #169 rebuild R3, docs/admin/PR169_REBUILD_PLAN.md; rules ARC-5, SCL-2,
-- AUT-4, DB-13).
-- Purpose: a release request that no one decides holds its number, because zella_number_assign_guard refuses to assign a
-- number with an open release. While ordering is off nobody can approve it (the edge and the claim refuse), so the hold
-- could last for ever. Now:
--   zella_number_release_expire_due(p_limit): only while number_orders_enabled isn't true (a missing setting counts as
--     off; D-114: while it is on, a person decides and nothing expires), read with its row held FOR SHARE until the run
--     commits, so a switch-on being written is waited for and then seen, and a switch-on started during a run waits for
--     it (a missing row is read again under a SHARE lock on platform_settings; a run at repeatable read or
--     serializable is refused, ISOLATION_REQUIRED, since its snapshot couldn't see that), closes release requests still 'requested' 7
--     days after they were made (the 7 days location_requests and platform_access_requests use for a request that waits
--     for a second person) as 'cancelled', with no person as decider and the decision reason "Expired: not decided
--     within 7 days while number ordering was off.", and one telephony.number_order_expired audit row each, on the
--     order's own business (none when the order names no business). At most p_limit (1 to 1,000; under 1 or null does
--     nothing), oldest first, each row locked with FOR UPDATE SKIP LOCKED, so overlapping runs never close or audit one
--     twice. Purchases, newer requests and decided orders are never touched. Returns how many it closed. The number is
--     free again at once.
--   The pg_cron job zella_number_release_expiry, hourly at minute 41, one batch of 100. It is created switched OFF:
--     nothing runs until the owner switches it on (cron.alter_job(job_id, active := true)), a separate approval. Re-running
--     this file never switches it off again. Without pg_cron no job is made.
-- Who can do what after it: only the server (service_role, and the job) runs the function; signed in people (platform
-- admins and business members) and signed out callers can't (SEC-7).
-- Dependencies: sql/zella_number_orders.sql (applied); sql/zella_number_order_approvers.sql (built, not applied), whose
-- zella_number_orders_list this file extends with decided_by (below).
-- Version guard (DB-3): the function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/number_release_expiry/run.sh; select jobname, schedule, active from cron.job where jobname =
-- 'zella_number_release_expiry'; (active false). Rollback: sql/rollback/zella_number_release_expiry_rollback.sql (drops
-- the function and the job; keeps every order and audit row). Needs the owner's approval before production (NN-4), and
-- again to switch the job on.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f constant text := 'public.zella_number_release_expire_due(integer)';
begin
  if to_regclass('public.number_orders') is null or to_regclass('public.audit_logs') is null or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: number_orders (sql/zella_number_orders.sql) is missing';
  end if;
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> '86d7349530b0f99dfb574e39e2bef1cf' then
    raise exception 'VERSION_MISMATCH: a different % already exists', f;
  end if;
end $$;

create or replace function public.zella_number_release_expire_due(p_limit integer) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_reason constant text := 'Expired: not decided within 7 days while number ordering was off.';
  v_ids uuid[];
  v_on jsonb;
begin
  if p_limit is null or p_limit < 1 then return 0; end if;
  -- read committed only (CodeAnt on #603): the reads after the locks below must see what a switch-on committed while
  -- they waited, which a repeatable read or serializable snapshot can't
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run zella_number_release_expire_due at read committed, not %', current_setting('transaction_isolation');
  end if;
  -- while ordering is on, a person decides; nothing expires (D-114). The switch row is held FOR SHARE until this run
  -- commits: a switch-on being written is waited for and then seen, and a switch-on started now waits for this run.
  -- A missing row (counts as off) can't be held, so the table is locked against writes and read again.
  select value into v_on from public.platform_settings where key = 'number_orders_enabled' for share;
  if not found then
    lock table public.platform_settings in share mode;
    select value into v_on from public.platform_settings where key = 'number_orders_enabled' for share;
  end if;
  if v_on = 'true'::jsonb then return 0; end if;
  select coalesce(array_agg(id), '{}') into v_ids
    from (select id from public.number_orders
           where kind = 'release' and status = 'requested' and created_at <= now() - interval '7 days'
           order by created_at, id
           limit least(p_limit, 1000)
           for update skip locked) due;
  if cardinality(v_ids) = 0 then return 0; end if;
  update public.number_orders set status = 'cancelled', decided_by = null, decided_at = now(), decision_reason = v_reason, updated_at = now()
   where id = any(v_ids);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  select o.business_id, null, 'telephony.number_order_expired', 'number_order', o.id, jsonb_build_object('status', 'requested'),
         jsonb_build_object('status', 'cancelled', 'kind', o.kind, 'e164', o.e164, 'reason', v_reason, 'after_days', 7)
    from public.number_orders o where o.id = any(v_ids);
  return cardinality(v_ids);
end $$;

revoke all on function public.zella_number_release_expire_due(integer) from public, anon, authenticated;
grant execute on function public.zella_number_release_expire_due(integer) to service_role;

-- zella_number_orders_list also returns the order's decider (decided_by): a request this job closed has none, a person's
-- cancel always names who (CodeAnt on #603: the page must not infer "no decider" from a missing email). One exact text
-- replacement on sql/zella_number_order_approvers.sql's version (c25a1977...), archived first with its md5; a re-run with
-- this version in place checks the archived original is exactly the paired one; an archive row left with the earlier
-- version in place is refused, never overwritten.
do $$
declare s constant text := 'public.zella_number_orders_list(uuid,integer)';
  v_from constant text := 'c25a1977dc4dad1a8457a033e24baa96';
  v_to constant text := '6c634bd1c8fd92df3b647317ce0a022e';
  d text; h text; a record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(s) is null then
    raise exception 'VERSION_MISMATCH: % or zella_function_archive is missing (apply sql/zella_number_order_approvers.sql first)', s;
  end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_number_release_expiry' and signature = s;
  if h = v_to then
    if not found or a.definition_md5 is distinct from v_from or md5(a.definition) is distinct from v_from then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or is not %', s, v_from;
    end if;
    return;
  end if;
  if h <> v_from then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, h; end if;
  if found then
    raise exception 'VERSION_MISMATCH: an archived copy of % from this file is already there, but the function is not this file''s version', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_number_release_expiry', s, d, h);
  execute replace(d, $o$'decided_by_email', du.email,$o$, $n$'decided_by', o.decided_by, 'decided_by_email', du.email,$n$);
  if md5(pg_get_functiondef(s::regprocedure)) <> v_to then
    raise exception 'VERSION_MISMATCH: % did not change as this file expects (md5 %)', s, md5(pg_get_functiondef(s::regprocedure));
  end if;
end $$;

-- the timed job, created switched OFF (the owner's switch). An existing job is left as it is, so a re-run never undoes
-- the owner's switch. (cron.job is named only inside the inner block, which runs only when pg_cron is there.)
do $$ declare v_id bigint; begin
  if to_regnamespace('cron') is not null then
    if not exists (select 1 from cron.job where jobname = 'zella_number_release_expiry') then
      v_id := cron.schedule('zella_number_release_expiry', '41 * * * *', 'select public.zella_number_release_expire_due(100)');
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        update cron.job set active = false where jobid = v_id;
      end if;
    end if;
  end if;
end $$;

commit;
