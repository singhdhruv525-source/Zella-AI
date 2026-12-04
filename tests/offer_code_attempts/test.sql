insert into auth.users (id, email)
values ('faca0000-0000-0000-0000-000000000001', 'offer-owner@example.test'),
       ('faca0000-0000-0000-0000-000000000002', 'offer-admin@example.test');

insert into public.businesses (id, name, onboarding_status)
values ('faca0000-0000-0000-0000-000000000011', 'Offer limit A', 'active'),
       ('faca0000-0000-0000-0000-000000000012', 'Offer limit B', 'active'),
       ('faca0000-0000-0000-0000-000000000013', 'Offer limit concurrent', 'active');

insert into public.business_members (business_id, user_id, role, status)
select id, 'faca0000-0000-0000-0000-000000000001', 'owner', 'active' from public.businesses where name like 'Offer limit %';
insert into public.business_members (business_id, user_id, role, status)
values ('faca0000-0000-0000-0000-000000000011', 'faca0000-0000-0000-0000-000000000002', 'admin', 'active');

insert into public.offers (id, name, code, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, stackable)
values ('faca0000-0000-0000-0000-000000000021', 'Code fixture', 'VALID-FIXTURE', 'active', 'percent', 1000,
        now() - interval '1 day', now() + interval '1 day', array['dashboard'], true),
       ('faca0000-0000-0000-0000-000000000022', 'Dashboard fixture', null, 'active', 'percent', 1000,
        now() - interval '1 day', now() + interval '1 day', array['dashboard'], true),
       ('faca0000-0000-0000-0000-000000000023', 'Paused fixture', 'PAUSED-FIXTURE', 'paused', 'percent', 1000,
        now() - interval '1 day', now() + interval '1 day', array['dashboard'], true);

-- Includes rejections already recorded by the old preview RPC.
insert into public.offer_events (business_id, kind, created_at)
select 'faca0000-0000-0000-0000-000000000011', 'code_rejected', now() - interval '30 minutes'
from generate_series(1, 5);
insert into public.offer_events (business_id, kind, created_at)
select 'faca0000-0000-0000-0000-000000000012', 'code_rejected', now() - interval '61 minutes'
from generate_series(1, 10);
insert into public.offer_events (business_id, kind)
select 'faca0000-0000-0000-0000-000000000013', 'code_rejected' from generate_series(1, 9);

begin;
set local role authenticated;
set local request.jwt.claims = '{"sub":"faca0000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}';
do $$
declare a uuid := 'faca0000-0000-0000-0000-000000000011';
begin
  assert (public.zella_offer_check_code(a, 'FIXTURE-MISS') ->> 'reason') = 'not_found', 'admin can preview';
  begin
    perform public.zella_offer_claim(a, null, 'VALID-FIXTURE', 'fixture-denied');
    raise exception 'Claim by admin was accepted';
  exception when raise_exception then
    if sqlerrm <> 'OWNER_ONLY' then raise; end if;
  end;
end $$;
commit;

begin;
set local role authenticated;
set local request.jwt.claims = '{"sub":"faca0000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}';
do $$
declare
  a uuid := 'faca0000-0000-0000-0000-000000000011';
  b uuid := 'faca0000-0000-0000-0000-000000000012';
  dashboard uuid := 'faca0000-0000-0000-0000-000000000022';
  r jsonb;
begin
  -- A is at six. Lookup failures, mismatches and core rejections all count.
  assert (public.zella_offer_claim(a, null, 'FIXTURE-MISS', 'fixture-miss') ->> 'reason') = 'not_found';
  assert (public.zella_offer_claim(a, dashboard, 'VALID-FIXTURE', 'fixture-mismatch') ->> 'reason') = 'not_found';
  assert (public.zella_offer_claim(a, null, 'PAUSED-FIXTURE', 'fixture-paused') ->> 'reason') = 'paused';
  assert (public.zella_offer_check_code(a, 'FIXTURE-MISS') ->> 'reason') = 'not_found';
  assert (public.zella_offer_check_code(a, 'VALID-FIXTURE') ->> 'reason') = 'too_many_attempts';
  assert (public.zella_offer_claim(a, null, 'VALID-FIXTURE', 'fixture-blocked') ->> 'reason') = 'too_many_attempts';
  assert (public.zella_offer_claim(a, dashboard, null, 'fixture-dashboard') ->> 'status') = 'pending';

  -- The other business retains its own allowance; stale events do not count.
  assert (public.zella_offer_check_code(b, 'valid-fixture') ->> 'ok')::boolean;
  r := public.zella_offer_claim(b, null, 'valid-fixture', 'fixture-valid');
  assert (r ->> 'status') = 'pending';
  assert (public.zella_offer_claim(b, null, 'VALID-FIXTURE', 'fixture-valid') ->> 'redemption_id') = (r ->> 'redemption_id');
  assert (public.zella_offer_claim(b, null, 'PAUSED-FIXTURE', 'fixture-valid') ->> 'reason') = 'not_found';
  begin
    perform public.zella_offer_claim(b, null, 'FIXTURE-MISS', repeat('x', 121));
    raise exception 'Oversized claim key was accepted';
  exception when raise_exception then
    if sqlerrm <> 'IDEMPOTENCY_KEY_TOO_LONG' then raise; end if;
  end;
  -- checked last, so a run without the migration fails on the limit itself (QA-3)
  assert not has_function_privilege('authenticated', 'public.zella_offer_code_attempt_allowed(uuid)', 'EXECUTE');
  assert not has_function_privilege('anon', 'public.zella_offer_code_attempt_allowed(uuid)', 'EXECUTE');
  assert not has_function_privilege('authenticated', 'public.zella_offer_find_code(text)', 'EXECUTE');
  assert not has_function_privilege('authenticated', 'public.zella_offer_redeem_core(uuid,uuid,text,text,text)', 'EXECUTE');
end $$;
commit;

do $$
begin
  assert not exists (select 1 from public.offer_redemptions where idempotency_key = 'fixture-blocked');
  assert not exists (select 1 from public.offer_events where detail::text like '%FIXTURE-MISS%');
  raise notice 'PASS shared limit, rolling hour, business isolation, roles and claim compatibility';
end $$;
