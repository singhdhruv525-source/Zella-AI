-- Refused cross-business requests are recorded for investigation, and the record leaks nothing (TEN-15, TEN-13,
-- SEC-14; tenant isolation finding F-13). Three businesses: A's worker uses B's customer; C is a bystander.
-- Run on an isolated database with sql/zella_tenant_mismatch_log.sql applied (tests/security/run.sh). Fake data only.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) values
  ('6b000000-0000-4000-8000-0000000000a1', 'owner-a@example.com', now()), ('6b000000-0000-4000-8000-0000000000b1', 'owner-b@example.com', now()),
  ('6b000000-0000-4000-8000-0000000000c1', 'owner-c@example.com', now());
insert into public.businesses (id, name) values ('6b000000-0000-4000-8000-00000000000a', 'Mismatch A'),
  ('6b000000-0000-4000-8000-00000000000b', 'Mismatch B'), ('6b000000-0000-4000-8000-00000000000c', 'Mismatch C');
insert into public.business_members (business_id, user_id, role, status) values
  ('6b000000-0000-4000-8000-00000000000a', '6b000000-0000-4000-8000-0000000000a1', 'owner', 'active'),
  ('6b000000-0000-4000-8000-00000000000b', '6b000000-0000-4000-8000-0000000000b1', 'owner', 'active'),
  ('6b000000-0000-4000-8000-00000000000c', '6b000000-0000-4000-8000-0000000000c1', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('6b000000-0000-4000-8000-0000000000cb', '6b000000-0000-4000-8000-00000000000b', 'Bea', '+15555550102');

-- A worker for A names B's customer: the entry refuses, the work rolls back, the refusal is recorded (path a).
create function pg_temp.worker_for_a(p_customer uuid) returns text language plpgsql as $$
declare v_msg text; v_det text; v_owner uuid;
begin
  begin
    select business_id into v_owner from public.customers where id = p_customer;
    if v_owner is distinct from '6b000000-0000-4000-8000-00000000000a' then
      perform public.zella_refuse_tenant_mismatch(jsonb_build_object('function', 'worker_for_a', 'reason', 'customer_other_business',
        'actor_kind', 'worker', 'business_id', '6b000000-0000-4000-8000-00000000000a', 'other_business_id', v_owner,
        'ids', jsonb_build_object('customer_id', p_customer)));
    end if;
    insert into public.sms_messages (business_id, customer_id, direction, status, message_body)
    values ('6b000000-0000-4000-8000-00000000000a', p_customer, 'outbound', 'queued', 'zt6');
    return 'sent';
  exception when check_violation then
    get stacked diagnostics v_msg = message_text, v_det = pg_exception_detail;
    if v_msg not like 'TENANT_MISMATCH%' then raise; end if;
    perform public.zella_record_tenant_mismatch(v_det::jsonb);
    return 'refused';
  end;
end $$;
set local role service_role;
do $$ begin assert pg_temp.worker_for_a('6b000000-0000-4000-8000-0000000000cb') = 'refused', 'A''s worker with B''s customer is refused'; end $$;
reset role;
do $$ begin
  assert not exists (select 1 from public.sms_messages where message_body = 'zt6'), 'nothing was sent or queued';
  assert (select count(*) from public.tenant_mismatches where trusted_business_id = '6b000000-0000-4000-8000-00000000000a'
            and other_business_id = '6b000000-0000-4000-8000-00000000000b' and reason = 'customer_other_business'
            and ids = '{"customer_id": "6b000000-0000-4000-8000-0000000000cb"}') = 1, 'one record under A naming B';
  assert not exists (select 1 from public.tenant_mismatches where '6b000000-0000-4000-8000-00000000000c' in (trusted_business_id, other_business_id)), 'C untouched';
end $$;

-- A guard trigger is a security definer function: it calls the refuse helper as its owner, whoever writes.
create function public.zt6_member_guard() returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_refuse_tenant_mismatch('{"function": "guard", "reason": "customer_other_business", "actor_kind": "member",
    "business_id": "6b000000-0000-4000-8000-00000000000a", "other_business_id": "6b000000-0000-4000-8000-00000000000b",
    "ids": {"customer_id": "6b000000-0000-4000-8000-0000000000cb"}}');
end $$;
grant execute on function public.zt6_member_guard() to authenticated;

-- No business member, of A, B or C, reads the log, records into it, calls the helpers, or learns B through a refusal.
set local role authenticated;
do $$ declare u text; v_det text; begin
  foreach u in array array['6b000000-0000-4000-8000-0000000000a1', '6b000000-0000-4000-8000-0000000000b1', '6b000000-0000-4000-8000-0000000000c1'] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    begin perform 1 from public.tenant_mismatches; raise exception 'member % read the log', u; exception when insufficient_privilege then if sqlerrm not like 'permission denied for table tenant_mismatches' then raise; end if; end;
    begin perform public.zella_record_tenant_mismatch('{}'); raise exception 'member % recorded', u; exception when insufficient_privilege then if sqlerrm not like 'permission denied for function zella_record_tenant_mismatch' then raise; end if; end;
    begin perform public.zella_refuse_tenant_mismatch('{}'); raise exception 'member % ran the refuse helper', u; exception when insufficient_privilege then if sqlerrm not like 'permission denied for function zella_refuse_tenant_mismatch' then raise; end if; end;
  end loop;
  perform set_config('request.jwt.claims', '{"sub": "6b000000-0000-4000-8000-0000000000a1", "role": "authenticated", "aal": "aal2"}', true);
  begin
    perform public.zt6_member_guard();
  exception when check_violation then get stacked diagnostics v_det = pg_exception_detail;
  end;
  assert v_det is not null and v_det not like '%6b000000-0000-4000-8000-00000000000b%' and v_det not like '%0000000000cb%',
    'a member''s refusal never names the other business or its record: ' || coalesce(v_det, 'none');
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.tenant_mismatches where '6b000000-0000-4000-8000-00000000000a' in (trusted_business_id, other_business_id)) = 1
     and (select count(*) from public.platform_alerts where kind = 'tenant_mismatch') = 1
     and (select occurrences from public.platform_alerts where kind = 'tenant_mismatch') = 1, 'the refuse helper wrote nothing';
end $$;
select 'PASS a cross-business worker request is refused, rolled back and recorded under A naming B (C untouched); members of A, B and C never read or write the log or call its functions, and a member''s refusal (through a definer guard) writes nothing and names neither B nor its record';
rollback;
