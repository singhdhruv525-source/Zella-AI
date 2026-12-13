-- The in-app "Keep my plan" button refuses once the plan's end date has passed (backend check 13 Dec 2026, follow up of
-- CodeAnt on #791). Safe to run twice; refuses unexpected function bodies. Rollback:
-- sql/rollback/zella_owner_continue_plan_ended_rollback.sql. No data or grant changes.
-- Verify: tests/owner_continue_plan_ended/run.sh on an ISOLATED copy of production (tests/lib/build_live.sh). Never production.
-- WHY: between cancel_at and the cancellation job (cancelled_at still empty), zella_owner_continue_plan cleared a
-- cancellation that had already taken effect: Stripe ends the subscription at cancel_at, so the business would look
-- continued while its subscription had ended. The email link got the same rule (sql/zella_continue_plan_link.sql).
-- Now an owner who presses it after the end date gets PLAN_ENDED and nothing changes. Everything else is unchanged:
-- NOT_OWNER for anyone but an active owner; false when nothing is scheduled; true and one audit row when continued.
-- VERSION GUARD (DB-3): md5(prosrc) of public.zella_owner_continue_plan(uuid) must be production's
-- (77e597cd12a3556dffaf7ec8e2db2cd1: the body in sql/baseline, the same on tests/lib/build_live.sh's copy and live on
-- 13 Dec 2026) or this file's (5b8c2748b86ad984bae13d715968d81e).
-- WHO CAN DO WHAT AFTER: unchanged. Only an active owner of the business can call it.
-- VERIFY: select md5(prosrc) from pg_proc where oid = 'public.zella_owner_continue_plan(uuid)'::regprocedure;
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  fn regprocedure := 'public.zella_owner_continue_plan(uuid)'::regprocedure;
  source_hash text := '77e597cd12a3556dffaf7ec8e2db2cd1';
  target_hash text := '5b8c2748b86ad984bae13d715968d81e';
  source_check text := $s$    raise exception 'NOT_OWNER';
  end if;
$s$;
  target_check text := $t$    raise exception 'NOT_OWNER';
  end if;

  -- the end date has passed: the plan has ended even before the cancellation job runs (Stripe ended it already)
  if exists (select 1 from businesses where id = p_business_id and cancel_at <= now() and cancelled_at is null) then
    raise exception 'PLAN_ENDED';
  end if;
$t$;
  v_source text;
begin
  select prosrc into v_source from pg_proc where oid = fn;
  if md5(v_source) = target_hash then return; end if;
  if md5(v_source) is distinct from source_hash or md5(replace(v_source, source_check, target_check)) is distinct from target_hash then
    raise exception 'VERSION_MISMATCH: %', fn;
  end if;
  execute replace(pg_get_functiondef(fn), source_check, target_check);
end $$;
commit;
