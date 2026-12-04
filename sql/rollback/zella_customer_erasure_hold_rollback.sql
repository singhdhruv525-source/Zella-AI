-- Restores the exact previous customer erasure definition and leaves its grants and data intact.
-- Run before rolling back privacy retention if both migrations were applied.
begin;

do $$
declare
  d text := pg_get_functiondef(to_regprocedure('public.zella_erase_customer(uuid,uuid)'));
  v text := md5(d);
begin
  if v in ('3e070f982d65afbe1bf78ea4af835fe8', 'cb3dea72734a983fefb44551d09f95fe') then return; end if;
  if v is null or v not in ('3e5bf08cff15ad4081b2a8c91e484ace', '20720c3001195bfe73048d05f74b2252') then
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
