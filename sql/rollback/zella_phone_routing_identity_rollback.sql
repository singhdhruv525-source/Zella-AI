-- Undo sql/zella_phone_routing_identity.sql exactly. No rows change.
-- Apply with sql/rollback/run.sh and the owner's approval.
begin;

do $$
begin
  if to_regprocedure('public.zella_phone_routing_identity_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_phone_routing_identity_guard()'))) <> 'f868e10ec5242170b20820d493dfdf41' then
    raise exception 'ROLLBACK_DRIFT: zella_phone_routing_identity_guard differs';
  end if;
  if to_regclass('public.business_phone_numbers') is not null and exists (
    select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass
      and tgname = 'zella_phone_routing_identity_guard' and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> '83f396b3329e1619c20b8e2e142303d3')) then
    raise exception 'ROLLBACK_DRIFT: zella_phone_routing_identity_guard trigger differs';
  end if;
end $$;

drop trigger if exists zella_phone_routing_identity_guard on public.business_phone_numbers;
drop function if exists public.zella_phone_routing_identity_guard();

commit;
