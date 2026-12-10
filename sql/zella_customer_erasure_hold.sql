-- Zella Voice: no customer erasure while the business is under a legal hold (PRV-4; CodeRabbit security fix, PR #223).
--
-- WHY: PRV-4 keeps everything under an active legal hold until counsel releases it, and the retention purge, the
-- business purge and account deletion all check zella_retention_on_hold under the shared advisory lock
-- 'zella_legal_holds'. zella_erase_customer (production md5 cb3dea72734a983fefb44551d09f95fe) did not: an owner or
-- admin could erase a held customer's messages, call transcripts and recordings directly, or through
-- zella_fulfil_data_rights_request, and queue the Vapi copies for deletion.
-- WHAT: zella_erase_customer takes the same transaction lock as zella_legal_hold_place, then refuses with LEGAL_HOLD
-- while the business is on hold, before the approval is used or anything changes. Nothing else changes; after the
-- hold is released the approved erasure works as before.
-- VERSION GUARD (DB-3): the function must be production's version (cb3dea72...), the resolution note version
-- (sql/zella_erase_customer_resolution_note.sql, 389b0421fde19766c8f8223e27aeec5b) or the older version without
-- provider deletion (3e070f982d65afbe1bf78ea4af835fe8), or already patched by this file; otherwise VERSION_MISMATCH.
-- ORDER: after sql/zella_data_retention.sql; when PR #215 is also applied, apply its file first.
-- SAFE TO RUN TWICE (DB-2): a patched function is left as it is.
-- WHO CAN DO WHAT AFTER: unchanged, except no erasure during a hold (stable code LEGAL_HOLD, DB-12).
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
--         -- 20720c3001195bfe73048d05f74b2252 on production's version, 7c5d2561f8db45f9f7adcee5d1d054c6 after #215
-- TESTS: tests/security_fixes/customer_erasure_hold.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_customer_erasure_hold_rollback.sql restores the function exactly;
-- run it before rolling back #215 or zella_privacy_retention. DEPLOY: database only, owner's approval (NN-4).
-- Rules: PRV-4, PRV-5, TEN-3, DB-1 to DB-4, DB-12, QA-3.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  d text := pg_get_functiondef(to_regprocedure('public.zella_erase_customer(uuid,uuid)'));
  v text := md5(d);
begin
  if to_regprocedure('public.zella_retention_on_hold(uuid)') is null
      or to_regclass('public.legal_holds') is null then
    raise exception 'VERSION_MISMATCH: apply zella_data_retention first';
  end if;
  if v in ('3e5bf08cff15ad4081b2a8c91e484ace', '20720c3001195bfe73048d05f74b2252', '7c5d2561f8db45f9f7adcee5d1d054c6') then return; end if;
  if v is null or v not in ('3e070f982d65afbe1bf78ea4af835fe8', 'cb3dea72734a983fefb44551d09f95fe', '389b0421fde19766c8f8223e27aeec5b') then
    raise exception 'VERSION_MISMATCH: unexpected public.zella_erase_customer(uuid,uuid) definition';
  end if;
  execute replace(d, $old$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
$old$, $new$  -- Use the same transaction lock as platform legal hold placement.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_legal_holds', 0));
  if public.zella_retention_on_hold(p_business_id) then raise exception 'LEGAL_HOLD'; end if;
  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
$new$);
end $$;

commit;
