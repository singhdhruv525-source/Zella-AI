-- Zella Voice: a customer erasure (PRV-5) completes on production's schema, where customers.qualification is NOT NULL,
-- and leaves none of the customer's personal fields behind. Isolated test database only (QA-1); fake values (SEC-4).
-- Rolled back at the end, so it can run again on the same database.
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
  v text;
begin
  -- the column stays as production has it: NOT NULL, default '{}'
  if (select is_nullable from information_schema.columns
       where table_schema = 'public' and table_name = 'customers' and column_name = 'qualification') <> 'NO' then
    raise exception 'setup: customers.qualification is expected to be NOT NULL, as on production';
  end if;

  insert into public.businesses (name, industry_id, is_active)
    select 'Erasure qualification test', id, true from public.industries limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active)
    select 'Erasure qualification other business', id, true from public.industries limit 1 returning id into other_biz;
  insert into auth.users (id, email, email_confirmed_at) values
    (owner_id, 'owner@example.com', now()), (manager_id, 'manager@example.com', now()),
    (staff_id, 'staff@example.com', now()), (other_owner_id, 'other-owner@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values
    (biz, owner_id, 'owner', 'active'), (biz, manager_id, 'manager', 'active'), (biz, staff_id, 'staff', 'active'),
    (other_biz, other_owner_id, 'owner', 'active');

  -- the personal fields this test checks filled, qualification answers included
  insert into public.customers (business_id, first_name, last_name, phone, email, address, notes, date_of_birth, company_name,
                                tags, metadata, qualification)
    values (biz, 'Pat', 'Example', '+15555550100', 'pat@example.com', '1 Test Street', 'Gate code 1234', '1980-01-02',
            'Example Co', '{vip}', '{"pet": "dog"}', '{"need": "boiler repair", "budget": "500"}')
    returning id into target;
  insert into public.customers (business_id, first_name, last_name, phone, email, qualification)
    values (biz, 'Sam', 'Example', '+15555550101', 'sam@example.com', '{"need": "new boiler"}') returning id into direct;
  insert into public.customers (business_id, first_name, phone, qualification)
    values (biz, 'Neighbour', '+15555550102', '{"need": "keep this answer"}') returning id into neighbour;
  insert into public.customers (business_id, first_name, phone, qualification)
    values (other_biz, 'Elsewhere', '+15555550103', '{"need": "other business answer"}') returning id into elsewhere;
  insert into public.data_rights_requests (business_id, customer_id, kind) values (biz, target, 'erase') returning id into erasure;

  -- wrong roles: staff and a manager can't erase (only owners and admins)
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

  -- another business (TEN-7): this owner can't erase the other business's customer either way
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

  -- the erasure request completes (this is what failed with a not-null violation)
  perform public.zella_fulfil_data_rights_request(erasure);
  if not exists (select 1 from public.data_rights_requests where id = erasure and status = 'done') then
    raise exception 'TEST_FAIL: the erasure request was not completed';
  end if;
  -- and a direct erasure too
  v := public.zella_erase_customer(biz, direct);
  if v is distinct from 'erased' then raise exception 'TEST_FAIL: direct erasure returned %', v; end if;
  reset role;

  -- the personal fields this test fills are cleared; qualification goes back to the column's neutral default (not
  -- every free text field: customers.lost_reason is cleared from sql/zella_erase_customer_lost_reason.sql, PR #684, on)
  for c in select * from public.customers where id in (target, direct) loop
    if c.first_name <> 'Deleted' or c.last_name is not null or c.phone is not null or c.email is not null
       or c.address is not null or c.notes is not null or c.date_of_birth is not null or c.company_name is not null
       or c.tags <> '{}' or c.metadata <> '{}'::jsonb or c.qualification <> '{}'::jsonb
       or not c.do_not_contact or c.status <> 'archived' then
      raise exception 'TEST_FAIL: personal fields left after erasure: %', row_to_json(c);
    end if;
  end loop;
  if (select count(*) from public.audit_logs where action = 'customer_erased' and business_id = biz and entity_id in (target, direct)) <> 2 then
    raise exception 'TEST_FAIL: the erasure audit records are missing';
  end if;

  -- another customer of the same business and the other business's customer are untouched
  if not exists (select 1 from public.customers where id = neighbour and first_name = 'Neighbour' and phone = '+15555550102'
                   and qualification = '{"need": "keep this answer"}'::jsonb) then
    raise exception 'TEST_FAIL: erasure changed another customer of the same business';
  end if;
  if not exists (select 1 from public.customers where id = elsewhere and first_name = 'Elsewhere' and phone = '+15555550103'
                   and qualification = '{"need": "other business answer"}'::jsonb and status <> 'archived') then
    raise exception 'TEST_FAIL: erasure changed another business''s customer';
  end if;
end $$;

rollback;
