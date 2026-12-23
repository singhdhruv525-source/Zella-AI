-- A lead moved to the stage it is already in changes nothing (owner, 12 Dec 2026). Safe to run twice; refuses
-- unexpected function bodies. Rollback: sql/rollback/zella_lead_stage_unchanged_rollback.sql. No data or grant changes.
-- Verify: tests/lead_stage_unchanged/run.sh on an ISOLATED copy of production (tests/lib/build_live.sh). Never production.
-- WHY (CodeAnt on #785, BE-4, NN-6): zella_set_lead_stage applied every side effect on every call, so moving a converted
-- lead to Converted again (the Leads bulk "Move to", or the lead panel) reset converted_at, added a second onboarding
-- task, and cancelled callbacks, reminders and quotes again. The rule belongs in the database, so every screen and worker
-- gets it: a call with the stage the lead already has now returns at once, after the same permission and input checks.
-- VERSION GUARD (DB-3): md5(prosrc) of public.zella_set_lead_stage(uuid,text,text,integer) must be production's
-- (fb66a7862606a00996c6b8a41425999b: the body in sql/baseline, which no file in sql/MANIFEST replaces; the same hash on
-- tests/lib/build_live.sh's copy of production) or this file's (759433c6998b14894af7fbf19b8b9da0).
-- WHO CAN DO WHAT AFTER: unchanged. Owners, admins, managers and staff (zella_can_edit) set stages; viewers and other
-- businesses get NOT_ALLOWED; an erased customer gets CUSTOMER_ERASED; a bad stage BAD_STAGE; Lost without a reason
-- REASON_REQUIRED. Those checks still run first, so an unchanged call is refused exactly as before when it should be.
-- VERIFY: select md5(prosrc) from pg_proc where oid = 'public.zella_set_lead_stage(uuid,text,text,integer)'::regprocedure;
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  fn regprocedure := 'public.zella_set_lead_stage(uuid,text,text,integer)'::regprocedure;
  source_hash text := 'fb66a7862606a00996c6b8a41425999b';
  target_hash text := '759433c6998b14894af7fbf19b8b9da0';
  source_check text := $s$if p_stage = 'lost' and nullif(trim(coalesce(p_reason, '')), '') is null then raise exception 'REASON_REQUIRED'; end if;
$s$;
  target_check text := $t$if p_stage = 'lost' and nullif(trim(coalesce(p_reason, '')), '') is null then raise exception 'REASON_REQUIRED'; end if;
  -- already in this stage: nothing changes (no new conversion date, no second onboarding task, no tasks closed again)
  if c.lead_stage is not distinct from p_stage then return p_stage; end if;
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
