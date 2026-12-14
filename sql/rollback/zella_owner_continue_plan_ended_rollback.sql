-- Exact rollback of sql/zella_owner_continue_plan_ended.sql: restores zella_owner_continue_plan as it was (an owner
-- could clear a cancellation whose date had passed, until the cancellation job ran). Safe to run twice; refuses
-- unexpected function bodies. No data or grant changes.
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
  source_hash text := '5b8c2748b86ad984bae13d715968d81e';
  target_hash text := '77e597cd12a3556dffaf7ec8e2db2cd1';
  source_check text := $s$    raise exception 'NOT_OWNER';
  end if;

  -- the end date has passed: the plan has ended even before the cancellation job runs (Stripe ended it already)
  if exists (select 1 from businesses where id = p_business_id and cancel_at <= now() and cancelled_at is null) then
    raise exception 'PLAN_ENDED';
  end if;
$s$;
  target_check text := $t$    raise exception 'NOT_OWNER';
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
