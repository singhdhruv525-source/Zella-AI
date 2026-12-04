-- AA14: keep registered routing identities on the row that the approved number move transfers.
-- Apply before deploying owner-provision-business. No existing rows change. The table's unique keys
-- continue to reserve both identities while the row exists, including during the hold and while paused.
-- A first Vapi link, label and status changes, and approved moves never replace a saved identity.
-- This does not change the separate release or business purge paths.
-- Rollback: sql/rollback/zella_phone_routing_identity_rollback.sql.
begin;

do $$
begin
  if to_regclass('public.business_phone_numbers') is null then
    raise exception 'VERSION_MISMATCH: business_phone_numbers is missing';
  end if;
  if to_regprocedure('public.zella_phone_routing_identity_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_phone_routing_identity_guard()'))) <> 'f868e10ec5242170b20820d493dfdf41' then
    raise exception 'VERSION_MISMATCH: zella_phone_routing_identity_guard differs';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass
    and tgname = 'zella_phone_routing_identity_guard' and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> '83f396b3329e1619c20b8e2e142303d3')) then
    raise exception 'VERSION_MISMATCH: zella_phone_routing_identity_guard trigger differs';
  end if;
end $$;

create or replace function public.zella_phone_routing_identity_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.e164 is distinct from old.e164 or
     (old.vapi_phone_number_id is not null and new.vapi_phone_number_id is distinct from old.vapi_phone_number_id) then
    raise exception 'PHONE_ROUTING_ID_IMMUTABLE' using errcode = '23514';
  end if;
  return new;
end $$;
revoke all on function public.zella_phone_routing_identity_guard() from public, anon, authenticated;

drop trigger if exists zella_phone_routing_identity_guard on public.business_phone_numbers;
create trigger zella_phone_routing_identity_guard before update of e164, vapi_phone_number_id
  on public.business_phone_numbers for each row execute function public.zella_phone_routing_identity_guard();

commit;
