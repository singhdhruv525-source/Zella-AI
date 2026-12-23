begin;
-- Match the production nullability used by tests/security_fixes/privacy_retention.sh.
alter table public.customers alter column qualification drop not null;

do $$
declare
  owner_id constant uuid := gen_random_uuid();
  staff_id constant uuid := gen_random_uuid();
  biz uuid;
  target uuid;
  other_customer uuid;
  req uuid;
  other_req uuid;
  erasure uuid;
  other_biz uuid;
  other_biz_customer uuid;
  other_biz_req uuid;
begin
  insert into public.businesses (name, industry_id, is_active)
    select 'Erasure test', id, true from public.industries limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at)
    values (owner_id, 'owner@example.com', now()), (staff_id, 'staff@example.com', now());
  insert into public.business_members (business_id, user_id, role, status)
    values (biz, owner_id, 'owner', 'active'), (biz, staff_id, 'staff', 'active');
  insert into public.customers (business_id, first_name)
    values (biz, 'Target') returning id into target;
  insert into public.customers (business_id, first_name)
    values (biz, 'Other') returning id into other_customer;
  insert into public.customer_requests (business_id, customer_id, kind, summary, due_at)
    values (biz, target, 'complaint', 'Customer complaint', now()) returning id into req;
  insert into public.customer_requests (business_id, customer_id, kind, summary, due_at, resolution_note)
    values (biz, other_customer, 'complaint', 'Other complaint', now(), 'Keep this note') returning id into other_req;
  insert into public.calls (business_id, customer_id, direction, status, external_call_id)
    values (biz, target, 'inbound', 'answered', 'erasure-note-test-call');
  -- another business (TEN-7): its customer's note must never be touched by this business's erasure
  insert into public.businesses (name, industry_id, is_active)
    select 'Erasure other business', id, true from public.industries limit 1 returning id into other_biz;
  insert into public.customers (business_id, first_name)
    values (other_biz, 'Elsewhere') returning id into other_biz_customer;
  insert into public.customer_requests (business_id, customer_id, kind, summary, due_at, resolution_note)
    values (other_biz, other_biz_customer, 'complaint', 'Elsewhere complaint', now(), 'Other business note') returning id into other_biz_req;
  insert into public.data_rights_requests (business_id, customer_id, kind)
    values (biz, target, 'erase') returning id into erasure;

  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  perform public.zella_update_customer_request(req, 'resolved', 'Synthetic personal note');
  if not exists (select 1 from public.customer_requests where id = req and resolution_note = 'Synthetic personal note') then
    raise exception 'Staff could not read the stored note before erasure';
  end if;

  -- wrong role: staff can't erase
  begin
    perform public.zella_erase_customer(biz, target);
    raise exception 'Staff erased a customer';
  exception when others then
    if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;

  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  -- wrong business: this owner names the other business, or the other business's customer under their own
  begin
    perform public.zella_erase_customer(other_biz, other_biz_customer);
    raise exception 'An owner erased another business''s customer';
  exception when others then
    if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  begin
    perform public.zella_erase_customer(biz, other_biz_customer);
    raise exception 'An owner erased another business''s customer through their own business';
  exception when others then
    if sqlerrm <> 'NOT_FOUND' then raise; end if;
  end;
  perform public.zella_fulfil_data_rights_request(erasure);
  if not exists (select 1 from public.data_rights_requests where id = erasure and status = 'done') then
    raise exception 'Erasure request was not completed';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  if not exists (select 1 from public.customer_requests where id = req and business_id = biz
    and customer_id = target and status = 'resolved' and summary = '[removed]' and resolution_note = '[removed]') then
    raise exception 'Erasure did not scrub the note while preserving the request workflow';
  end if;
  if not exists (select 1 from public.customer_requests where id = other_req and resolution_note = 'Keep this note') then
    raise exception 'Erasure modified another customer''s note';
  end if;
  reset role;
  if not exists (select 1 from public.customer_requests where id = other_biz_req and resolution_note = 'Other business note') then
    raise exception 'Erasure modified another business''s note';
  end if;
  if not exists (select 1 from public.provider_deletions
    where business_id = biz and external_id = 'erasure-note-test-call' and reason = 'customer_erasure') then
    raise exception 'Erasure did not queue the Vapi copy';
  end if;
end $$;
select 'PASS erasing a customer clears their resolution notes, keeps the request, and touches no other customer or business';
rollback;
