-- Zella Voice: after an erasure, marking the erased customer lost again must not write a new lost_reason (free text,
-- PRV-2) back (D-135, PRV-5). zella_set_lead_stage refuses an erased customer with CUSTOMER_ERASED for every member
-- role that may change stages; a member of another business still gets NOT_ALLOWED; customers that were not erased
-- still take a stage and a reason. Isolated test database only (QA-1); fake values (SEC-4). Rolled back at the end.
begin;

do $$
declare
  owner_id constant uuid := gen_random_uuid();
  staff_id constant uuid := gen_random_uuid();
  other_owner_id constant uuid := gen_random_uuid();
  biz uuid; other_biz uuid; target uuid; neighbour uuid; who uuid; refused boolean;
begin
  insert into public.businesses (name, industry_id, is_active)
    select 'Relost test', id, true from public.industries limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active)
    select 'Relost other business', id, true from public.industries limit 1 returning id into other_biz;
  insert into auth.users (id, email, email_confirmed_at) values
    (owner_id, 'owner@example.com', now()), (staff_id, 'staff@example.com', now()),
    (other_owner_id, 'other-owner@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values
    (biz, owner_id, 'owner', 'active'), (biz, staff_id, 'staff', 'active'), (other_biz, other_owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone, lead_stage, assigned_to)   -- the staff member's own leads: staff change no others (sql/zella_staff_own_work.sql)
    values (biz, 'Pat', '+15555550100', 'contacted', staff_id) returning id into target;
  insert into public.customers (business_id, first_name, phone, lead_stage, assigned_to)
    values (biz, 'Neighbour', '+15555550102', 'contacted', staff_id) returning id into neighbour;

  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
  reset role;
  -- whatever the erasure version clears, this test checks only what a later stage change writes back
  update public.customers set lost_reason = null where id = target;

  set local role authenticated;
  foreach who in array array[owner_id, staff_id] loop
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    if auth.uid() is distinct from who then raise exception 'TEST_FAIL: the loop did not act as %', who; end if;
    refused := false;
    begin
      perform public.zella_set_lead_stage(target, 'lost', 'Moved away after the divorce');
    exception when others then
      if sqlerrm <> 'CUSTOMER_ERASED' then raise exception 'TEST_FAIL: expected CUSTOMER_ERASED, got %', sqlerrm; end if;
      refused := true;
    end;
    if not refused or (select lost_reason from public.customers where id = target) is not null then
      raise exception 'TEST_FAIL: lost reason written back after erasure (as %)', who;
    end if;
  end loop;

  -- another business's owner: NOT_ALLOWED, never a hint that the customer was erased (TEN-7)
  perform set_config('request.jwt.claims', json_build_object('sub', other_owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_set_lead_stage(target, 'lost', 'Probe');
    raise exception 'TEST_FAIL: another business changed the stage';
  exception when others then
    if sqlerrm <> 'NOT_ALLOWED' then raise exception 'TEST_FAIL: another business got %', sqlerrm; end if;
  end;

  -- a customer that was not erased still takes a stage and a reason
  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  if public.zella_set_lead_stage(neighbour, 'lost', 'Chose another plumber') is distinct from 'lost' then
    raise exception 'TEST_FAIL: stage change on a customer that was not erased';
  end if;
  reset role;
  if not exists (select 1 from public.customers where id = neighbour and lost_reason = 'Chose another plumber' and lead_stage = 'lost') then
    raise exception 'TEST_FAIL: the customer that was not erased lost its reason';
  end if;
  if (select lead_stage from public.customers where id = target) <> 'contacted' then
    raise exception 'TEST_FAIL: the erased customer''s stage changed';
  end if;
end $$;

rollback;
