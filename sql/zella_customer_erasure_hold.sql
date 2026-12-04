-- PRV-4: tenant owners/admins cannot erase a customer's records while a platform legal hold is active.
-- Requires sql/zella_data_retention.sql and the erasure definition from sql/zella_review_sql_fixes.sql.
-- If deploying with sql/zella_privacy_retention.sql, apply this file after it to retain Vapi deletion queueing.
-- Verify: bash tests/security_fixes/customer_erasure_hold.sh (isolated PostgreSQL).
-- Rollback: sql/rollback/zella_customer_erasure_hold_rollback.sql. Safe to run twice.
begin;

do $$
declare
  d text := pg_get_functiondef(to_regprocedure('public.zella_erase_customer(uuid,uuid)'));
  v text := md5(d);
begin
  if to_regprocedure('public.zella_retention_on_hold(uuid)') is null
      or to_regclass('public.legal_holds') is null then
    raise exception 'VERSION_MISMATCH: apply zella_data_retention first';
  end if;
  if v in ('3e5bf08cff15ad4081b2a8c91e484ace', '20720c3001195bfe73048d05f74b2252') then return; end if;
  if v is null or v not in ('3e070f982d65afbe1bf78ea4af835fe8', 'cb3dea72734a983fefb44551d09f95fe') then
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
