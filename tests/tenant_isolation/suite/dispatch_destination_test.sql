-- applies: sql/zella_dispatch_destination.sql
-- F-05 (Sev2): an outgoing text or email of one business goes only to its own verified customer, or, with no customer,
-- to an active member of that business; never to another business's customer or member (TEN-3, TEN-5, TEN-13,
-- REQ-AUT-ISO-02). Opt-out still wins, per business (NN-8).
insert into public.profiles (id, phone)
select ('7e000000-0000-4000-8000-0000000000' || b || '1')::uuid, '+1555555012' || (ascii(b) - 96) from unnest(array['a', 'b', 'c']) b
on conflict (id) do update set phone = excluded.phone;
update public.customers set email = 'customer-' || right(id::text, 1) || '@example.com' where business_id in
  ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-00000000000c');
-- a live text also needs an approved registration (sql/zella_texting_registration.sql); without one it is held before the
-- destination is looked at, and this test would prove nothing
insert into public.texting_registrations (business_id, status, approved_at)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'approved', now() from unnest(array['a', 'b', 'c']) b;
set local role service_role;
do $$ declare r jsonb; v_to text; v_cust uuid; v_biz uuid; t record; begin
  -- A's event with B's or C's customer destination, and A's customer under B: refused, dry run and live
  for t in select * from (values
      ('sms', 'a', 'a', '+15555550102'), ('sms', 'a', 'a', '+15555550103'), ('email', 'a', 'a', 'customer-b@example.com'),
      ('sms', 'b', 'b', '+15555550101'), ('email', 'c', 'c', 'customer-a@example.com'),
      ('sms', 'a', null, '+15555550122'), ('email', 'a', null, 'user-b1@example.com'), ('email', 'c', null, 'user-a2@example.com')) v(ch, biz, cust, dest),
      unnest(array['dry_run', 'queued']) st loop
    v_biz := ('7e000000-0000-4000-8000-00000000000' || t.biz)::uuid;
    v_cust := case when t.cust is null then null else ('7e000000-0000-4000-8000-0000000000c' || t.cust)::uuid end;
    begin
      if t.ch = 'sms' then
        r := public.zella_log_outbound_sms(v_biz, v_cust, t.dest, '+1555555011' || (ascii(t.biz) - 96), 'suite. Reply STOP to opt out.', 'suite-' || md5(t::text), t.st, '{}');
      else
        r := public.zella_log_outbound_email(v_biz, v_cust, t.dest, null, 's', 'suite', null, 'suite-' || md5(t::text), t.st, '{}');
      end if;
      raise exception 'Assert % of Business % to % was accepted: %', t.ch, t.biz, t.dest, r;
    exception when others then if sqlerrm not like 'DESTINATION_MISMATCH%' then raise; end if; end;
  end loop;
  -- each business's own customer and own owner: logged
  for t in select b from unnest(array['a', 'b', 'c']) b loop
    v_biz := ('7e000000-0000-4000-8000-00000000000' || t.b)::uuid;
    r := public.zella_log_outbound_sms(v_biz, ('7e000000-0000-4000-8000-0000000000c' || t.b)::uuid, '+1555555010' || (ascii(t.b) - 96), '+1555555011' || (ascii(t.b) - 96), 'suite. Reply STOP to opt out.', 'suite-own-sms-' || t.b, 'queued', '{}');
    assert r ->> 'duplicate' = 'false', 'own customer text of ' || t.b;
    r := public.zella_log_outbound_email(v_biz, ('7e000000-0000-4000-8000-0000000000c' || t.b)::uuid, 'customer-' || t.b || '@example.com', null, 's', 'suite', null, 'suite-own-email-' || t.b, 'dry_run', '{}');
    assert r ->> 'duplicate' = 'false', 'own customer email of ' || t.b;
    r := public.zella_log_outbound_email(v_biz, null, 'user-' || t.b || '1@example.com', null, 's', 'suite', null, 'suite-own-owner-' || t.b, 'queued', '{"to_owner": true}');
    assert r ->> 'duplicate' = 'false', 'owner email of ' || t.b;
  end loop;
end $$;
-- a customer of A whose stored email holds two addresses (one of them B's customer's) is refused, dry run and live
insert into public.customers (id, business_id, first_name, email) values
 ('7e000000-0000-4000-8000-0000000000da', '7e000000-0000-4000-8000-00000000000a', 'Two', 'two@example.com,customer-b@example.com');
set local role service_role;
do $$ declare r jsonb; st text; begin
  foreach st in array array['dry_run', 'queued'] loop
    begin
      r := public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000da',
             'two@example.com,customer-b@example.com', null, 's', 'suite', null, 'suite-two-' || st, st, '{}');
      raise exception 'Assert an email to two addresses (%) was accepted: %', st, r;
    exception when others then if sqlerrm not like 'DESTINATION_MISMATCH%' then raise; end if; end;
  end loop;
end $$;
-- A's customer says STOP to A: A may not text them; B and C customers are untouched (NN-8, per business)
-- (through the path bound to the number it was sent to, F-07)
select public.zella_receive_inbound_sms('+15555550111', '+15555550101', 'STOP', 'suite-stop-a');
reset role;
do $$ begin
  assert not public.zella_can_contact('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'sms', 'transactional'), 'A''s customer opted out of A';
  assert public.zella_can_contact('7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000000cb', 'sms', 'transactional'), 'B untouched';
  assert public.zella_can_contact('7e000000-0000-4000-8000-00000000000c', '7e000000-0000-4000-8000-0000000000cc', 'sms', 'transactional'), 'C untouched';
  assert exists (select 1 from public.sms_messages where business_id = '7e000000-0000-4000-8000-00000000000a' and direction = 'inbound' and message_body = 'STOP'), 'STOP recorded';
end $$;
select 'PASS F-05 dispatch destination: A, B and C each send only to their own customer or member, 18 mixed sends refused (2 to a stored two-address email); STOP to A stops A only';
