-- Undoes sql/zella_customer_erasure_hold.sql exactly: zella_erase_customer goes back to the version it patched (production's
-- cb3dea72..., the resolution note version 389b0421... or the older 3e070f98...), with its grants; no rows change.
-- Refuses (ROLLBACK_DRIFT) if the function changed since. Safe to run twice. Run it before rolling back
-- sql/zella_erase_customer_resolution_note.sql or sql/zella_privacy_retention.sql, with the owner's approval.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  d text := pg_get_functiondef(to_regprocedure('public.zella_erase_customer(uuid,uuid)'));
  v text := md5(d);
begin
  if v in ('3e070f982d65afbe1bf78ea4af835fe8', 'cb3dea72734a983fefb44551d09f95fe', '389b0421fde19766c8f8223e27aeec5b') then return; end if;
  if v is null or v not in ('3e5bf08cff15ad4081b2a8c91e484ace', '20720c3001195bfe73048d05f74b2252', '7c5d2561f8db45f9f7adcee5d1d054c6') then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erase_customer(uuid,uuid) definition';
  end if;
  execute replace(d, $old$  -- Use the same transaction lock as platform legal hold placement.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_legal_holds', 0));
  if public.zella_retention_on_hold(p_business_id) then raise exception 'LEGAL_HOLD'; end if;
  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
$old$, $new$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
$new$);
end $$;

commit;
