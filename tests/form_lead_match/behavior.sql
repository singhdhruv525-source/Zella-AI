-- A website or Meta lead form whose typed phone or email is already on file never changes that customer (owner,
-- 6 Dec 2026; #678's pattern): a new lead with a duplicate review, the typed details only in its notes and the review,
-- no automatic call, text or callback, and the form's consent kept as evidence until staff confirm it. Run on an
-- ISOLATED database only, through tests/form_lead_match/run.sh. Made up people and numbers (+1555555xxxx); everything
-- is rolled back. One PASS line per check.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0f100000-0000-0000-0000-0000000000a1', 'Form Lead A', 'UTC', true, 'active'),
  ('0f100000-0000-0000-0000-0000000000a2', 'Form Lead B', 'UTC', true, 'active');
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000000c1', '0f100000-0000-0000-0000-0000000000a1', 'Ana', 'Lee', '+15555550701', 'ana@example.com'),
  ('0f100000-0000-0000-0000-0000000000c3', '0f100000-0000-0000-0000-0000000000a1', 'Cy', 'Park', '+15555550703', null),
  ('0f100000-0000-0000-0000-0000000000c4', '0f100000-0000-0000-0000-0000000000a1', 'Dee', 'Park', '(555) 555-0703', null),
  ('0f100000-0000-0000-0000-0000000000c9', '0f100000-0000-0000-0000-0000000000a2', 'Eve', 'Moss', '+15555550711', 'eve@example.com');
-- Ana came from a past campaign (so a "last touch" written onto her shows)
update public.customers set metadata = '{"attribution": {"first_touch": {"channel": "website", "utm_source": "old"}}}'::jsonb where id = '0f100000-0000-0000-0000-0000000000c1';
-- Ana said STOP to marketing texts before
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000c1', public.zella_digits('+15555550701'), 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '1 day');
insert into auth.users (id, email, email_confirmed_at) values ('0f100000-0000-0000-0000-0000000000e1', 'owner@formlead.test', now()),
  ('0f100000-0000-0000-0000-0000000000e3', 'staff@formlead.test', now());
insert into public.profiles (id) values ('0f100000-0000-0000-0000-0000000000e1'), ('0f100000-0000-0000-0000-0000000000e3') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000e1', 'owner', 'active'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000e3', 'staff', 'active');
insert into public.website_forms (id, business_id, public_key) values ('0f100000-0000-0000-0000-0000000000f1', '0f100000-0000-0000-0000-0000000000a1', 'formleadtestkeyA');
insert into public.meta_connections (business_id, page_id, call_consent_confirmed) values ('0f100000-0000-0000-0000-0000000000a1', 'pg-formlead-a', false);

create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
create temp table snap as select id, md5(c::text) h from public.customers c
 where id in ('0f100000-0000-0000-0000-0000000000c1', '0f100000-0000-0000-0000-0000000000c3', '0f100000-0000-0000-0000-0000000000c4', '0f100000-0000-0000-0000-0000000000c9');
create temp table got (k text primary key, v jsonb);
create function pg_temp.web(p_k text, p_name text, p_phone text, p_email text, p_marketing boolean, p_kind text default 'contact_form') returns jsonb language sql as $$
  select public.zella_capture_web_lead('formleadtestkeyA', p_kind, p_name, p_phone, p_email, 'Hello, please get in touch', '{"utm_source": "test"}'::jsonb,
                                       p_marketing, null, 'ip-' || p_k, null, 'website');
$$;
create function pg_temp.meta(p_k text, p_name text, p_phone text, p_consent text) returns jsonb language plpgsql as $$
declare v uuid;
begin
  insert into public.meta_events (event_key, kind, page_id, business_id, payload)
  values ('lead:' || p_k, 'lead', 'pg-formlead-a', '0f100000-0000-0000-0000-0000000000a1', jsonb_build_object('leadgen_id', p_k, 'form_id', '991'))
  returning id into v;
  return public.zella_meta_capture_lead(v, jsonb_build_array(jsonb_build_object('name', 'full_name', 'values', jsonb_build_array(p_name)),
           jsonb_build_object('name', 'phone_number', 'values', jsonb_build_array(p_phone)),
           jsonb_build_object('name', 'consent_to_contact', 'values', jsonb_build_array(p_consent))), 'Spring');
end $$;
-- the lead a submission made: the customer of its newest lead_submissions row
create function pg_temp.lead_of(p_k text) returns uuid language sql as $$
  select (v ->> 'lead')::uuid from got where k = p_k;
$$;
create function pg_temp.resolve(p_review uuid, p_action text, p_user uuid) returns uuid language plpgsql as $$
declare v uuid;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_resolve_duplicate(p_review, p_action);
  execute 'reset role';
  return v;
end $$;
create function pg_temp.can(p_cust uuid, p_channel text, p_purpose text) returns boolean language sql as $$
  select public.zella_can_contact('0f100000-0000-0000-0000-0000000000a1', p_cust, p_channel, p_purpose);
$$;

create temp table ft0 as select id from public.followup_tasks;   -- the customers' own welcome messages, made above
-- 1. website form typing Ana's phone, another name and email, with marketing consent
insert into got values ('w1', pg_temp.web('w1', 'Zed Fox', '+15555550701', 'zed@example.com', true));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w1';
select pg_temp.check((select v ->> 'ok' from got where k = 'w1') = 'true', 'the visitor gets the usual thank you');
select pg_temp.check((select h from snap where id = '0f100000-0000-0000-0000-0000000000c1') = (select md5(c::text) from public.customers c where id = '0f100000-0000-0000-0000-0000000000c1'),
                     'a website form with a customer''s phone leaves that customer exactly as it was');
select pg_temp.check((select c.id <> '0f100000-0000-0000-0000-0000000000c1' and c.phone is null and c.email is null and c.notes like '%555%0701%' and c.notes like '%zed@example.com%'
                        from public.customers c where c.id = pg_temp.lead_of('w1')),
                     'it makes a new lead; the typed phone and email are only in its notes, never its phone or email');
select pg_temp.check((select count(*) = 1 from public.duplicate_reviews r where r.business_id = '0f100000-0000-0000-0000-0000000000a1' and r.status = 'open'
                        and r.customer_id = '0f100000-0000-0000-0000-0000000000c1' and r.incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w1')::text)
                     and exists (select 1 from public.crm_tasks t where t.customer_id = pg_temp.lead_of('w1') and t.kind = 'duplicate_review' and t.status = 'open'),
                     'with a duplicate review against that customer and a task for staff');
select pg_temp.check(not exists (select 1 from public.contact_consents k where k.business_id = '0f100000-0000-0000-0000-0000000000a1' and k.status = 'opted_in'
                        and (k.customer_id in ('0f100000-0000-0000-0000-0000000000c1', pg_temp.lead_of('w1')) or k.phone_digits = public.zella_digits('+15555550701') or k.email_lower = 'zed@example.com')),
                     'no consent is recorded: the form''s answer is kept as evidence only');
select pg_temp.check((select c.metadata -> 'form_consent' ->> 'status' = 'pending' and c.metadata -> 'form_consent' -> 'channels' @> '[{"channel": "email", "purpose": "marketing"}]'
                        from public.customers c where c.id = pg_temp.lead_of('w1')),
                     'the form''s consent is kept on the new lead as evidence, pending staff');
select pg_temp.check(not exists (select 1 from public.callbacks where business_id = '0f100000-0000-0000-0000-0000000000a1' and public.zella_digits(contact_number) = public.zella_digits('+15555550701'))
                     and not exists (select 1 from public.followup_tasks where customer_id in ('0f100000-0000-0000-0000-0000000000c1', pg_temp.lead_of('w1')) and id not in (select id from ft0)),
                     'no automatic call, text or callback for the matched submission');
select pg_temp.check((select s.status = 'accepted' and s.customer_id = pg_temp.lead_of('w1') and s.callback_id is null from public.lead_submissions s
                        where s.id = (select (v ->> 'submission_id')::uuid from got where k = 'w1')),
                     'the submission is recorded against the new lead');
select pg_temp.check(not pg_temp.can('0f100000-0000-0000-0000-0000000000c1', 'email', 'marketing') and not pg_temp.can('0f100000-0000-0000-0000-0000000000c1', 'sms', 'marketing'),
                     'consent lookups for the customer on file are unchanged (no marketing opt-in by a typed number)');
-- the same submission again within 10 minutes: no second lead
insert into got values ('w1b', pg_temp.web('w1b', 'Zed Fox', '+15555550701', 'zed@example.com', true));
select pg_temp.check((select count(*) = 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1' and notes like '%555%0701%')
                     and (select v ->> 'ok' = 'true' and not v ? 'submission_id' from got where k = 'w1b')
                     and exists (select 1 from public.lead_submissions where status = 'duplicate' and customer_id = pg_temp.lead_of('w1')),
                     'the same details again within 10 minutes are recorded as a duplicate, with no second lead');

-- 2. typing Ana's email only (a newsletter signup)
insert into got values ('w2', pg_temp.web('w2', 'Ann Other', null, 'ANA@example.com', false, 'newsletter_signup'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w2';
select pg_temp.check((select h from snap where id = '0f100000-0000-0000-0000-0000000000c1') = (select md5(c::text) from public.customers c where id = '0f100000-0000-0000-0000-0000000000c1')
                     and (select c.email is null and c.notes like '%ana@example.com%' from public.customers c where c.id = pg_temp.lead_of('w2'))
                     and exists (select 1 from public.duplicate_reviews r where r.customer_id = '0f100000-0000-0000-0000-0000000000c1' and r.incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text)
                     and not exists (select 1 from public.contact_consents k where k.email_lower = 'ana@example.com'),
                     'a customer''s email typed in a newsletter signup: a new lead under review, the customer and their consent untouched');

-- 3. a phone two customers share: a review against each, neither linked
insert into got values ('w3', pg_temp.web('w3', 'Flo Park', '555 555 0703', null, true, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w3';
select pg_temp.check((select count(*) = 2 from public.duplicate_reviews r where r.incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w3')::text
                        and r.customer_id in ('0f100000-0000-0000-0000-0000000000c3', '0f100000-0000-0000-0000-0000000000c4'))
                     and (select bool_and(s.h = md5(c::text)) from snap s join public.customers c on c.id = s.id where s.id in ('0f100000-0000-0000-0000-0000000000c3', '0f100000-0000-0000-0000-0000000000c4'))
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550703')),
                     'a phone two customers share: a review against each, both untouched, no callback');

-- 4. no match: as before (a new customer with the phone, a callback, the consent recorded)
insert into got values ('w4', pg_temp.web('w4', 'Gus New', '+15555550704', 'gus@example.com', true));
select pg_temp.check((select count(*) = 1 from public.customers c where c.business_id = '0f100000-0000-0000-0000-0000000000a1' and c.phone = '+15555550704' and c.email = 'gus@example.com')
                     and exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550704'))
                     and exists (select 1 from public.contact_consents where email_lower = 'gus@example.com' and status = 'opted_in'),
                     'a form whose details match nobody works as before');

-- 5. another business's customer's number: no match in this business, the other business untouched
insert into got values ('w5', pg_temp.web('w5', 'Hal Moss', '+15555550711', null, false));
select pg_temp.check((select h from snap where id = '0f100000-0000-0000-0000-0000000000c9') = (select md5(c::text) from public.customers c where id = '0f100000-0000-0000-0000-0000000000c9')
                     and not exists (select 1 from public.duplicate_reviews where business_id = '0f100000-0000-0000-0000-0000000000a2' or customer_id = '0f100000-0000-0000-0000-0000000000c9')
                     and exists (select 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1' and phone = '+15555550711'),
                     'another business''s customer with that number is never matched or touched');

-- 6. a Meta lead form typing Ana's phone, with consent
insert into got values ('m1', pg_temp.meta('91000001', 'Ivo Lake', '+15555550701', 'yes'));
update got set v = v || jsonb_build_object('lead', v ->> 'customer_id') where k = 'm1';
select pg_temp.check((select h from snap where id = '0f100000-0000-0000-0000-0000000000c1') = (select md5(c::text) from public.customers c where id = '0f100000-0000-0000-0000-0000000000c1')
                     and (select c.phone is null and c.notes like '%555%0701%' and c.metadata -> 'form_consent' ->> 'status' = 'pending' from public.customers c where c.id = pg_temp.lead_of('m1'))
                     and exists (select 1 from public.duplicate_reviews r where r.customer_id = '0f100000-0000-0000-0000-0000000000c1' and r.incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('m1')::text),
                     'a Meta lead with a customer''s phone: the customer untouched, a new lead under review with the consent as evidence');
select pg_temp.check((select v ->> 'called' from got where k = 'm1') = 'false'
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550701'))
                     and not exists (select 1 from public.contact_consents k where k.status = 'opted_in' and (k.phone_digits = public.zella_digits('+15555550701') or k.customer_id = pg_temp.lead_of('m1'))),
                     'and no call, callback or consent for it');
select pg_temp.check(exists (select 1 from public.staff_notifications n where n.business_id = '0f100000-0000-0000-0000-0000000000a1' and n.body like '%duplicate review%'),
                     'staff are told it is waiting in duplicate review');
-- a Meta lead that matches nobody: as before
insert into got values ('m2', pg_temp.meta('91000002', 'Jo Hill', '+15555550709', 'yes'));
select pg_temp.check((select v ->> 'called' from got where k = 'm2') = 'true'
                     and exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550709') and status = 'opted_in'),
                     'a Meta lead that matches nobody is called and its consent recorded, as before');

-- 7. staff confirm: the consent takes effect only then
--    merge (the lead is Ana): the email consent now counts for Ana; the sms one doesn't (Ana said STOP; opt-out wins)
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w1')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(exists (select 1 from public.contact_consents k where k.customer_id = '0f100000-0000-0000-0000-0000000000c1' and k.email_lower = 'zed@example.com'
                        and k.channel = 'email' and k.purpose = 'marketing' and k.status = 'opted_in' and k.source = 'web_form' and k.evidence ? 'confirmed_review')
                     and not pg_temp.can('0f100000-0000-0000-0000-0000000000c1', 'sms', 'marketing')
                     and not exists (select 1 from public.contact_consents k where k.customer_id = '0f100000-0000-0000-0000-0000000000c1' and k.channel = 'sms' and k.status = 'opted_in'),
                     'merging the lead into the customer applies its consent then, except where the customer opted out');
--    keep separate: the consent goes on the lead only, never on the shared number or email
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('m1')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) = 2 and bool_and(k.phone_digits is null and k.email_lower is null) from public.contact_consents k where k.customer_id = pg_temp.lead_of('m1'))
                     and (select c.metadata -> 'form_consent' ->> 'status' = 'applied' from public.customers c where c.id = pg_temp.lead_of('m1')),
                     'keeping it separate applies its consent to the lead alone, never to the number on file');
--    a staff member (who can't record an opt-in) keeps it separate: resolved, the consent stays pending
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w3')::text and customer_id = '0f100000-0000-0000-0000-0000000000c3'), 'keep_separate', '0f100000-0000-0000-0000-0000000000e3');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w3'))
                     and (select c.metadata -> 'form_consent' ->> 'status' = 'pending' from public.customers c where c.id = pg_temp.lead_of('w3')),
                     'kept separate by a staff member who can''t record an opt-in: the consent stays pending');
--    the owner resolves the other review: applied once
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w3')::text and customer_id = '0f100000-0000-0000-0000-0000000000c4'), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) = 1 from public.contact_consents where customer_id = pg_temp.lead_of('w3'))
                     and not exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550703')),
                     'resolved by the owner, its consent is applied once, to the lead only');
--    dismissed: nothing
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text), 'dismiss', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w2') or email_lower = 'ana@example.com'),
                     'a dismissed review applies nothing');
select 'ALL PASSED';
rollback;
