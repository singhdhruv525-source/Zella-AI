-- Zella Voice: erasing a customer also clears customers.lost_reason, the free text staff write when a lead is lost
-- (owner decision D-135, PRV-5). Isolated test database only (QA-1); fake values (SEC-4). Rolled back at the end.
begin;

do $$
declare
  owner_id constant uuid := gen_random_uuid();
  manager_id constant uuid := gen_random_uuid();
  staff_id constant uuid := gen_random_uuid();
  other_owner_id constant uuid := gen_random_uuid();
  biz uuid; other_biz uuid;
  target uuid; direct uuid; neighbour uuid; elsewhere uuid;
  erasure uuid;
  c record;
begin
  insert into public.businesses (name, industry_id, is_active)
    select 'Erasure lost reason test', id, true from public.industries limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active)
    select 'Erasure lost reason other business', id, true from public.industries limit 1 returning id into other_biz;
  insert into auth.users (id, email, email_confirmed_at) values
    (owner_id, 'owner@example.com', now()), (manager_id, 'manager@example.com', now()),
    (staff_id, 'staff@example.com', now()), (other_owner_id, 'other-owner@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values
    (biz, owner_id, 'owner', 'active'), (biz, manager_id, 'manager', 'active'), (biz, staff_id, 'staff', 'active'),
    (other_biz, other_owner_id, 'owner', 'active');

  insert into public.customers (business_id, first_name, last_name, phone, lead_stage, lost_reason, lost_at, qualification)
    values (biz, 'Pat', 'Example', '+15555550100', 'lost', 'Moved away after the divorce', now(), '{"need": "boiler repair"}')
    returning id into target;
  insert into public.customers (business_id, first_name, phone, lead_stage, lost_reason, lost_at)
    values (biz, 'Sam', '+15555550101', 'lost', 'Chose another plumber', now()) returning id into direct;
  insert into public.customers (business_id, first_name, phone, lead_stage, lost_reason, lost_at)
    values (biz, 'Neighbour', '+15555550102', 'lost', 'Keep this reason', now()) returning id into neighbour;
  insert into public.customers (business_id, first_name, phone, lead_stage, lost_reason, lost_at)
    values (other_biz, 'Elsewhere', '+15555550103', 'lost', 'Other business reason', now()) returning id into elsewhere;
  insert into public.data_rights_requests (business_id, customer_id, kind) values (biz, target, 'erase') returning id into erasure;

  -- wrong roles: staff and a manager can't erase
  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    perform public.zella_erase_customer(biz, direct);
    raise exception 'TEST_FAIL: staff erased a customer';
  exception when others then
    if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', manager_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, direct);
    raise exception 'TEST_FAIL: a manager erased a customer';
  exception when others then
    if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;

  -- another business (TEN-7)
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(other_biz, elsewhere);
    raise exception 'TEST_FAIL: an owner erased another business''s customer';
  exception when others then
    if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  begin
    perform public.zella_erase_customer(biz, elsewhere);
    raise exception 'TEST_FAIL: an owner erased another business''s customer through their own business';
  exception when others then
    if sqlerrm <> 'NOT_FOUND' then raise; end if;
  end;

  -- the erasure request and a direct erasure
  perform public.zella_fulfil_data_rights_request(erasure);
  if not exists (select 1 from public.data_rights_requests where id = erasure and status = 'done') then
    raise exception 'TEST_FAIL: the erasure request was not completed';
  end if;
  if public.zella_erase_customer(biz, direct) is distinct from 'erased' then raise exception 'TEST_FAIL: direct erasure'; end if;
  reset role;

  for c in select * from public.customers where id in (target, direct) loop
    if c.lost_reason is not null then raise exception 'TEST_FAIL: lost_reason left after erasure: %', c.lost_reason; end if;
    if c.first_name <> 'Deleted' or c.last_name is not null or c.phone is not null or c.qualification <> '{}'::jsonb
       or c.status <> 'archived' or not c.do_not_contact then
      raise exception 'TEST_FAIL: the rest of the erasure changed: %', row_to_json(c);
    end if;
  end loop;

  if not exists (select 1 from public.customers where id = neighbour and lost_reason = 'Keep this reason' and first_name = 'Neighbour') then
    raise exception 'TEST_FAIL: erasure changed another customer of the same business';
  end if;
  if not exists (select 1 from public.customers where id = elsewhere and lost_reason = 'Other business reason' and status <> 'archived') then
    raise exception 'TEST_FAIL: erasure changed another business''s customer';
  end if;
end $$;

rollback;
