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
begin
  insert into public.businesses (name, industry_id, is_active)
    select 'Erasure test', id, true from public.industries limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at)
    values (owner_id, 'owner@erasure.test', now()), (staff_id, 'staff@erasure.test', now());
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
  insert into public.data_rights_requests (business_id, customer_id, kind)
    values (biz, target, 'erase') returning id into erasure;

  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  perform public.zella_update_customer_request(req, 'resolved', 'Synthetic personal note');
  if not exists (select 1 from public.customer_requests where id = req and resolution_note = 'Synthetic personal note') then
    raise exception 'Staff could not read the stored note before erasure';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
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
  if not exists (select 1 from public.provider_deletions
    where business_id = biz and external_id = 'erasure-note-test-call' and reason = 'customer_erasure') then
    raise exception 'Erasure did not queue the Vapi copy';
  end if;
end $$;
rollback;
