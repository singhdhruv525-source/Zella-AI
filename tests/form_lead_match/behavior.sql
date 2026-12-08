-- A website or Meta lead form whose typed phone or email is already on file never changes that customer (owner,
-- 6 Dec 2026; #678's pattern): a new lead with a duplicate review, the typed details only in its notes and the review,
-- no automatic call, text or callback, and the form's consent kept as evidence until staff confirm it. Run on an
-- ISOLATED database only, through tests/form_lead_match/run.sh. Made up people and numbers (+1555555xxxx); everything
-- is rolled back. One PASS line per check.
\set ON_ERROR_STOP on
begin;
-- the form leads' key secret (owner, D-249), a made-up value in this rolled-back transaction only (SEC-4)
select vault.create_secret('test-contact-hash-key', 'zella_contact_hash_key');
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0f100000-0000-0000-0000-0000000000a1', 'Form Lead A', 'UTC', true, 'active'),
  ('0f100000-0000-0000-0000-0000000000a2', 'Form Lead B', 'UTC', true, 'active');
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000000c1', '0f100000-0000-0000-0000-0000000000a1', 'Ana', 'Lee', '+15555550701', 'ana@example.com'),
  ('0f100000-0000-0000-0000-0000000000c3', '0f100000-0000-0000-0000-0000000000a1', 'Cy', 'Park', '+15555550703', null),
  ('0f100000-0000-0000-0000-0000000000c4', '0f100000-0000-0000-0000-0000000000a1', 'Dee', 'Park', '(555) 555-0703', null),
  ('0f100000-0000-0000-0000-0000000000c2', '0f100000-0000-0000-0000-0000000000a1', 'Bo', 'Grant', null, 'bo@example.com'),
  ('0f100000-0000-0000-0000-0000000000c9', '0f100000-0000-0000-0000-0000000000a2', 'Eve', 'Moss', '+15555550711', 'eve@example.com');
-- Ana came from a past campaign (so a "last touch" written onto her shows)
update public.customers set metadata = '{"attribution": {"first_touch": {"channel": "website", "utm_source": "old"}}}'::jsonb where id = '0f100000-0000-0000-0000-0000000000c1';
-- Ana said STOP to marketing texts before
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000c1', public.zella_digits('+15555550701'), 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '1 day');
insert into auth.users (id, email, email_confirmed_at) values ('0f100000-0000-0000-0000-0000000000e1', 'owner@formlead.test', now()),
  ('0f100000-0000-0000-0000-0000000000e3', 'staff@formlead.test', now()), ('0f100000-0000-0000-0000-0000000000e2', 'viewer@formlead.test', now());
insert into public.profiles (id) values ('0f100000-0000-0000-0000-0000000000e1'), ('0f100000-0000-0000-0000-0000000000e3'), ('0f100000-0000-0000-0000-0000000000e2') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000e1', 'owner', 'active'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000e3', 'staff', 'active'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000e2', 'viewer', 'active');
-- Bo asked not to be contacted at all
update public.customers set do_not_contact = true where id = '0f100000-0000-0000-0000-0000000000c2';
insert into public.website_forms (id, business_id, public_key) values ('0f100000-0000-0000-0000-0000000000f1', '0f100000-0000-0000-0000-0000000000a1', 'formleadtestkeyA');
insert into public.meta_connections (business_id, page_id, call_consent_confirmed) values ('0f100000-0000-0000-0000-0000000000a1', 'pg-formlead-a', false);

create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
-- a merge time on a consent row counts only when the merge ledger confirms it (sql/zella_merge_ledger.sql; #728's
-- ruling): a fixture that stands for a row a merge stamped writes that merge into the ledger (two placeholder records
-- of the business, merged at that time) and returns the marker the merge leaves (merged_at, merge_of). The marker is
-- held under a neutral key at insert and moved into place by pg_temp.restamp right after, with an update of the
-- evidence, the way the merge itself stamps rows: with #728 applied its consent write guard strips reserved keys from
-- every insert, and a merge never stamps a row by inserting it, so these fixtures hold the same markers either way
create function pg_temp.mark(p_business uuid, p_at timestamptz) returns jsonb language plpgsql as $$
declare d uuid := gen_random_uuid(); k uuid := gen_random_uuid();
begin
  insert into public.customers (id, business_id, first_name) values (d, p_business, 'Ledger fixture'), (k, p_business, 'Ledger fixture');
  insert into public.zella_customer_merges (business_id, dropped_id, kept_id, merged_at) values (p_business, d, k, p_at);
  return jsonb_build_object('zfx_marker', jsonb_build_object('merged_at', p_at, 'merge_of', d));
end $$;
create function pg_temp.restamp() returns integer language sql as $$
  with u as (update public.contact_consents set evidence = (evidence - 'zfx_marker') || (evidence -> 'zfx_marker')
              where evidence ? 'zfx_marker' returning 1)
  select count(*)::integer from u
$$;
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
create function pg_temp.try_resolve(p_review uuid, p_action text, p_user uuid) returns text language plpgsql as $$
begin
  perform pg_temp.resolve(p_review, p_action, p_user);
  return 'allowed';
exception when others then
  execute 'reset role';
  return sqlerrm;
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
select pg_temp.check(exists (select 1 from public.staff_notifications n where n.business_id = '0f100000-0000-0000-0000-0000000000a1' and n.body like '%match an existing customer. Please review before contacting them.'),
                     'staff are told it needs review');
-- a Meta lead that matches nobody: as before
insert into got values ('m2', pg_temp.meta('91000002', 'Jo Hill', '+15555550709', 'yes'));
select pg_temp.check((select v ->> 'called' from got where k = 'm2') = 'true'
                     and exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550709') and status = 'opted_in'),
                     'a Meta lead that matches nobody is called and its consent recorded, as before');

-- 6b. the same Meta event processed twice: one lead, one accepted submission, one duplicate (CodeAnt P2 on #726)
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000cd', '0f100000-0000-0000-0000-0000000000a1', 'Lu', 'Fenn', '+15555550751');
create temp table ev as select gen_random_uuid() id;
insert into public.meta_events (id, event_key, kind, page_id, business_id, payload)
select id, 'lead:91000003', 'lead', 'pg-formlead-a', '0f100000-0000-0000-0000-0000000000a1', '{"leadgen_id": "91000003", "form_id": "991"}' from ev;
create temp table evr as select n, public.zella_meta_capture_lead((select id from ev), jsonb_build_array(
    jsonb_build_object('name', 'full_name', 'values', jsonb_build_array('Kit Lane')), jsonb_build_object('name', 'phone_number', 'values', jsonb_build_array('+15555550751')),
    jsonb_build_object('name', 'consent_to_contact', 'values', jsonb_build_array('yes'))), 'Spring') r from generate_series(1, 1) n;
insert into evr select 2, public.zella_meta_capture_lead((select id from ev), jsonb_build_array(
    jsonb_build_object('name', 'full_name', 'values', jsonb_build_array('Kit Lane')), jsonb_build_object('name', 'phone_number', 'values', jsonb_build_array('+15555550751')),
    jsonb_build_object('name', 'consent_to_contact', 'values', jsonb_build_array('yes'))), 'Spring');
select pg_temp.check((select count(distinct r ->> 'customer_id') = 1 from evr)
                     and (select count(*) filter (where status = 'accepted') = 1 and count(*) filter (where status = 'duplicate') = 1
                            from public.lead_submissions where customer_id = (select (r ->> 'customer_id')::uuid from evr where n = 1))
                     and (select status = 'done' from public.meta_events where id = (select id from ev)),
                     'the same Meta event twice: one lead, one accepted submission, one duplicate, the event done');

-- 6c. archived customers are not matched (staff can't merge into them; CodeAnt P2 on #726). A number on an archived
--     customer only: the form works as for a new person. But if that archived record opted out or asked not to be
--     contacted, the form can't contact past it (NN-8): a held lead with no phone or email, no review, no contact
insert into public.customers (id, business_id, first_name, last_name, phone, status) values
  ('0f100000-0000-0000-0000-0000000000ca', '0f100000-0000-0000-0000-0000000000a1', 'Old', 'One', '+15555550741', 'archived'),
  ('0f100000-0000-0000-0000-0000000000cc', '0f100000-0000-0000-0000-0000000000a1', 'Old', 'Two', '+15555550742', 'archived');
-- the archived Old Two said don't call, recorded on its row only (no number on the consent)
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000cc', 'call', 'transactional', 'opted_out', 'staff', now() - interval '1 day');
insert into got values ('w7', pg_temp.web('w7', 'New Person', '+15555550741', null, false, 'callback_request'));
select pg_temp.check(not exists (select 1 from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000000ca')
                     and exists (select 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1' and phone = '+15555550741' and status = 'active')
                     and exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550741')),
                     'a number on an archived customer only: no review against it, the form works as for a new person');
create temp table arch_snap as select id, md5(c::text) h from public.customers c where id = '0f100000-0000-0000-0000-0000000000ca';
insert into got values ('m4', pg_temp.meta('91000041', 'Meta Person', '+15555550741', 'yes'));
select pg_temp.check((select h from arch_snap) = (select md5(c::text) from public.customers c where id = '0f100000-0000-0000-0000-0000000000ca')
                     and not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000ca')
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000ca')
                     and not exists (select 1 from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000000ca'),
                     'the archived customer stays exactly as it was after website and Meta forms with its number: no consent, callback or review on it');
-- 6d. an archived-only match on phone and email, on the website and Meta (CodeAnt P1 on #726): the "nothing current on
--     file" path always makes a new customer and never reuses, changes, opts in or calls the archived record
insert into public.customers (id, business_id, first_name, last_name, phone, email, status) values
  ('0f100000-0000-0000-0000-0000000000d1', '0f100000-0000-0000-0000-0000000000a1', 'Old', 'Three', '+15555550791', 'oldthree@example.com', 'archived');
create temp table arch_snap2 as select md5(c::text) h from public.customers c where id = '0f100000-0000-0000-0000-0000000000d1';
insert into got values ('w11', pg_temp.web('w11', 'New Three', '+15555550791', 'oldthree@example.com', true, 'callback_request'));
insert into got values ('m5', pg_temp.meta('91000051', 'Meta Three', '+15555550791', 'yes'));
select pg_temp.check((select h from arch_snap2) = (select md5(c::text) from public.customers c where id = '0f100000-0000-0000-0000-0000000000d1')
                     and not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000d1')
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000d1')
                     and not exists (select 1 from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000000d1')
                     and not exists (select 1 from public.lead_submissions where customer_id = '0f100000-0000-0000-0000-0000000000d1')
                     and exists (select 1 from public.lead_submissions s join public.customers c on c.id = s.customer_id
                                  where s.id = (select (v ->> 'submission_id')::uuid from got where k = 'w11') and c.status = 'active' and c.phone = '+15555550791'),
                     'an archived-only match on phone and email, website then Meta: a new customer, the archived record byte-identical with no consent, callback, review or submission on it');
insert into got values ('w8', pg_temp.web('w8', 'Someone Else', '+15555550742', null, true, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w8';
--    (D-254: the form uses marketing texts and the call; only the call is blocked, so it is not held. Nobody current
--    has the number, so the form works as before but skips the blocked call)
select pg_temp.check((select c.phone = '+15555550742' and c.status = 'active' and not (c.metadata ? 'form_lead') from public.customers c where c.id = pg_temp.lead_of('w8'))
                     and not exists (select 1 from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000000cc' or incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w8')::text)
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550742'))
                     and not exists (select 1 from public.contact_consents where status = 'opted_in' and channel = 'call' and (phone_digits = public.zella_digits('+15555550742') or customer_id = pg_temp.lead_of('w8')))
                     and exists (select 1 from public.contact_consents where status = 'opted_in' and channel = 'sms' and purpose = 'marketing' and customer_id = pg_temp.lead_of('w8'))
                     and not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000cc' and status = 'opted_in')
                     and public.zella_form_detail_blocked('0f100000-0000-0000-0000-0000000000a1', 'call', 'transactional', public.zella_digits('+15555550742'), null)
                     -- the owner's words (D-255), appended as its own sentence to the enquiry's summary
                     and exists (select 1 from public.staff_notifications n where n.entity_id = pg_temp.lead_of('w8')
                                   and n.body = 'Asked for a call back: Hello, please get in touch. This customer previously asked not to be called, so we have not called them.'),
                     'a number whose archived record said don''t call, a form for marketing texts and a call (D-254, partial): a new customer, its marketing texts opt-in, no callback and no call opt-in, staff told in the owner''s words (D-255); the archived record untouched');

--     a STOP on a number alone (no customer ever had it): the form can't record a newer opt-in past it either
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550761'), 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '1 day');
insert into got values ('w9', pg_temp.web('w9', 'Any Body', '+15555550761', null, true, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w9';
--    (D-254: the form uses marketing texts and the call; only the texts are blocked, so it is not held. Nobody current
--    has the number, so the form works as before but skips the blocked texts opt-in; the STOP stays the latest)
select pg_temp.check((select c.phone = '+15555550761' and not (c.metadata ? 'form_lead') from public.customers c where c.id = pg_temp.lead_of('w9'))
                     and not exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550761') and status = 'opted_in' and channel = 'sms')
                     and public.zella_form_detail_blocked('0f100000-0000-0000-0000-0000000000a1', 'sms', 'marketing', public.zella_digits('+15555550761'), null)
                     and not public.zella_can_contact('0f100000-0000-0000-0000-0000000000a1', pg_temp.lead_of('w9'), 'sms', 'marketing')
                     and exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550761') and customer_id = pg_temp.lead_of('w9')),
                     'a STOP on a number no customer ever had, a form for marketing texts and a call (D-254, partial): no texts opt-in after the STOP, which stays the latest; the call goes ahead');

-- D-254 (owner, 7 Dec 2026; CodeAnt P2 on #726): whether a form lead is held is decided from the typed details, whether
-- or not a current customer matches, with the one consent rule (zella_form_detail_blocked per channel and purpose).
-- Held when the typed details are blocked on EVERY channel the form would use (its consent channels, plus calls when
-- it would make a callback), or anyone matching has do-not-contact. A partial opt-out keeps the review path (D-243's
-- per-channel skip at confirmation, the call gate's blocks); with no current match, the form works as before but skips
-- each blocked channel's opt-in, and the callback when calls are blocked. A form that would use no channel is held only
-- by do-not-contact
insert into public.website_forms (business_id, public_key) values ('0f100000-0000-0000-0000-0000000000a1', 'formleadtestkeyD');
create function pg_temp.webd(p_k text, p_name text, p_phone text, p_email text, p_marketing boolean, p_kind text) returns jsonb language sql as $$
  select public.zella_capture_web_lead('formleadtestkeyD', p_kind, p_name, p_phone, p_email, 'Hello', '{}'::jsonb, p_marketing, null, 'ip-' || p_k, null, 'website');
$$;
create function pg_temp.sub_lead(p_k text) returns uuid language sql as $$
  select s.customer_id from public.lead_submissions s where s.id = (select (v ->> 'submission_id')::uuid from got where k = p_k);
$$;
insert into public.customers (id, business_id, first_name, last_name, phone, email, do_not_call) values
  ('0f100000-0000-0000-0000-000000000541', '0f100000-0000-0000-0000-0000000000a1', 'Hank', 'Call', '+15555550601', null, true),
  ('0f100000-0000-0000-0000-000000000542', '0f100000-0000-0000-0000-0000000000a1', 'Hope', 'Text', '+15555550602', null, false),
  ('0f100000-0000-0000-0000-000000000543', '0f100000-0000-0000-0000-0000000000a1', 'Eli', 'Mail', null, 'eli@d254.example', false),
  ('0f100000-0000-0000-0000-000000000544', '0f100000-0000-0000-0000-0000000000a1', 'Ada', 'Both', '+15555550605', null, false),
  ('0f100000-0000-0000-0000-000000000545', '0f100000-0000-0000-0000-0000000000a1', 'Dot', 'None', null, 'dot@d254.example', false);
update public.customers set do_not_contact = true where id = '0f100000-0000-0000-0000-000000000545';   -- Dot asked not to be contacted
insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at) values
  -- Hope texted STOP to marketing texts
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-000000000542', public.zella_digits('+15555550602'), null, 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '1 day'),
  -- Ada texted STOP to marketing texts and asked not to be called
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-000000000544', public.zella_digits('+15555550605'), null, 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '1 day'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-000000000544', public.zella_digits('+15555550605'), null, 'call', 'transactional', 'opted_out', 'staff', now() - interval '1 day'),
  -- Eli unsubscribed from marketing email
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-000000000543', null, 'eli@d254.example', 'email', 'marketing', 'opted_out', 'email_link', now() - interval '1 day'),
  -- a number no customer has: a texts STOP (every purpose) and a don't-call; a Meta form on it uses calls and texts only
  ('0f100000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550604'), null, 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword', now() - interval '1 day'),
  ('0f100000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550604'), null, 'call', 'transactional', 'opted_out', 'staff', now() - interval '1 day'),
  -- an address no customer has, unsubscribed from marketing email
  ('0f100000-0000-0000-0000-0000000000a1', null, null, 'noone@d254.example', 'email', 'marketing', 'opted_out', 'email_link', now() - interval '1 day');
create function pg_temp.d254_held(p_lead uuid, p_cust uuid) returns boolean language sql as $$
  select c.metadata -> 'form_lead' ->> 'held' = 'true' and c.phone is null and c.email is null and not (c.metadata ? 'form_consent')
         and not (c.metadata -> 'form_lead' ? 'callback') and c.notes not like '%555%'
         and not exists (select 1 from public.duplicate_reviews r where r.incoming ->> 'duplicate_customer_id' = p_lead::text)
         and exists (select 1 from public.crm_tasks t where t.customer_id = p_lead and t.kind = 'follow_up' and t.status = 'open' and t.title like 'Review before contacting:%')
         and (p_cust is null or not exists (select 1 from public.contact_consents k where k.customer_id = p_cust and k.status = 'opted_in'))
    from public.customers c where c.id = p_lead;
$$;
-- hc1: a current customer who said don't call, and a form that asks only for a call back: every channel blocked, held
insert into got values ('hc1', pg_temp.webd('hc1', 'Hank Two', '+15555550601', null, false, 'callback_request'));
select pg_temp.check(pg_temp.d254_held(pg_temp.sub_lead('hc1'), '0f100000-0000-0000-0000-000000000541')
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550601')),
                     'D-254 hc1: a matching customer said don''t call and the form asks only for a call back: held, no review, consent or callback');
-- a current customer with do-not-contact, and a form that would use no channel (an email-only contact form, no
-- marketing): held by do-not-contact alone
insert into got values ('hd', pg_temp.webd('hd', 'Dot Two', null, 'dot@d254.example', false, 'contact_form'));
select pg_temp.check(pg_temp.d254_held(pg_temp.sub_lead('hd'), '0f100000-0000-0000-0000-000000000545'),
                     'D-254: a matching customer with do-not-contact holds the form, even one that would use no channel');
-- a form that would use no channel is never held on that ground: Eli's address (marketing email unsubscribed), an
-- email-only contact form with no marketing tick: the review path
insert into got values ('he', pg_temp.webd('he', 'Eli Three', null, 'eli@d254.example', false, 'quote_request'));
select pg_temp.check((select c.metadata -> 'form_lead' ->> 'held' = 'false' from public.customers c where c.id = pg_temp.sub_lead('he'))
                     and exists (select 1 from public.duplicate_reviews r where r.customer_id = '0f100000-0000-0000-0000-000000000543' and r.incoming ->> 'duplicate_customer_id' = pg_temp.sub_lead('he')::text),
                     'D-254: a form that would use no channel is not held by an opt-out: a review lead');
-- and with no current match, it works as before: a new customer with the address, no consent, staff told
insert into got values ('hen', pg_temp.webd('hen', 'No One', null, 'noone@d254.example', false, 'contact_form'));
select pg_temp.check((select c.email = 'noone@d254.example' and not (c.metadata ? 'form_lead') from public.customers c where c.id = pg_temp.sub_lead('hen'))
                     and not exists (select 1 from public.contact_consents where email_lower = 'noone@d254.example' and status = 'opted_in')
                     and exists (select 1 from public.staff_notifications n where n.entity_id = pg_temp.sub_lead('hen')),
                     'D-254: a form that would use no channel, nobody current on file, an opted-out address: as before, a new customer, no opt-in, staff told');
-- every channel blocked: a website contact form with a phone and the marketing box ticked (marketing texts and the
-- call), Ada's number has a texts STOP and a don't-call: held
insert into got values ('hall', pg_temp.webd('hall', 'Ada Two', '+15555550605', null, true, 'contact_form'));
select pg_temp.check(pg_temp.d254_held(pg_temp.sub_lead('hall'), '0f100000-0000-0000-0000-000000000544')
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550605')),
                     'D-254: a contact form asking for marketing texts and making a call, on a number with a texts STOP and a don''t-call: held');
-- and on Meta, nobody current on file: a number with a texts STOP and a don't-call, a form using calls and texts: held
insert into got values ('mh', pg_temp.meta('91000254', 'Meta Held', '+15555550604', 'yes'));
select pg_temp.check(pg_temp.d254_held((select (v ->> 'customer_id')::uuid from got where k = 'mh'), null)
                     and (select v ->> 'called' = 'false' from got where k = 'mh')
                     and not exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550604') and status = 'opted_in'),
                     'D-254: a Meta form whose every channel is blocked, nobody current on file: held, not called, no opt-in');
-- and on Meta, nobody current on file, a number with only a don't-call: the texts are not blocked, so not held; the
-- form works as before minus the call, and staff are told in the owner's words (D-255), the same sentence as the website
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550606'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '1 day');
insert into got values ('mnc', pg_temp.meta('91000255', 'Meta No Call', '+15555550606', 'yes'));
select pg_temp.check((select c.phone = '+15555550606' and not (c.metadata ? 'form_lead') from public.customers c where c.id = (select (v ->> 'customer_id')::uuid from got where k = 'mnc'))
                     and (select v ->> 'called' = 'false' from got where k = 'mnc')
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550606'))
                     and not exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550606') and channel = 'call' and status = 'opted_in')
                     and exists (select 1 from public.contact_consents where customer_id = (select (v ->> 'customer_id')::uuid from got where k = 'mnc') and channel = 'sms' and status = 'opted_in')
                     and (select count(*) from public.staff_notifications n join public.lead_submissions s on s.customer_id = n.entity_id
                           where n.entity_id = (select (v ->> 'customer_id')::uuid from got where k = 'mnc')
                             and s.summary !~ '[.!?]$' and n.body = s.summary || '. This customer previously asked not to be called, so we have not called them.') = 1,
                     'D-255: a Meta form on a number with only a don''t-call, nobody current on file: not held, its texts opt-in, no call or call opt-in, staff told in the owner''s words');
-- one sentence for both forms (ARC-7, BRD-4): the old wording is gone, and the sentence follows a summary that already
-- ends a sentence without a second full stop
select pg_temp.check(not exists (select 1 from public.staff_notifications where body like '%(not called: asked not to be called)%')
                     and public.zella_form_not_called_note('Quote request: Can you call me?') = 'Quote request: Can you call me? This customer previously asked not to be called, so we have not called them.'
                     and public.zella_form_not_called_note('Quote request: Please call.') = 'Quote request: Please call. This customer previously asked not to be called, so we have not called them.'
                     and public.zella_form_not_called_note('Facebook lead (Spring)') = 'Facebook lead (Spring). This customer previously asked not to be called, so we have not called them.',
                     'D-255: one staff sentence for a skipped callback, its own sentence after the summary; the old wording is gone');
-- hc2: a texts STOP, a contact form asking for marketing texts that also makes a call: partial, so the review path;
-- at confirmation the texts are skipped (D-243) and the call gate checks the call
insert into got values ('hc2', pg_temp.webd('hc2', 'Hope Two', '+15555550602', null, true, 'contact_form'));
select pg_temp.check((select c.metadata -> 'form_lead' ->> 'held' = 'false' and c.metadata -> 'form_consent' ->> 'status' = 'pending'
                             and c.metadata -> 'form_lead' ? 'callback' from public.customers c where c.id = pg_temp.sub_lead('hc2'))
                     and exists (select 1 from public.duplicate_reviews r where r.customer_id = '0f100000-0000-0000-0000-000000000542' and r.incoming ->> 'duplicate_customer_id' = pg_temp.sub_lead('hc2')::text),
                     'D-254 hc2: a texts STOP and a form that also makes a call: partial, a review lead with its consent and call pending');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.sub_lead('hc2')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-000000000542' and status = 'opted_in')
                     and not pg_temp.can('0f100000-0000-0000-0000-000000000542', 'sms', 'marketing')
                     and exists (select 1 from public.audit_logs a where a.action = 'consent.form_confirmed' and a.entity_id = '0f100000-0000-0000-0000-000000000542'
                                   and a.new_data -> 'skipped' @> '[{"channel": "sms", "purpose": "marketing"}]')
                     and exists (select 1 from public.crm_tasks t where t.customer_id = '0f100000-0000-0000-0000-000000000542' and t.status = 'open')
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550602')),
                     'D-254 hc2: merged, the marketing texts are skipped (the STOP stays latest) and the call gate passes the call to staff');
-- w1 (Ana, a marketing-text STOP, a form asking for more) keeps the review path, unchanged
select pg_temp.check((select c.metadata -> 'form_lead' ->> 'held' = 'false' from public.customers c where c.id = pg_temp.lead_of('w1')),
                     'D-254 w1: a partial opt-out on a matching customer keeps the review path');

-- 7. staff confirm: the consent takes effect only then
--    merge (the lead is Ana): the email consent now counts for Ana; the sms one doesn't (Ana said STOP; opt-out wins)
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w1')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(exists (select 1 from public.contact_consents k where k.customer_id = '0f100000-0000-0000-0000-0000000000c1' and k.email_lower = 'zed@example.com'
                        and k.channel = 'email' and k.purpose = 'marketing' and k.status = 'opted_in' and k.source = 'web_form' and k.evidence ? 'confirmed_review')
                     and not pg_temp.can('0f100000-0000-0000-0000-0000000000c1', 'sms', 'marketing')
                     and not exists (select 1 from public.contact_consents k where k.customer_id = '0f100000-0000-0000-0000-0000000000c1' and k.channel = 'sms' and k.status = 'opted_in'),
                     'merging the lead into the customer applies its consent then, except where the customer opted out');
select pg_temp.check(not exists (select 1 from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a1' and kind = 'duplicate_review' and status = 'open' and title = 'Possible duplicate: Zed Fox')
                     and exists (select 1 from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a1' and kind = 'duplicate_review' and title = 'Possible duplicate: Zed Fox'),
                     'merging closes the review''s task (with or without #678)');
-- after staff resolved its review, the same details again within 10 minutes reuse that lead (CodeAnt P2 on #726)
insert into got values ('w1c', pg_temp.web('w1c', 'Zed Fox', '+15555550701', 'zed@example.com', true));
select pg_temp.check((select v ->> 'ok' = 'true' and not v ? 'submission_id' from got where k = 'w1c')
                     and exists (select 1 from public.lead_submissions where status = 'duplicate' and customer_id = '0f100000-0000-0000-0000-0000000000c1')
                     and (select count(*) = 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1' and notes like '%Phone provided: +15555550701. Email provided: zed@example.com.%'),
                     'after the review is resolved (merged), the same details within 10 minutes are a duplicate of the customer it became, no second lead');
select pg_temp.check(not exists (select 1 from public.followup_tasks where customer_id in ('0f100000-0000-0000-0000-0000000000c1', pg_temp.lead_of('w1')) and id not in (select id from ft0)),
                     'merged within minutes, nothing queued for the lead (it had no phone or email) reaches the customer');
--    keep separate: the consent goes on the lead only, never on the shared number or email
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('m1')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) = 2 and bool_and(k.phone_digits is null and k.email_lower is null) from public.contact_consents k where k.customer_id = pg_temp.lead_of('m1'))
                     and (select c.metadata -> 'form_consent' ->> 'status' = 'applied' from public.customers c where c.id = pg_temp.lead_of('m1')),
                     'keeping it separate applies its consent to the lead alone, never to the number on file');
select pg_temp.check(not exists (select 1 from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a1' and kind = 'duplicate_review' and status = 'open' and title = 'Possible duplicate: Ivo Lake')
                     and exists (select 1 from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a1' and kind = 'duplicate_review' and title = 'Possible duplicate: Ivo Lake'),
                     'keeping it separate closes the review''s task');
-- a Meta event retried after its review was resolved: the same lead, a duplicate
insert into got values ('m1b', pg_temp.meta('91000011', 'Ivo Lake', '+15555550701', 'yes'));
select pg_temp.check((select v ->> 'result' = 'duplicate' and v ->> 'customer_id' = pg_temp.lead_of('m1')::text from got where k = 'm1b'),
                     'a Meta lead retried after its review was resolved reuses the lead (a duplicate)');
--    a lead with several candidates: its consent waits until every review is resolved, then follows the final outcome
--    (CodeAnt P2 on #726). The owner keeps it separate from one; nothing yet
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w3')::text and customer_id = '0f100000-0000-0000-0000-0000000000c4'), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w3'))
                     and (select c.metadata -> 'form_consent' ->> 'status' = 'pending' from public.customers c where c.id = pg_temp.lead_of('w3')),
                     'with another review of the lead still open, nothing is applied yet');
--    a staff member resolves the last one (keeps it separate): recorded under the business's authority, with who
--    confirmed it (owner, D-243), once, to the lead only
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w3')::text and customer_id = '0f100000-0000-0000-0000-0000000000c3'), 'keep_separate', '0f100000-0000-0000-0000-0000000000e3');
select pg_temp.check((select count(*) = 1 and bool_and(k.recorded_by = '0f100000-0000-0000-0000-0000000000e3' and k.phone_digits is null) from public.contact_consents k where k.customer_id = pg_temp.lead_of('w3'))
                     and not exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550703'))
                     and exists (select 1 from public.audit_logs a where a.business_id = '0f100000-0000-0000-0000-0000000000a1' and a.action = 'consent.form_confirmed'
                                   and a.user_id = '0f100000-0000-0000-0000-0000000000e3' and a.new_data ->> 'lead' = pg_temp.lead_of('w3')::text),
                     'the last review resolved by a staff member applies the opt-in once, to the lead only, audited with who confirmed it');
--    two candidates, kept separate from one, then merged with the other: the consent lands on the merged customer, once
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000ce', '0f100000-0000-0000-0000-0000000000a1', 'Gil', 'Shaw', '+15555550781'),
  ('0f100000-0000-0000-0000-0000000000cf', '0f100000-0000-0000-0000-0000000000a1', 'Hal', 'Shaw', '+15555550781');
insert into got values ('w10', pg_temp.web('w10', 'Hal Shaw', '+15555550781', null, true));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w10';
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w10')::text and customer_id = '0f100000-0000-0000-0000-0000000000ce'), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w10')::text and customer_id = '0f100000-0000-0000-0000-0000000000cf'), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) = 1 and bool_and(k.customer_id = '0f100000-0000-0000-0000-0000000000cf' and k.phone_digits = public.zella_digits('+15555550781'))
                        from public.contact_consents k where k.status = 'opted_in' and k.channel = 'sms'
                         and (k.customer_id in ('0f100000-0000-0000-0000-0000000000ce', '0f100000-0000-0000-0000-0000000000cf', pg_temp.lead_of('w10')) or k.phone_digits = public.zella_digits('+15555550781'))),
                     'kept separate from one candidate, then merged with the other: the consent lands on the merged customer, exactly once');
--    a viewer can't resolve the review, so nothing is recorded
select pg_temp.check(pg_temp.try_resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e2') = 'NOT_ALLOWED'
                     and not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w2'))
                     and (select status = 'open' from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text),
                     'a viewer can''t resolve the review, so nothing is recorded');
--    the trigger's own check: a form lead's review resolved by a viewer by any other path is refused (CodeAnt P2 on
--    #726), so it holds without sql/zella_viewer_read_only.sql
create function pg_temp.viewer_update() returns text language plpgsql as $$
begin
  update public.duplicate_reviews set status = 'kept_separate', resolved_by = '0f100000-0000-0000-0000-0000000000e2', resolved_at = now()
   where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text;
  return 'allowed';
exception when others then return sqlerrm;
end $$;
select pg_temp.check(pg_temp.viewer_update() = 'NOT_ALLOWED'
                     and (select bool_and(status = 'open') from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text)
                     and not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w2')),
                     'a form lead''s review resolved by a viewer by any path is refused (NOT_ALLOWED): still open, nothing recorded');
--    resolution goes only through zella_resolve_duplicate, by an active member of the business (CodeAnt P2 on #726):
--    someone who is not a member is refused there, a Zella Voice admin with the support permission included, and nothing
--    changes. A support resolution path would be a new capability (TEN-6; a possible follow-up for the owner), so the
--    confirm trigger has no admin branch
insert into auth.users (id, email, email_confirmed_at) values ('0f100000-0000-0000-0000-0000000000e9', 'admin@formlead.test', now()),
  ('0f100000-0000-0000-0000-0000000000eb', 'stranger@formlead.test', now());
insert into auth.identities (user_id, provider, email, identity_data) values
  ('0f100000-0000-0000-0000-0000000000e9', 'email', 'admin@formlead.test', '{"email": "admin@formlead.test", "email_verified": true}');
insert into public.platform_admins (user_id, role, is_active) values ('0f100000-0000-0000-0000-0000000000e9', 'zella_owner', true);
select pg_temp.check(pg_temp.try_resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e9') = 'NOT_ALLOWED'
                     and pg_temp.try_resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000eb') = 'NOT_ALLOWED'
                     and (select bool_and(status = 'open') from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text)
                     and not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w2'))
                     and not exists (select 1 from public.audit_logs a where a.business_id = '0f100000-0000-0000-0000-0000000000a1' and a.action = 'review.resolved_by_admin'),
                     'someone who is not a member, a Zella Voice support admin included, can''t resolve a form lead''s review (NOT_ALLOWED): still open, nothing recorded');
select pg_temp.check(position('zella_admin_can' in pg_get_functiondef('public.zella_form_consent_confirm_trg()'::regprocedure)) = 0
                     and position('resolved_by_admin' in pg_get_functiondef('public.zella_form_consent_confirm_trg()'::regprocedure)) = 0,
                     'the confirm trigger has no support admin branch (no supported resolver reaches one)');
--    another business's lead named in a review records nothing
insert into public.customers (id, business_id, first_name, metadata) values ('0f100000-0000-0000-0000-0000000000cb', '0f100000-0000-0000-0000-0000000000a2', 'Other lead',
  '{"form_lead": {}, "form_consent": {"status": "pending", "channels": [{"channel": "email", "purpose": "marketing"}], "email": "eve@example.com", "evidence": {}}}');
insert into public.duplicate_reviews (id, business_id, customer_id, incoming) values ('0f100000-0000-0000-0000-0000000000d9', '0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000c1',
  '{"duplicate_customer_id": "0f100000-0000-0000-0000-0000000000cb"}');
update public.duplicate_reviews set status = 'kept_separate', resolved_by = '0f100000-0000-0000-0000-0000000000e1', resolved_at = now() where id = '0f100000-0000-0000-0000-0000000000d9';
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000cb' or email_lower = 'eve@example.com')
                     and (select metadata -> 'form_consent' ->> 'status' = 'pending' from public.customers where id = '0f100000-0000-0000-0000-0000000000cb'),
                     'a review naming another business''s lead records nothing for it');
--    do-not-contact still wins: Bo's email typed with marketing consent, merged: nothing recorded, the audit says why.
--    (D-254: a form matching someone with do-not-contact is held, so Bo asks not to be contacted after the lead is made
--    and before staff merge it: the confirmation's own check)
update public.customers set do_not_contact = false where id = '0f100000-0000-0000-0000-0000000000c2';
insert into got values ('w6', pg_temp.web('w6', 'Bea Grant', null, 'bo@example.com', true));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w6';
update public.customers set do_not_contact = true where id = '0f100000-0000-0000-0000-0000000000c2';
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w6')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000c2' and status = 'opted_in')
                     and exists (select 1 from public.audit_logs a where a.action = 'consent.form_confirmed' and a.entity_id = '0f100000-0000-0000-0000-0000000000c2'
                                   and a.new_data -> 'skipped' @> '[{"reason": "do_not_contact"}]' and a.user_id = '0f100000-0000-0000-0000-0000000000e1'),
                     'do-not-contact still wins: merged, nothing is recorded and the audit says why');
select pg_temp.check(not exists (select 1 from public.audit_logs a where a.action = 'consent.form_confirmed'
                                   and (a.new_data::text like '%55555507%' or a.new_data::text like '%@example.com%')),
                     'the audit records name the confirmer, review and decision, never the typed phone or email');
--    dismissed: nothing
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w2')::text), 'dismiss', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w2') or email_lower = 'ana@example.com'),
                     'a dismissed review applies nothing');
select pg_temp.check(not exists (select 1 from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a1' and kind = 'duplicate_review' and status = 'open' and title = 'Possible duplicate: Ann Other')
                     and exists (select 1 from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a1' and kind = 'duplicate_review' and title = 'Possible duplicate: Ann Other'),
                     'dismissing closes the review''s task');
-- 8. D-244 (amended): after a confirmed merge, the system callback the form would have made, only when the owner is the
--    business's only active member, and only if every contact rule allows it; otherwise staff call
select pg_temp.check(not exists (select 1 from public.callbacks where business_id = '0f100000-0000-0000-0000-0000000000a1'
                                   and customer_id in ('0f100000-0000-0000-0000-0000000000c1', '0f100000-0000-0000-0000-0000000000c2', pg_temp.lead_of('w3'), pg_temp.lead_of('m1'))),
                     'a business with staff: no automatic callback after the review, staff call');
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0f100000-0000-0000-0000-0000000000a3', 'Owner Only', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('0f100000-0000-0000-0000-0000000000e4', 'solo@formlead.test', now());
insert into public.profiles (id) values ('0f100000-0000-0000-0000-0000000000e4') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values ('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000000e4', 'owner', 'active');
insert into public.customers (id, business_id, first_name, last_name, phone, do_not_call) values
  ('0f100000-0000-0000-0000-0000000000c5', '0f100000-0000-0000-0000-0000000000a3', 'Pia', 'Ray', '+15555550721', false),
  ('0f100000-0000-0000-0000-0000000000c6', '0f100000-0000-0000-0000-0000000000a3', 'Quin', 'Ray', '+15555550722', true);
insert into public.website_forms (business_id, public_key) values ('0f100000-0000-0000-0000-0000000000a3', 'formleadtestkeyO');
create function pg_temp.webo(p_k text, p_name text, p_phone text) returns jsonb language sql as $$
  select public.zella_capture_web_lead('formleadtestkeyO', 'callback_request', p_name, p_phone, null, 'Please call', '{}'::jsonb, false, null, 'ip-' || p_k, null, 'website');
$$;
create function pg_temp.resolve_o(p_lead uuid, p_action text) returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0f100000-0000-0000-0000-0000000000e4', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  perform public.zella_resolve_duplicate((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = p_lead::text), p_action);
  execute 'reset role';
  return 'ok';
exception when others then
  execute 'reset role';
  return sqlerrm;
end $$;
insert into got values ('o1', pg_temp.webo('o1', 'Pia Ray', '+15555550721'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o1';
select pg_temp.check(not exists (select 1 from public.callbacks where business_id = '0f100000-0000-0000-0000-0000000000a3'),
                     'owner-only business: no callback before the review is confirmed');
select pg_temp.resolve_o(pg_temp.lead_of('o1'), 'merge');
select pg_temp.check((select count(*) = 1 and bool_and(c.customer_id = '0f100000-0000-0000-0000-0000000000c5' and c.created_by = 'system' and c.reason = 'requested')
                        from public.callbacks c where c.business_id = '0f100000-0000-0000-0000-0000000000a3'),
                     'owner-only business: confirming the merge makes the callback the form would have made, for the confirmed customer');
select pg_temp.check(pg_temp.resolve_o(pg_temp.lead_of('o1'), 'merge') <> 'ok'
                     and (select count(*) = 1 from public.callbacks c where c.business_id = '0f100000-0000-0000-0000-0000000000a3'),
                     'resolving again makes no second callback');
insert into got values ('o2', pg_temp.webo('o2', 'Quin Ray', '+15555550722'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o2';
select pg_temp.resolve_o(pg_temp.lead_of('o2'), 'merge');
select pg_temp.check(not exists (select 1 from public.callbacks c where c.business_id = '0f100000-0000-0000-0000-0000000000a3' and c.customer_id = '0f100000-0000-0000-0000-0000000000c6'),
                     'owner-only business, a customer who said don''t call: no callback');
select pg_temp.check(not exists (select 1 from public.callbacks where business_id = '0f100000-0000-0000-0000-0000000000a2')
                     and (select h from snap where id = '0f100000-0000-0000-0000-0000000000c9') = (select md5(c::text) from public.customers c where id = '0f100000-0000-0000-0000-0000000000c9'),
                     'another business is untouched');
-- a detail blocked anywhere in the business is never opted in or called, even when the other detail matches a current
-- customer and the review is merged (CodeAnt P1 on #726): a current customer's email with a phone whose archived
-- customer said don't call; and the reverse, a current customer's phone with an email whose archived customer opted out
insert into public.customers (id, business_id, first_name, last_name, phone, email, status, do_not_call, do_not_sms) values
  ('0f100000-0000-0000-0000-0000000000e5', '0f100000-0000-0000-0000-0000000000a3', 'Cur', 'Rent', null, 'cur@o.example', 'active', false, false),
  ('0f100000-0000-0000-0000-0000000000e6', '0f100000-0000-0000-0000-0000000000a3', 'Arc', 'Hived', '+15555550771', null, 'archived', true, true),
  ('0f100000-0000-0000-0000-0000000000e7', '0f100000-0000-0000-0000-0000000000a3', 'Pho', 'Ne', '+15555550772', null, 'active', false, false),
  ('0f100000-0000-0000-0000-0000000000e8', '0f100000-0000-0000-0000-0000000000a3', 'Arc', 'Mail', null, 'arcmail@o.example', 'archived', false, false);
insert into public.contact_consents (business_id, customer_id, email_lower, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000000e8', 'arcmail@o.example', 'email', 'marketing', 'opted_out', 'email_link', now() - interval '1 day');
create function pg_temp.webo2(p_k text, p_name text, p_phone text, p_email text) returns jsonb language sql as $$
  select public.zella_capture_web_lead('formleadtestkeyO', 'callback_request', p_name, p_phone, p_email, 'Please call', '{}'::jsonb, true, null, 'ip-' || p_k, null, 'website');
$$;
insert into got values ('o5', pg_temp.webo2('o5', 'Cur Rent', '+15555550771', 'cur@o.example'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o5';
select pg_temp.resolve_o(pg_temp.lead_of('o5'), 'merge');
select pg_temp.check(not exists (select 1 from public.contact_consents where phone_digits = public.zella_digits('+15555550771') and status = 'opted_in')
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) = public.zella_digits('+15555550771'))
                     and exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000e5' and email_lower = 'cur@o.example' and status = 'opted_in'),
                     'a current customer''s email with a phone whose archived customer said don''t call: merged, no opt-in and no callback for that phone (the email''s opt-in is kept)');
insert into got values ('o6', pg_temp.webo2('o6', 'Pho Ne', '+15555550772', 'arcmail@o.example'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o6';
select pg_temp.resolve_o(pg_temp.lead_of('o6'), 'merge');
select pg_temp.check(not exists (select 1 from public.contact_consents where email_lower = 'arcmail@o.example' and status = 'opted_in'),
                     'a current customer''s phone with an email whose archived customer opted out: merged, no opt-in for that email');
-- the phone matches customer A, the email matches customer B who said don't call, and staff merge the lead into A: the
-- call the form asked for is checked against both typed details, so B's do-not-call blocks it (CodeAnt P1 on #726). A
-- website lead with no form consent, and a Meta lead
insert into public.customers (id, business_id, first_name, last_name, phone, email, do_not_call) values
  ('0f100000-0000-0000-0000-0000000002b1', '0f100000-0000-0000-0000-0000000000a3', 'Abe', 'Phone', '+15555550883', null, false),
  ('0f100000-0000-0000-0000-0000000002b2', '0f100000-0000-0000-0000-0000000000a3', 'Bea', 'Mail', null, 'bea@o.example', true),
  ('0f100000-0000-0000-0000-0000000002b3', '0f100000-0000-0000-0000-0000000000a3', 'Abi', 'Phone', '+15555550884', null, false),
  ('0f100000-0000-0000-0000-0000000002b4', '0f100000-0000-0000-0000-0000000000a3', 'Ben', 'Mail', null, 'ben@o.example', true);
insert into public.meta_connections (business_id, page_id, call_consent_confirmed) values ('0f100000-0000-0000-0000-0000000000a3', 'pg-formlead-o', false);
create function pg_temp.resolve_into(p_lead uuid, p_keep uuid) returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0f100000-0000-0000-0000-0000000000e4', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  perform public.zella_resolve_duplicate((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = p_lead::text and customer_id = p_keep), 'merge');
  execute 'reset role';
  return 'ok';
exception when others then
  execute 'reset role';
  return sqlerrm;
end $$;
create function pg_temp.meta_o(p_k text, p_name text, p_phone text, p_email text) returns jsonb language plpgsql as $$
declare v uuid;
begin
  insert into public.meta_events (event_key, kind, page_id, business_id, payload)
  values ('lead:' || p_k, 'lead', 'pg-formlead-o', '0f100000-0000-0000-0000-0000000000a3', jsonb_build_object('leadgen_id', p_k, 'form_id', '992'))
  returning id into v;
  return public.zella_meta_capture_lead(v, jsonb_build_array(jsonb_build_object('name', 'full_name', 'values', jsonb_build_array(p_name)),
           jsonb_build_object('name', 'phone_number', 'values', jsonb_build_array(p_phone)),
           jsonb_build_object('name', 'email', 'values', jsonb_build_array(p_email)),
           jsonb_build_object('name', 'consent_to_contact', 'values', jsonb_build_array('yes'))), 'Spring');
end $$;
-- (D-254: a form whose only channel is the call, blocked by B, is held, so this one also asks for marketing texts and
-- email, which nothing blocks: partial, the review path, and the call gate at confirmation)
insert into got values ('ab1', public.zella_capture_web_lead('formleadtestkeyO', 'callback_request', 'Abe Phone', '+15555550883', 'bea@o.example', 'Please call',
                                                              '{}'::jsonb, true, null, 'ip-ab1', null, 'website'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'ab1';
insert into got values ('ab1r', to_jsonb(pg_temp.resolve_into(pg_temp.lead_of('ab1'), '0f100000-0000-0000-0000-0000000002b1')));
select pg_temp.check((select l.metadata -> 'form_consent' ->> 'status' = 'applied' and l.metadata -> 'form_lead' -> 'callback' is not null from public.customers l where l.id = pg_temp.lead_of('ab1'))
                     and (select v #>> '{}' from got where k = 'ab1r') = 'ok'
                     and (select metadata ->> 'merged_into' from public.customers where id = pg_temp.lead_of('ab1')) = '0f100000-0000-0000-0000-0000000002b1',
                     'a website lead with A''s phone and B''s email, with marketing consent, merged into A');
select pg_temp.check(not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000002b1'
                                    or public.zella_digits(contact_number) = public.zella_digits('+15555550883'))
                     and not exists (select 1 from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000002b1' and kind = 'follow_up')
                     and (select metadata -> 'form_lead' -> 'callback_done' ->> 'skipped' = 'do_not_contact' from public.customers where id = pg_temp.lead_of('ab1')),
                     'website: B''s do-not-call on the typed email blocks the call after a merge into A (no callback, no task, the reason kept)');
insert into got values ('ab2', pg_temp.meta_o('91000ab2', 'Abi Phone', '+15555550884', 'ben@o.example'));
update got set v = v || jsonb_build_object('lead', v ->> 'customer_id') where k = 'ab2';
insert into got values ('ab2r', to_jsonb(pg_temp.resolve_into(pg_temp.lead_of('ab2'), '0f100000-0000-0000-0000-0000000002b3')));
select pg_temp.check((select l.metadata -> 'form_lead' -> 'callback' is not null from public.customers l where l.id = pg_temp.lead_of('ab2'))
                     and (select v #>> '{}' from got where k = 'ab2r') = 'ok'
                     and (select metadata ->> 'merged_into' from public.customers where id = pg_temp.lead_of('ab2')) = '0f100000-0000-0000-0000-0000000002b3',
                     'a Meta lead with A''s phone and B''s email, merged into A');
select pg_temp.check(not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000002b3'
                                    or public.zella_digits(contact_number) = public.zella_digits('+15555550884'))
                     and not exists (select 1 from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000002b3' and kind = 'follow_up')
                     and (select metadata -> 'form_lead' -> 'callback_done' ->> 'skipped' = 'do_not_contact' from public.customers where id = pg_temp.lead_of('ab2')),
                     'Meta: B''s do-not-call on the typed email blocks the call after a merge into A (no callback, no task, the reason kept)');

-- a refused callback (here zella_create_callback made to refuse, in this rolled-back transaction only) leaves the review
-- resolved, no callback, and its error code on the lead and in the audit (OBS-1)
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000c7', '0f100000-0000-0000-0000-0000000000a3', 'Rex', 'Ray', '+15555550723');
insert into got values ('o3', pg_temp.webo('o3', 'Rex Ray', '+15555550723'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o3';
create temp table real_cc as select pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure) d;
create or replace function public.zella_create_callback(p_business_id uuid, p_contact_number text, p_reason text DEFAULT 'other'::text, p_priority text DEFAULT 'normal'::text,
  p_summary text DEFAULT NULL::text, p_preferred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_customer_id uuid DEFAULT NULL::uuid,
  p_call_id uuid DEFAULT NULL::uuid, p_appointment_id uuid DEFAULT NULL::uuid, p_created_by text DEFAULT 'ai'::text, p_automation text DEFAULT 'missed_call_follow_up'::text)
returns uuid language plpgsql as $f$ begin raise exception using errcode = '23514', message = 'TEST_REFUSED'; end $f$;
insert into got values ('o3r', to_jsonb(pg_temp.resolve_o(pg_temp.lead_of('o3'), 'merge')));
select pg_temp.check((select v #>> '{}' from got where k = 'o3r') = 'ok'
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000c7')
                     and (select metadata -> 'form_lead' -> 'callback_done' ->> 'skipped' = 'refused:23514' from public.customers where id = pg_temp.lead_of('o3'))
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'callback_skipped' = 'refused:23514'),
                     'a refused callback: the review is resolved, no callback, and the error code is kept with the reason');
create function pg_temp.a3call(p_cust uuid) returns boolean language sql as $$   -- exactly one staff task and notification to call
  select (select count(*) = 1 and bool_and(title = 'Return call requested: ' || (select concat_ws(' ', first_name, last_name) from public.customers where id = p_cust)
                 and body = 'This customer asked to be called back through your website form. Please call them at your earliest convenience.')
            from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a3' and customer_id = p_cust and kind = 'follow_up')
     and exists (select 1 from public.staff_notifications where business_id = '0f100000-0000-0000-0000-0000000000a3' and kind = 'form_lead_call'
                   and entity_id = p_cust and title = 'New callback request' and body = 'A customer has requested a call back.');
$$;
select pg_temp.check(pg_temp.a3call('0f100000-0000-0000-0000-0000000000c7'),
                     'a refused callback (a rule, not an opt-out): staff are asked to call, one task and one notification (AUT-4)');
-- a refusal for no usable number: staff call instead
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000f2', '0f100000-0000-0000-0000-0000000000a3', 'Nia', 'Num', '+15555550725'),
  ('0f100000-0000-0000-0000-0000000000f3', '0f100000-0000-0000-0000-0000000000a3', 'Ola', 'Out', '+15555550726');
insert into got values ('o7', pg_temp.webo('o7', 'Nia Num', '+15555550725')), ('o8', pg_temp.webo('o8', 'Ola Out', '+15555550726'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('o7', 'o8');
create or replace function public.zella_create_callback(p_business_id uuid, p_contact_number text, p_reason text DEFAULT 'other'::text, p_priority text DEFAULT 'normal'::text,
  p_summary text DEFAULT NULL::text, p_preferred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_customer_id uuid DEFAULT NULL::uuid,
  p_call_id uuid DEFAULT NULL::uuid, p_appointment_id uuid DEFAULT NULL::uuid, p_created_by text DEFAULT 'ai'::text, p_automation text DEFAULT 'missed_call_follow_up'::text)
returns uuid language plpgsql as $f$ begin raise exception 'NO_CONTACT'; end $f$;
insert into got values ('o7r', to_jsonb(pg_temp.resolve_o(pg_temp.lead_of('o7'), 'merge')));
select pg_temp.check((select v #>> '{}' from got where k = 'o7r') = 'ok' and pg_temp.a3call('0f100000-0000-0000-0000-0000000000f2')
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000f2'),
                     'a callback refused for no usable number: no callback, one staff task and notification to call');
-- a refusal because the person is not to be contacted is final: no task, the reason audited (NN-8)
create or replace function public.zella_create_callback(p_business_id uuid, p_contact_number text, p_reason text DEFAULT 'other'::text, p_priority text DEFAULT 'normal'::text,
  p_summary text DEFAULT NULL::text, p_preferred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_customer_id uuid DEFAULT NULL::uuid,
  p_call_id uuid DEFAULT NULL::uuid, p_appointment_id uuid DEFAULT NULL::uuid, p_created_by text DEFAULT 'ai'::text, p_automation text DEFAULT 'missed_call_follow_up'::text)
returns uuid language plpgsql as $f$ begin raise exception 'DO_NOT_CONTACT'; end $f$;
insert into got values ('o8r', to_jsonb(pg_temp.resolve_o(pg_temp.lead_of('o8'), 'merge')));
select pg_temp.check((select v #>> '{}' from got where k = 'o8r') = 'ok'
                     and not exists (select 1 from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000000f3' and kind = 'follow_up')
                     and not exists (select 1 from public.staff_notifications where kind = 'form_lead_call' and entity_id = '0f100000-0000-0000-0000-0000000000f3')
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('o8')::text
                                   and new_data ->> 'callback_skipped' = 'do_not_contact'),
                     'a callback refused because the person is not to be contacted: no task, no notification, the reason audited');
-- a fault that is not a rule (here a division by zero): the review still resolves, no callback, the code is kept as
-- an error and the platform is alerted
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000c8', '0f100000-0000-0000-0000-0000000000a3', 'Sol', 'Ray', '+15555550724');
insert into got values ('o4', pg_temp.webo('o4', 'Sol Ray', '+15555550724'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o4';
create or replace function public.zella_create_callback(p_business_id uuid, p_contact_number text, p_reason text DEFAULT 'other'::text, p_priority text DEFAULT 'normal'::text,
  p_summary text DEFAULT NULL::text, p_preferred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_customer_id uuid DEFAULT NULL::uuid,
  p_call_id uuid DEFAULT NULL::uuid, p_appointment_id uuid DEFAULT NULL::uuid, p_created_by text DEFAULT 'ai'::text, p_automation text DEFAULT 'missed_call_follow_up'::text)
returns uuid language plpgsql as $f$ begin return (1 / 0)::text::uuid; end $f$;
insert into got values ('o4r', to_jsonb(pg_temp.resolve_o(pg_temp.lead_of('o4'), 'merge')));
select pg_temp.check((select v #>> '{}' from got where k = 'o4r') = 'ok'
                     and (select status = 'merged' from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('o4')::text)
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000c8')
                     and (select metadata -> 'form_lead' -> 'callback_done' ->> 'skipped' = 'error:22012' from public.customers where id = pg_temp.lead_of('o4'))
                     and (select count(*) = 1 and bool_and(title = 'Callback could not be created' and meta ->> 'code' = '22012'
                                 and detail = 'An error prevented the callback for a confirmed lead. The business''s staff have been asked to call.')
                            from public.platform_alerts where kind = 'form_lead_callback_failed' and business_id = '0f100000-0000-0000-0000-0000000000a3')
                     and pg_temp.a3call('0f100000-0000-0000-0000-0000000000c8'),
                     'a fault that is not a rule: the staff''s decision stands, no callback, staff asked to call (task and notification), so the platform alert is true');
select pg_temp.check(not exists (select 1 from public.platform_alerts where kind = 'form_lead_callback_failed' and meta ->> 'code' in ('23514', 'P0001')),
                     'a rule''s refusal raises no platform alert');
do $$ begin execute (select d from real_cc); end $$;
-- kept separate, with an opt-out on the typed phone (here a STOP on the number since the form; CodeAnt P2 on #726): the
-- block check still sees the typed phone, so no opt-in is recorded for that channel, even on the lead alone
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000d2', '0f100000-0000-0000-0000-0000000000a1', 'Kim', 'Typed', '+15555550792');
insert into got values ('w12', pg_temp.web('w12', 'Kim Other', '+15555550792', null, true));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w12';
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550792'), 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '1 minute');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w12')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w12') and status = 'opted_in')
                     and exists (select 1 from public.audit_logs a where a.action = 'consent.form_confirmed' and a.new_data ->> 'lead' = pg_temp.lead_of('w12')::text
                                   and a.new_data -> 'skipped' @> '[{"channel": "sms", "reason": "blocked_detail"}]'),
                     'kept separate with an opt-out on the typed phone: no opt-in recorded, skipped as a blocked detail');
-- an opt-out wins a tie (D-247, NN-8): an opt-in and an opt-out at the same moment read as opted out, whichever was
-- written first. On the typed number (the block check), and on the customer a lead is merged into (its own rows)
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000000d3', '0f100000-0000-0000-0000-0000000000a1', 'Tia', 'One', '+15555550793', null),
  ('0f100000-0000-0000-0000-0000000000d4', '0f100000-0000-0000-0000-0000000000a1', 'Tia', 'Two', '+15555550794', null),
  ('0f100000-0000-0000-0000-0000000000d5', '0f100000-0000-0000-0000-0000000000a1', 'Tia', 'Three', null, 'tiathree@example.com'),
  ('0f100000-0000-0000-0000-0000000000d6', '0f100000-0000-0000-0000-0000000000a1', 'Tia', 'Four', null, 'tiafour@example.com');
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550793'), 'sms', 'marketing', 'opted_out', 'staff', '2026-12-01 10:00:00+00'),
  ('0f100000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550793'), 'sms', 'marketing', 'opted_in', 'staff', '2026-12-01 10:00:00+00'),
  ('0f100000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550794'), 'sms', 'marketing', 'opted_in', 'staff', '2026-12-01 10:00:00+00'),
  ('0f100000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550794'), 'sms', 'marketing', 'opted_out', 'staff', '2026-12-01 10:00:00+00'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000d5', null, 'sms', 'marketing', 'opted_out', 'staff', '2026-12-01 10:00:00+00'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000d5', null, 'sms', 'marketing', 'opted_in', 'staff', '2026-12-01 10:00:00+00'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000d6', null, 'sms', 'marketing', 'opted_in', 'staff', '2026-12-01 10:00:00+00'),
  ('0f100000-0000-0000-0000-0000000000a1', '0f100000-0000-0000-0000-0000000000d6', null, 'sms', 'marketing', 'opted_out', 'staff', '2026-12-01 10:00:00+00');
insert into got values ('w13', pg_temp.web('w13', 'Tia Other', '+15555550793', null, true)), ('w14', pg_temp.web('w14', 'Tia Other', '+15555550794', null, true)),
                       ('w15', pg_temp.web('w15', 'Tia Three', '+15555550795', 'tiathree@example.com', true)),
                       ('w16', pg_temp.web('w16', 'Tia Four', '+15555550796', 'tiafour@example.com', true));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('w13', 'w14', 'w15', 'w16');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of(k)::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1')
  from (values ('w13'), ('w14')) x(k);
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of(k)::text), 'merge', '0f100000-0000-0000-0000-0000000000e1')
  from (values ('w15'), ('w16')) x(k);
select pg_temp.check(not exists (select 1 from public.contact_consents where channel = 'sms' and status = 'opted_in' and source = 'web_form'
                                   and (customer_id in (pg_temp.lead_of('w13'), pg_temp.lead_of('w14'), '0f100000-0000-0000-0000-0000000000d5', '0f100000-0000-0000-0000-0000000000d6')
                                        or phone_digits in (public.zella_digits('+15555550795'), public.zella_digits('+15555550796')))),
                     'a tie between an opt-in and an opt-out reads as opted out, whichever was written first: on the typed number, and on the merged customer''s own rows');
-- a call the form asked for, deferred to staff, becomes one staff task (owner D-244, AUT-4; CodeAnt P2 on #726): merged
-- in a business with more than one member, or kept separate; never when an opt-out blocks the call (an audited reason
-- instead); once per lead
insert into public.customers (id, business_id, first_name, last_name, phone, do_not_call) values
  ('0f100000-0000-0000-0000-0000000000d7', '0f100000-0000-0000-0000-0000000000a1', 'Mo', 'Two', '+15555550797', false),
  ('0f100000-0000-0000-0000-0000000000d8', '0f100000-0000-0000-0000-0000000000a1', 'Lu', 'Kept', '+15555550798', false),
  ('0f100000-0000-0000-0000-0000000000da', '0f100000-0000-0000-0000-0000000000a1', 'No', 'Calls', '+15555550799', true);
insert into got values ('w17', pg_temp.web('w17', 'Mo Two', '+15555550797', null, false, 'callback_request')),
                       ('w18', pg_temp.web('w18', 'Someone Else', '+15555550798', null, false, 'callback_request')),
                       -- (D-254: a callback-only form on a number that said don't call is held, so this one also asks for
                       -- marketing texts, which nothing blocks: partial, the review path, and the call gate at confirmation)
                       ('w19', pg_temp.web('w19', 'No Calls', '+15555550799', null, true, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('w17', 'w18', 'w19');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w17')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w18')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w19')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
create function pg_temp.calltasks(p_cust uuid) returns bigint language sql as $$
  select count(*) from public.crm_tasks where business_id = '0f100000-0000-0000-0000-0000000000a1' and customer_id = p_cust and kind = 'follow_up' and title like 'Return call requested: %';
$$;
select pg_temp.check(pg_temp.calltasks('0f100000-0000-0000-0000-0000000000d7') = 1
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000d7')
                     and exists (select 1 from public.staff_notifications where business_id = '0f100000-0000-0000-0000-0000000000a1' and kind = 'form_lead_call' and entity_id = '0f100000-0000-0000-0000-0000000000d7'
                                   and title = 'New callback request' and body = 'A customer has requested a call back.')
                     and (select title = 'Return call requested: Mo Two'
                                 and body = 'This customer asked to be called back through your website form. Please call them at your earliest convenience.'
                            from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000000d7' and kind = 'follow_up')
                     and (select metadata -> 'form_lead' -> 'callback_done' ->> 'skipped' = 'staff_follow_up' from public.customers where id = pg_temp.lead_of('w17')),
                     'merged in a business with more than one member: no automatic callback, one staff task to call, with a notification');
select pg_temp.check(pg_temp.calltasks(pg_temp.lead_of('w18')) = 1
                     and (select body = 'This customer asked to be called back through your website form. Please call them at your earliest convenience. The phone number they provided is in the notes.'
                            from public.crm_tasks where customer_id = pg_temp.lead_of('w18') and kind = 'follow_up')
                     and not exists (select 1 from public.callbacks where customer_id in (pg_temp.lead_of('w18'), '0f100000-0000-0000-0000-0000000000d8')),
                     'kept separate with a call request: one staff task on the lead, no automatic callback');
select pg_temp.check(pg_temp.calltasks('0f100000-0000-0000-0000-0000000000da') = 0 and pg_temp.calltasks(pg_temp.lead_of('w19')) = 0
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000da')
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('w19')::text
                                   and new_data ->> 'callback_skipped' = 'do_not_contact'),
                     'a call the customer said no to: no task and no callback, the reason audited');
select pg_temp.check(pg_temp.try_resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w18')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1') <> 'allowed'
                     and pg_temp.calltasks(pg_temp.lead_of('w18')) = 1
                     and pg_temp.calltasks('0f100000-0000-0000-0000-0000000000cf') = 1,
                     'resolving again, or a lead with two reviews (kept separate from one, merged with the other), makes one task, not two');
-- the same task from a Meta lead names its form (D-248): "through your Facebook or Instagram lead form"
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000de', '0f100000-0000-0000-0000-0000000000a1', 'Meta', 'Caller', '+15555550804');
insert into got values ('m6', pg_temp.meta('91000061', 'Meta Caller', '+15555550804', 'yes'));
update got set v = v || jsonb_build_object('lead', (v ->> 'customer_id')::uuid) where k = 'm6';
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('m6')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) = 1 and bool_and(title = 'Return call requested: Meta Caller'
                              and body = 'This customer asked to be called back through your Facebook or Instagram lead form. Please call them at your earliest convenience.')
                        from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000000de' and kind = 'follow_up')
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000de'),
                     'a Meta lead''s deferred call: one task naming the Facebook or Instagram lead form, no automatic callback');
-- a review whose candidate was archived since the match (CodeAnt P2 on #726): a merge into it is refused, nothing
-- changes; and a lead merged into a customer archived since is not opted in or called when its last review resolves
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000db', '0f100000-0000-0000-0000-0000000000a1', 'Pat', 'Gone', '+15555550802'),
  ('0f100000-0000-0000-0000-0000000000dc', '0f100000-0000-0000-0000-0000000000a1', 'Ray', 'First', '+15555550803'),
  ('0f100000-0000-0000-0000-0000000000dd', '0f100000-0000-0000-0000-0000000000a1', 'Ray', 'Second', '+15555550803');
insert into got values ('w20', pg_temp.web('w20', 'Pat Gone', '+15555550802', null, true, 'callback_request')),
                       ('w21', pg_temp.web('w21', 'Ray First', '+15555550803', null, true, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('w20', 'w21');
update public.customers set status = 'archived' where id = '0f100000-0000-0000-0000-0000000000db';
select pg_temp.check(pg_temp.try_resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w20')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1') = 'KEEP_ARCHIVED'
                     and (select status = 'open' from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w20')::text)
                     and not exists (select 1 from public.contact_consents where customer_id in ('0f100000-0000-0000-0000-0000000000db', pg_temp.lead_of('w20')))
                     and not exists (select 1 from public.callbacks where customer_id in ('0f100000-0000-0000-0000-0000000000db', pg_temp.lead_of('w20')))
                     and pg_temp.calltasks('0f100000-0000-0000-0000-0000000000db') = 0,
                     'a merge into a candidate archived since the match is refused (KEEP_ARCHIVED): the review stays open, no consent, callback or task');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w21')::text and customer_id = '0f100000-0000-0000-0000-0000000000dc'), 'merge', '0f100000-0000-0000-0000-0000000000e1');
create temp table before_arch as select (select count(*) from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000dc') c,
  (select count(*) from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000dc') b, pg_temp.calltasks('0f100000-0000-0000-0000-0000000000dc') t,
  exists (select 1 from public.duplicate_reviews where status = 'open' and incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w21')::text) still_open;
update public.customers set status = 'archived' where id = '0f100000-0000-0000-0000-0000000000dc';
-- without #678 the other review is still open; resolving it now must not act on the archived customer (with #678 the
-- merge closed it already, so there is nothing left to resolve)
select pg_temp.try_resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w21')::text and status = 'open'), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1')
  from before_arch where still_open;
select pg_temp.check((select c from before_arch) = (select count(*) from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000dc')
                     and (select b from before_arch) = (select count(*) from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000000dc')
                     and (select t from before_arch) = pg_temp.calltasks('0f100000-0000-0000-0000-0000000000dc')
                     and (not (select still_open from before_arch)
                          or exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('w21')::text
                                       and new_data ->> 'target_skipped' = 'target_archived')),
                     'the last review of a lead merged into a customer archived since: no consent, callback or task on the archived customer, the reason audited');
-- the staff notifications use the owner's words exactly (D-248)
create function pg_temp.note_ok(p_lead uuid, p_body text) returns boolean language sql as $$
  select count(*) > 0 and bool_and(title = 'New lead needs review' and body = p_body)
    from public.staff_notifications where kind = 'form_lead_review' and entity_id = p_lead;
$$;
select pg_temp.check(pg_temp.note_ok(pg_temp.lead_of('w1'), 'Website form''s details match an existing customer. Please review before contacting them.')
                     and pg_temp.note_ok(pg_temp.lead_of('m1'), 'Facebook lead form''s details match an existing customer. Please review before contacting them.')
                     and pg_temp.note_ok(pg_temp.sub_lead('hall'), 'Website form previously asked not to be contacted. We have not reached out. Please review.'),
                     'the review notifications use the owner''s words (D-248): matched on the website and Meta, and held after an opt-out');
-- the form is named by an explicit match on the lead's source (NN-11): an Instagram lead is a Meta lead; a lead from
-- any other source can't be named, so its deferred call is refused (FORM_SOURCE_UNKNOWN) and nothing changes
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000df', '0f100000-0000-0000-0000-0000000000a1', 'Insta', 'Gram', '+15555550805'),
  ('0f100000-0000-0000-0000-0000000000f1', '0f100000-0000-0000-0000-0000000000a1', 'Odd', 'Source', '+15555550806');
create function pg_temp.meta_ig(p_k text, p_name text, p_phone text) returns jsonb language plpgsql as $$
declare v uuid;
begin
  insert into public.meta_events (event_key, kind, page_id, business_id, payload)
  values ('lead:' || p_k, 'lead', 'pg-formlead-a', '0f100000-0000-0000-0000-0000000000a1', jsonb_build_object('leadgen_id', p_k, 'form_id', '991', 'platform', 'instagram'))
  returning id into v;
  return public.zella_meta_capture_lead(v, jsonb_build_array(jsonb_build_object('name', 'full_name', 'values', jsonb_build_array(p_name)),
           jsonb_build_object('name', 'phone_number', 'values', jsonb_build_array(p_phone)),
           jsonb_build_object('name', 'consent_to_contact', 'values', jsonb_build_array('yes'))), 'Spring');
end $$;
insert into got values ('m7', pg_temp.meta_ig('91000071', 'Insta Gram', '+15555550805'));
update got set v = v || jsonb_build_object('lead', (v ->> 'customer_id')::uuid) where k = 'm7';
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('m7')::text), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check((select body = 'This customer asked to be called back through your Facebook or Instagram lead form. Please call them at your earliest convenience.'
                        from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000000df' and kind = 'follow_up')
                     and pg_temp.note_ok(pg_temp.lead_of('m7'), 'Instagram lead form''s details match an existing customer. Please review before contacting them.'),
                     'an Instagram lead: the Meta wording in the task, its label in the notification');
insert into got values ('w22', pg_temp.web('w22', 'Odd Source', '+15555550806', null, true, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w22';
update public.customers set source = 'google_lead_form' where id = pg_temp.lead_of('w22');
insert into got values ('w22r', to_jsonb(pg_temp.try_resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w22')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1')));
select pg_temp.check((select v #>> '{}' from got where k = 'w22r') = 'allowed'
                     and (select status = 'kept_separate' from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w22')::text)
                     and pg_temp.calltasks(pg_temp.lead_of('w22')) = 0
                     and exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w22') and channel = 'sms' and purpose = 'marketing' and status = 'opted_in' and phone_digits is null)
                     and (select count(*) = 1 and bool_and(title = 'Unrecognized lead form source'
                                 and detail = 'A confirmed lead came from a form source we don''t have wording for, so no callback task was created. Please add this source.')
                            from public.platform_alerts where kind = 'form_lead_source_unknown' and business_id = '0f100000-0000-0000-0000-0000000000a1')
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('w22')::text
                                   and new_data ->> 'callback_skipped' = 'unknown_source'),
                     'a lead from a source neither form writes (D-248): the review resolves and its consent applies, no task, one platform alert, the skip audited');
-- the remaining staff-facing words are the owner's, exactly (D-248)
select pg_temp.check((select title = 'Possible duplicate: Zed Fox'
                             and body = 'A new lead''s phone or email matches an existing customer. We saved it as a new contact and have not reached out. Please merge it, link it, or keep it separate.'
                        from public.crm_tasks where kind = 'duplicate_review' and title = 'Possible duplicate: Zed Fox' limit 1)
                     and (select title = 'Review before contacting: Ada Two'
                                 and body = 'This person previously asked not to be contacted. We saved the lead without their contact details and have not reached out. Please review before contacting them.'
                            from public.crm_tasks where customer_id = pg_temp.sub_lead('hall') and kind = 'follow_up' and title like 'Review before contacting:%')
                     and (select notes = 'Website form. This person previously asked not to be contacted. Please review before contacting them.'
                            from public.customers where id = pg_temp.sub_lead('hall'))
                     and (select notes = 'Website form. Phone provided: +15555550792. This may be an existing customer. Please see the duplicate review.'
                            from public.customers where id = pg_temp.lead_of('w12'))
                     and exists (select 1 from public.platform_alerts where kind = 'form_lead_callback_failed' and title = 'Callback could not be created'
                                   and detail = 'An error prevented the callback for a confirmed lead. The business''s staff have been asked to call.'),
                     'the duplicate-review and held-lead tasks, the lead''s notes and the admin alert use the owner''s words (D-248)');
-- a form matched by email with a different typed phone, merged (CodeAnt P1 on #726): the opt-in lands on the customer,
-- whom zella_can_contact reads by id, own phone and own email; so a STOP on the customer's own phone (or an opt-out on
-- its own address) blocks it, read the same way zella_can_contact reads it (NN-8)
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000000f4', '0f100000-0000-0000-0000-0000000000a1', 'Eve', 'Mail', '+15555550811', 'evemail@example.com'),
  ('0f100000-0000-0000-0000-0000000000f5', '0f100000-0000-0000-0000-0000000000a1', 'Pia', 'Phone', '+15555550813', 'piaphone@example.com');
insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550811'), null, 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '2 days'),
  ('0f100000-0000-0000-0000-0000000000a1', null, null, 'piaphone@example.com', 'email', 'marketing', 'opted_out', 'email_link', now() - interval '2 days');
insert into got values ('w23', pg_temp.web('w23', 'Eve Mail', '+15555550812', 'evemail@example.com', true)),
                       ('w24', pg_temp.web('w24', 'Pia Phone', '+15555550813', 'piaother@example.com', true, 'newsletter_signup'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('w23', 'w24');
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of(k)::text), 'merge', '0f100000-0000-0000-0000-0000000000e1')
  from (values ('w23'), ('w24')) x(k);
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000f4' and channel = 'sms' and status = 'opted_in')
                     and not pg_temp.can('0f100000-0000-0000-0000-0000000000f4', 'sms', 'marketing')
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('w23')::text
                                   and new_data -> 'skipped' @> '[{"channel": "sms", "purpose": "marketing", "reason": "opted_out"}]'),
                     'matched by email with another typed phone: a STOP on the customer''s own phone blocks the text opt-in, audited, and the customer stays not textable');
select pg_temp.check(not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000000f5' and channel = 'email' and status = 'opted_in')
                     and not pg_temp.can('0f100000-0000-0000-0000-0000000000f5', 'email', 'marketing')
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('w24')::text
                                   and new_data -> 'skipped' @> '[{"channel": "email", "purpose": "marketing", "reason": "opted_out"}]'),
                     'matched by phone with another typed address: an opt-out on the customer''s own address blocks the email opt-in, audited, and the customer stays not emailable');
-- the trigger's customer-level reading agrees with zella_can_contact's, case by case (ARC-7; the copy is pinned to the
-- rule, not to its text). Each customer is matched by email with another typed phone and asks for texts; its own rows
-- are dated after the merge, so a wrong opt-in can't hide behind being newest. Agreement: the opt-in is recorded
-- exactly when zella_can_contact then allows the text (and, with sql/zella_consent_tie_opt_out.sql applied, exactly
-- when zella_consent_latest does not read the customer as opted out)
create temp table mx (k text, cust uuid, phone text, mail text, rows jsonb);
insert into mx values
  ('x1', '0f100000-0000-0000-0000-0000000000f6', '+15555550821', 'm1@matrix.test', '[["c", "opted_out"], ["c", "opted_in"]]'),
  ('x2', '0f100000-0000-0000-0000-0000000000f7', '+15555550823', 'm2@matrix.test', '[["c", "opted_in"], ["c", "opted_out"]]'),
  ('x3', '0f100000-0000-0000-0000-0000000000f8', '+15555550825', 'm3@matrix.test', '[["p", "opted_out"]]'),
  ('x4', '0f100000-0000-0000-0000-0000000000f9', '+15555550827', 'm4@matrix.test', '[["p", "opted_in"]]'),
  ('x5', '0f100000-0000-0000-0000-0000000000fa', '+15555550829', 'm5@matrix.test', '[["e", "opted_out"]]'),
  ('x6', '0f100000-0000-0000-0000-0000000000fb', '+15555550831', 'm6@matrix.test', '[["c", "opted_out"]]'),
  ('x7', '0f100000-0000-0000-0000-0000000000fc', '+15555550833', 'm7@matrix.test', '[["p", "opted_out"], ["e", "opted_in", "2 hours"]]'),
  ('x8', '0f100000-0000-0000-0000-0000000000fd', '+15555550835', 'm8@matrix.test', '[["p", "opted_out", "-2 days"], ["p", "opted_in", "30 days"]]'),
  ('x9', '0f100000-0000-0000-0000-0000000000fe', '+15555550837', 'm9@matrix.test', '[["c", "opted_out", "30 days"]]'),
  ('xa', '0f100000-0000-0000-0000-0000000000ff', '+15555550839', 'ma@matrix.test', '[["c", "opted_out", "-3 days"], ["c", "opted_in", "-1 day"]]'),
  ('xb', '0f100000-0000-0000-0000-0000000002a1', '+15555550961', 'mb@matrix.test', '[["c", "opted_out", "-3 days"], ["c", "opted_in", "-1 hour", "-2 hours"]]'),
  ('xc', '0f100000-0000-0000-0000-0000000002a2', '+15555550963', 'mc@matrix.test', '[["c", "opted_out", "-3 days"], ["c", "opted_in", "-1 hour", "-30 minutes"]]'),
  ('xd', '0f100000-0000-0000-0000-0000000002a3', '+15555550973', 'md@matrix.test', '[["p", "opted_out", "-3 days"], ["p", "opted_in", "-1 hour", "-2 hours"]]'),
  ('xe', '0f100000-0000-0000-0000-0000000002a4', '+15555550975', 'me@matrix.test', '[["p", "opted_out", "-3 days"], ["p", "opted_in", "-1 hour", "-30 minutes"]]');
insert into public.customers (id, business_id, first_name, last_name, phone, email)
select cust, '0f100000-0000-0000-0000-0000000000a1', 'Matrix', k, phone, mail from mx;
insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at, evidence)
select '0f100000-0000-0000-0000-0000000000a1', case when r ->> 0 = 'c' then mx.cust end, case when r ->> 0 = 'p' then public.zella_digits(mx.phone) end,
       case when r ->> 0 = 'e' then mx.mail end, 'sms', 'marketing', r ->> 1, 'staff', now() + coalesce(r ->> 2, '1 day')::interval,
       case when r ->> 3 is not null then pg_temp.mark('0f100000-0000-0000-0000-0000000000a1', now() + (r ->> 3)::interval) else '{}'::jsonb end
  from mx, jsonb_array_elements(mx.rows) with ordinality as e(r, n) order by mx.k, e.n;
select pg_temp.restamp();
insert into got select k, pg_temp.web(k, 'Matrix ' || k, '+1555555' || (8900 + row_number() over (order by k))::text, mail, true) from mx;
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k like 'x_';
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of(k)::text), 'merge', '0f100000-0000-0000-0000-0000000000e1') from mx;
create temp table mx_out as
select mx.k, exists (select 1 from public.contact_consents c where c.customer_id = mx.cust and c.channel = 'sms' and c.status = 'opted_in' and c.source = 'web_form') recorded,
       pg_temp.can(mx.cust, 'sms', 'marketing') can,
       case when to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is null then null end::text helper
  from mx;
do $$ begin
  if to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is not null then
    execute $q$update mx_out o set helper = public.zella_consent_latest('0f100000-0000-0000-0000-0000000000a1', mx.cust, public.zella_digits(mx.phone), mx.mail, 'sms', 'marketing')
               from mx where mx.k = o.k$q$;
  end if;
end $$;
-- (a tie, x1 and x2, and a future-dated opt-in after a STOP, x8: zella_can_contact on main still reads a tie by write
-- order and lets a future-dated opt-in win, so those cases are compared with the rule itself, an opt-out wins and a
-- future-dated opt-in waits for its time (owner ruling on #728, option c), and with zella_consent_latest when #728's
-- file is applied. x9: an opt-out dated in the future counts at once; xa: a later opt-in re-subscribes. xb: an opt-in a
-- merge brought in dated after that merge (its evidence's merged_at) never counts, so the earlier opt-out stands; xc: one
-- dated before its merge counts as usual (owner ruling on #728, option B; zella_can_contact on main doesn't read the
-- merge time, so xb and xd are compared with the rule and with zella_consent_latest). xd and xe put the rows on the
-- customer's own number alone, which only the trigger's own customer reading sees (zella_form_detail_blocked reads the
-- typed details and the customer's own rows), so that copy is checked on its own (backend review on #726, QA-3)
select pg_temp.check((select bool_and((k in ('x1', 'x2', 'x8', 'xb', 'xd') or recorded = can) and (helper is null or recorded = (helper is distinct from 'opted_out'))) from mx_out)
                     and (select string_agg(k || ':' || recorded, ',' order by k) from mx_out)
                         = 'x1:false,x2:false,x3:false,x4:true,x5:false,x6:false,x7:false,x8:false,x9:false,xa:true,xb:false,xc:true,xd:false,xe:true',
                     'the trigger''s reading of the customer agrees with zella_can_contact''s: ties both ways, number only, email only, customer only, future-dated rows (ARC-7)');
-- the typed details follow the same rule (owner ruling on #728, option c): a STOP on the typed number, then an opt-in
-- on it dated in the future, still blocks the form's opt-in when the lead is kept separate
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000000e0', '0f100000-0000-0000-0000-0000000000a1', 'Fut', 'Ure', '+15555550841');
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550841'), 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '2 days'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550841'), 'sms', 'marketing', 'opted_in', 'staff', now() + interval '30 days');
insert into got values ('w25', pg_temp.web('w25', 'Someone Fut', '+15555550841', null, true));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w25';
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w25')::text), 'keep_separate', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check((select status = 'kept_separate' from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w25')::text)
                     and not exists (select 1 from public.contact_consents where customer_id = pg_temp.lead_of('w25') and status = 'opted_in')
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('w25')::text
                                   and new_data -> 'skipped' @> '[{"channel": "sms", "reason": "blocked_detail"}]'),
                     'a STOP on the typed number with a future-dated opt-in after it: the form records no opt-in');
-- a live callback on the same number and reason that is not this customer's (here a caller nobody linked; CodeAnt P2
-- on #726): the merge's callback never takes it over. It stays exactly as it was, and staff are asked to call instead
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000001a1', '0f100000-0000-0000-0000-0000000000a3', 'Col', 'Lide', '+15555550727');
insert into public.callbacks (id, business_id, customer_id, reason, priority, status, contact_number, summary, due_at, auto_call) values
  ('0f100000-0000-0000-0000-0000000001b1', '0f100000-0000-0000-0000-0000000000a3', null, 'requested', 'normal', 'scheduled', '+15555550727', 'Someone else asked', now() + interval '1 hour', false);
create temp table cb_snap as select md5(c::text) h from public.callbacks c where id = '0f100000-0000-0000-0000-0000000001b1';
insert into got values ('o9', pg_temp.webo('o9', 'Col Lide', '+15555550727'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o9';
insert into got values ('o9r', to_jsonb(pg_temp.resolve_o(pg_temp.lead_of('o9'), 'merge')));
select pg_temp.check((select v #>> '{}' from got where k = 'o9r') = 'ok'
                     and (select h from cb_snap) = (select md5(c::text) from public.callbacks c where id = '0f100000-0000-0000-0000-0000000001b1')
                     and case when to_regclass('public.callbacks_one_live_customer_idx') is null
                         -- production's key (business, number, reason): the callback would have been someone else's, so
                         -- none is made and staff are asked to call
                         then not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000001a1')
                              and pg_temp.a3call('0f100000-0000-0000-0000-0000000001a1')
                         -- with #725's key (customer included) the customer gets a callback of its own and nothing collides
                         else (select count(*) = 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000001a1')
                              and not exists (select 1 from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000001a1' and kind = 'follow_up') end,
                     'a live callback on the number that is not this customer''s stays exactly as it was; staff are asked to call (or, with #725, the customer gets its own)');
-- two candidates on one number, the lead merged into one (CodeAnt P2 on #726): the other review closes with it, so the
-- consent and the call follow at once, once, with or without #678
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000001a2', '0f100000-0000-0000-0000-0000000000a1', 'Sib', 'One', '+15555550801'),
  ('0f100000-0000-0000-0000-0000000001a3', '0f100000-0000-0000-0000-0000000000a1', 'Sib', 'Two', '+15555550801');
insert into got values ('w26', pg_temp.web('w26', 'Sib One', '+15555550801', null, true, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'w26';
select pg_temp.resolve((select id from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w26')::text and customer_id = '0f100000-0000-0000-0000-0000000001a2'), 'merge', '0f100000-0000-0000-0000-0000000000e1');
select pg_temp.check(not exists (select 1 from public.duplicate_reviews where incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('w26')::text and status = 'open')
                     and (select count(*) = 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000001a2' and source = 'web_form' and status = 'opted_in')
                     and pg_temp.calltasks('0f100000-0000-0000-0000-0000000001a2') = 1
                     and not exists (select 1 from public.contact_consents where customer_id = '0f100000-0000-0000-0000-0000000001a3')
                     and exists (select 1 from public.audit_logs where action = 'review.closed_by_merge' and business_id = '0f100000-0000-0000-0000-0000000000a1'
                                   and new_data ->> 'lead' = pg_temp.lead_of('w26')::text),
                     'merged into one of two candidates: the other review closes (audited), and the consent and call follow once');
-- the callback gate reads the customer with this file's own rule (CodeAnt P1 on #726; NN-8): an earlier call opt-out
-- and a call opt-in dated in the future on the merge target's own row: no callback, no task, the reason audited. And it
-- agrees with zella_consent_latest when #728's file is applied (ARC-7)
-- (matched by email, with another typed phone, so only the target's own rows can stop the call)
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000001a4', '0f100000-0000-0000-0000-0000000000a3', 'Gate', 'Fut', '+15555550728', 'gatefut@o.example');
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000001a4', 'call', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000001a4', 'call', 'transactional', 'opted_in', 'staff', now() + interval '30 days');
insert into got values ('o10', pg_temp.webo2('o10', 'Gate Fut', '+15555550729', 'gatefut@o.example'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'o10';
insert into got values ('o10r', to_jsonb(pg_temp.resolve_o(pg_temp.lead_of('o10'), 'merge')));
create temp table gate_helper (h text);
do $$ begin
  if to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is not null then
    execute $q$insert into gate_helper select public.zella_consent_latest('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000001a4',
                 public.zella_digits('+15555550728'), 'gatefut@o.example', 'call', 'transactional')$q$;
  end if;
end $$;
select pg_temp.check((select v #>> '{}' from got where k = 'o10r') = 'ok'
                     and not exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000001a4')
                     and not exists (select 1 from public.crm_tasks where customer_id = '0f100000-0000-0000-0000-0000000001a4' and kind = 'follow_up')
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('o10')::text
                                   and new_data ->> 'callback_skipped' = 'do_not_contact')
                     and coalesce((select h = 'opted_out' from gate_helper), true),
                     'an earlier call opt-out with a future-dated call opt-in on the merge target: no callback, no task, the reason audited (and zella_consent_latest agrees)');
-- the callback gate's reading of the target, case by case (ARC-7; the second copy pinned to the rule too). Owner-only
-- business, each target matched by email with another typed phone, call and service rows on its own record or phone.
-- A callback is made exactly when the rule doesn't read the target as opted out (and, with #728's file applied,
-- exactly when zella_consent_latest doesn't)
create temp table gx (k text, cust uuid, phone text, mail text, rows jsonb, expect boolean);
insert into gx values
  ('y1', '0f100000-0000-0000-0000-0000000001c1', '+15555550851', 'y1@gate.test', '[["c", "opted_out", "-1 day"], ["c", "opted_in", "-1 day"]]', false),
  ('y2', '0f100000-0000-0000-0000-0000000001c2', '+15555550852', 'y2@gate.test', '[["c", "opted_in", "-1 day"], ["c", "opted_out", "-1 day"]]', false),
  ('y3', '0f100000-0000-0000-0000-0000000001c3', '+15555550853', 'y3@gate.test', '[["p", "opted_out", "-1 day"]]', false),
  ('y4', '0f100000-0000-0000-0000-0000000001c4', '+15555550854', 'y4@gate.test', '[["c", "opted_out", "-1 day"]]', false),
  ('y5', '0f100000-0000-0000-0000-0000000001c5', '+15555550855', 'y5@gate.test', '[["c", "opted_out", "-2 days"], ["c", "opted_in", "30 days"]]', false),
  ('y6', '0f100000-0000-0000-0000-0000000001c6', '+15555550856', 'y6@gate.test', '[["c", "opted_in", "-2 days"], ["c", "opted_out", "30 days"]]', false),
  ('y7', '0f100000-0000-0000-0000-0000000001c7', '+15555550857', 'y7@gate.test', '[["c", "opted_out", "-3 days"], ["c", "opted_in", "-1 day"]]', true),
  ('y8', '0f100000-0000-0000-0000-0000000001c8', '+15555550858', 'y8@gate.test', '[]', true),
  ('y9', '0f100000-0000-0000-0000-0000000001c9', '+15555550969', 'y9@gate.test', '[["c", "opted_out", "-2 days"], ["c", "opted_in", "-1 day", "-36 hours"]]', false),
  ('ya', '0f100000-0000-0000-0000-0000000001ca', '+15555550971', 'ya@gate.test', '[["c", "opted_out", "-2 days"], ["c", "opted_in", "-1 day", "-12 hours"]]', true),
  ('yb', '0f100000-0000-0000-0000-0000000001cb', '+15555550977', 'yb@gate.test', '[["p", "opted_out", "-2 days"], ["p", "opted_in", "-1 day", "-36 hours"]]', false),
  ('yc', '0f100000-0000-0000-0000-0000000001cc', '+15555550979', 'yc@gate.test', '[["p", "opted_out", "-2 days"], ["p", "opted_in", "-1 day", "-12 hours"]]', true),
  ('yd', '0f100000-0000-0000-0000-0000000001cd', '+15555550981', 'yd@gate.test', '[["t", "opted_out", "-2 days"], ["t", "opted_in", "-1 day", "-36 hours"]]', false),
  ('ye', '0f100000-0000-0000-0000-0000000001ce', '+15555550983', 'ye@gate.test', '[["t", "opted_out", "-2 days"], ["t", "opted_in", "-1 day", "-12 hours"]]', true),
  -- consent rows are purpose-scoped, do-not flags are global (NN-8, fail safe; CodeAnt P2 on #726): a marketing call
  -- opt-out recorded through zella_record_consent also sets the customer's do_not_call, so it blocks the requested
  -- callback (yg, recorded below); a marketing call consent row alone, with no flag, does not (yi); a service call
  -- opt-out on the typed phone does (yh)
  ('yg', '0f100000-0000-0000-0000-0000000001e1', '+15555550965', 'yg@gate.test', '[]', false),
  ('yi', '0f100000-0000-0000-0000-0000000001e3', '+15555550955', 'yi@gate.test', '[["m", "opted_out", "-1 day"]]', true),
  ('yh', '0f100000-0000-0000-0000-0000000001e2', '+15555550967', 'yh@gate.test', '[["t", "opted_out", "-1 day"]]', false);
insert into public.customers (id, business_id, first_name, last_name, phone, email)
select cust, '0f100000-0000-0000-0000-0000000000a3', 'Gate', k, phone, mail from gx;
-- kinds: c the target's own rows, p its own number alone, t the typed phone alone for service (read by
-- zella_form_detail_blocked, the gate's one typed-detail reading; the target's readings don't read the typed phone),
-- m the typed phone alone for marketing only (read by nothing in the call gate: a service callback); the typed phone
-- is the one webo2 gets below, by k's rank
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at, evidence)
select '0f100000-0000-0000-0000-0000000000a3', case when r ->> 0 = 'c' then gx.cust end,
       case when r ->> 0 = 'p' then public.zella_digits(gx.phone)
            when r ->> 0 in ('t', 'm') then public.zella_digits('+1555555' || (8870 + (select count(*) from gx g2 where g2.k <= gx.k))::text) end,
       'call', case when r ->> 0 = 'm' then 'marketing' else 'transactional' end, r ->> 1, 'staff', '2026-12-06 12:00:00+00'::timestamptz + (r ->> 2)::interval,
       case when r ->> 3 is not null then pg_temp.mark('0f100000-0000-0000-0000-0000000000a3', '2026-12-06 12:00:00+00'::timestamptz + (r ->> 3)::interval) else '{}'::jsonb end
  from gx, jsonb_array_elements(gx.rows) with ordinality as e(r, n) order by gx.k, e.n;
select pg_temp.restamp();
-- yg: a marketing call opt-out recorded on the customer through the API (the server, as a STOP or a staff entry does)
select public.zella_record_consent('0f100000-0000-0000-0000-0000000000a3', 'call', 'opted_out', 'staff', '0f100000-0000-0000-0000-0000000001e1', null, null, 'marketing', null, '{}'::jsonb);
select pg_temp.check((select do_not_call from public.customers where id = '0f100000-0000-0000-0000-0000000001e1'),
                     'a marketing call opt-out recorded through zella_record_consent sets the customer''s do_not_call (flags are global by design)');
insert into got select k, pg_temp.webo2(k, 'Gate ' || k, '+1555555' || (8870 + row_number() over (order by k))::text, mail) from gx;
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k like 'y_';
create temp table gx_r as select k, pg_temp.resolve_o(pg_temp.lead_of(k), 'merge') r from gx;
create temp table gx_out as
select gx.k, gx.expect, exists (select 1 from public.callbacks c where c.customer_id = gx.cust) called, null::text helper from gx;
do $$ begin
  if to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is not null then
    execute $q$update gx_out o set helper = public.zella_consent_latest('0f100000-0000-0000-0000-0000000000a3', gx.cust, public.zella_digits(gx.phone), gx.mail, 'call', 'transactional')
               from gx where gx.k = o.k$q$;
  end if;
end $$;
select pg_temp.check((select bool_and(r = 'ok') from gx_r)
                     and (select bool_and(called = expect and (helper is null or called = (helper is distinct from 'opted_out'))) from gx_out),
                     'the callback gate''s reading agrees with the rule (ties both ways, number only, customer only, future-dated rows, an opt-in a merge brought in dated after it or before it) and with zella_consent_latest (ARC-7)');
select pg_temp.check((select string_agg(k || ':' || called, ',' order by k) from gx_out where k in ('yb', 'yc', 'yd', 'ye')) = 'yb:false,yc:true,yd:false,ye:true',
                     'each of the gate''s own readings applies the merge rule alone: the target''s number (yb, yc) and the typed phone (yd, ye) (QA-3)');
select pg_temp.check((select string_agg(k || ':' || called, ',' order by k) from gx_out where k in ('yg', 'yh', 'yi')) = 'yg:false,yh:false,yi:true'
                     and exists (select 1 from public.audit_logs where action = 'consent.form_confirmed' and new_data ->> 'lead' = pg_temp.lead_of('yg')::text
                                   and new_data ->> 'callback_skipped' = 'do_not_contact'),
                     'a marketing call opt-out recorded through the API (do_not_call set) blocks the requested callback, the reason audited; a service opt-out on the typed phone blocks it; a marketing consent row alone, no flag, does not');
-- zella_form_detail_blocked's own copy of the rule, called directly (backend review on #726, QA-3): number-only rows,
-- no customer holds these numbers
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at, evidence) values
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550985'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '3 days', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550985'), 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 hour', pg_temp.mark('0f100000-0000-0000-0000-0000000000a1', now() - interval '2 hours')),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550987'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '3 days', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550987'), 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 hour', pg_temp.mark('0f100000-0000-0000-0000-0000000000a1', now() - interval '30 minutes')),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550989'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '3 days', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550989'), 'call', 'transactional', 'opted_in', 'staff', now() + interval '30 days', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550991'), 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 day', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550991'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '1 day', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550993'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '3 days', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550993'), 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 day', '{}');
select pg_temp.restamp();
select pg_temp.check((select string_agg(n || ':' || public.zella_form_detail_blocked('0f100000-0000-0000-0000-0000000000a1', 'call', 'transactional', public.zella_digits(n), null), ',' order by n)
                        from unnest(array['+15555550985', '+15555550987', '+15555550989', '+15555550991', '+15555550993']) n)
                       = '+15555550985:true,+15555550987:false,+15555550989:true,+15555550991:true,+15555550993:false',
                     'zella_form_detail_blocked applies the rule on its own: an opt-in a merge brought in dated after it never counts, one dated before it does; a future-dated opt-in waits; an opt-out wins a tie; a later opt-in counts');
-- a merge time the ledger doesn't confirm (forged, or written around #728's guard: a valid time and a merge_of naming
-- no ledger merge) never counts: the opt-in is an ordinary row, so the later opt-in counts (#728's ruling)
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at, evidence) values
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550959'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '3 days', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550959'), 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 day',
   jsonb_build_object('zfx_marker', jsonb_build_object('merged_at', now() - interval '2 days', 'merge_of', gen_random_uuid())));
select pg_temp.restamp();   -- stored as a forged one would be: around the guard, never confirmed by the ledger
select pg_temp.check(public.zella_form_detail_blocked('0f100000-0000-0000-0000-0000000000a1', 'call', 'transactional', public.zella_digits('+15555550959'), null) = false,
                     'a forged merge time (a valid time, no ledger merge) never counts: the later opt-in counts as an ordinary row');
-- a bad merge time already stored (planted before #728's guard strips reserved evidence keys, or written around it)
-- never breaks the form's readings (the tenant specialist's probe on #728; NN-8, SEC-13): every copy reads it through
-- zella_evidence_time, NULL for a bad value, never an error, so the row counts as an ordinary row. Number only, then a
-- whole form confirmed onto a customer whose own later call opt-in carries the bad value: the opt-in counts, the
-- callback follows
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at, evidence) values
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550997'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '3 days', '{}'),
  ('0f100000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550997'), 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 day', '{}');
update public.contact_consents set evidence = '{"merged_at": "x"}' where phone_digits = public.zella_digits('+15555550997') and status = 'opted_in';
select pg_temp.check(public.zella_form_detail_blocked('0f100000-0000-0000-0000-0000000000a1', 'call', 'transactional', public.zella_digits('+15555550997'), null) = false,
                     'zella_form_detail_blocked reads a bad stored merged_at as no merge time, never an error: the later opt-in counts');
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000001cf', '0f100000-0000-0000-0000-0000000000a3', 'Gate', 'Bad', '+15555550998', 'yf@gate.test');
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000001cf', 'call', 'transactional', 'opted_out', 'staff', now() - interval '3 days'),
  ('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000001cf', 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 day');
update public.contact_consents set evidence = '{"merged_at": "not a time"}' where customer_id = '0f100000-0000-0000-0000-0000000001cf' and status = 'opted_in';
insert into got values ('yf', pg_temp.webo2('yf', 'Gate Bad', '+15555550999', 'yf@gate.test'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'yf';
insert into got values ('yfr', to_jsonb(pg_temp.resolve_o(pg_temp.lead_of('yf'), 'merge')));
select pg_temp.check((select v #>> '{}' from got where k = 'yfr') = 'ok'
                     and exists (select 1 from public.callbacks where customer_id = '0f100000-0000-0000-0000-0000000001cf'),
                     'a form confirmed onto a customer whose later call opt-in carries a bad merged_at: no error, the opt-in counts, the callback follows');
-- a held lead keeps none of the typed details (CodeAnt P3 on #726; owner, D-248 "saved the lead without their contact
-- details"): no phone or email in its metadata, no held callback, and its idempotency key is a keyed hash (D-249),
-- never the number; the same held details again within 10 minutes still reuse the lead. Website and Meta
-- (D-254: the held cases are hc1, hall and mh above. A Meta form on the number with only a marketing texts STOP uses
-- calls and transactional texts, none blocked, so it is not held; w9 made a customer with that number, so it is a
-- review lead, not called)
insert into got values ('m8', pg_temp.meta('91000081', 'Held Meta', '+15555550761', 'yes'));
update got set v = v || jsonb_build_object('lead', (v ->> 'customer_id')::uuid) where k = 'm8';
select pg_temp.check((select v ->> 'called' = 'false' from got where k = 'm8')
                     and (select c.metadata -> 'form_lead' ->> 'held' = 'false' and c.metadata -> 'form_consent' ->> 'status' = 'pending' from public.customers c where c.id = pg_temp.lead_of('m8'))
                     and exists (select 1 from public.duplicate_reviews r where r.customer_id = pg_temp.lead_of('w9') and r.incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('m8')::text),
                     'a Meta form on a number with only a marketing texts STOP (D-254, no channel it uses blocked): not held; it matches w9''s customer, so a review lead, not called');
insert into got values ('hallb', pg_temp.webd('hallb', 'Ada Two', '+15555550605', null, true, 'contact_form'));
create function pg_temp.held_clean(p_lead uuid) returns boolean language sql as $$
  select c.metadata -> 'form_lead' ->> 'held' = 'true' and not (c.metadata -> 'form_lead' ? 'callback')
         and c.metadata -> 'form_lead' ->> 'phone_digits' is null and c.metadata -> 'form_lead' ->> 'email' is null
         and c.metadata -> 'form_lead' ->> 'key' ~ '^[0-9a-f]{64}$' and c.metadata::text !~ '5555550(601|604|605)'
    from public.customers c where c.id = p_lead;
$$;
select pg_temp.check(pg_temp.held_clean(pg_temp.sub_lead('hc1')) and pg_temp.held_clean(pg_temp.sub_lead('hall')) and pg_temp.held_clean((select (v ->> 'customer_id')::uuid from got where k = 'mh')),
                     'a held lead''s metadata has no phone, email or callback payload, and its key is a hash (website and Meta)');
select pg_temp.check((select v ->> 'ok' = 'true' and not v ? 'submission_id' from got where k = 'hallb')
                     and exists (select 1 from public.lead_submissions where status = 'duplicate' and customer_id = pg_temp.sub_lead('hall')),
                     'the same held details again within 10 minutes reuse the held lead (a duplicate)');
-- an archived customer found by either typed detail counts for every channel (CodeAnt P1 on #726; NN-8): matched by
-- email, with a new typed phone, an archived customer who said don't call (flag) or opted out of calls (consent) holds
-- the form: a held lead with no phone, and no callback
insert into public.customers (id, business_id, first_name, last_name, phone, email, status, do_not_call) values
  ('0f100000-0000-0000-0000-0000000001d1', '0f100000-0000-0000-0000-0000000000a3', 'Arc', 'Flag', null, 'arcflag@o.example', 'archived', true),
  ('0f100000-0000-0000-0000-0000000001d2', '0f100000-0000-0000-0000-0000000000a3', 'Arc', 'Consent', null, 'arcconsent@o.example', 'archived', false);
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at) values
  ('0f100000-0000-0000-0000-0000000000a3', '0f100000-0000-0000-0000-0000000001d2', 'call', 'transactional', 'opted_out', 'staff', now() - interval '1 day');
insert into got values ('o11', pg_temp.webo2('o11', 'New Phone', '+15555550731', 'arcflag@o.example')),
                       ('o12', pg_temp.webo2('o12', 'New Phone', '+15555550732', 'arcconsent@o.example'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('o11', 'o12');
-- (D-254: the form uses marketing email, marketing texts and the call; only the call is blocked, so it is not held.
-- Nobody current has these details, so the form works as before but skips the blocked call)
select pg_temp.check((select bool_and(c.phone is not null and not (c.metadata ? 'form_lead')) from public.customers c where c.id in (pg_temp.lead_of('o11'), pg_temp.lead_of('o12')))
                     and not exists (select 1 from public.callbacks where public.zella_digits(contact_number) in (public.zella_digits('+15555550731'), public.zella_digits('+15555550732')))
                     and not exists (select 1 from public.contact_consents where status = 'opted_in' and channel = 'call' and customer_id in (pg_temp.lead_of('o11'), pg_temp.lead_of('o12')))
                     and (select count(*) = 4 from public.contact_consents where status = 'opted_in' and purpose = 'marketing' and customer_id in (pg_temp.lead_of('o11'), pg_temp.lead_of('o12')))
                     and not exists (select 1 from public.contact_consents where status = 'opted_in' and customer_id in ('0f100000-0000-0000-0000-0000000001d1', '0f100000-0000-0000-0000-0000000001d2')),
                     'an archived customer matched by email who said don''t call, or opted out of calls, a form with a new phone (D-254, partial): no callback and no call opt-in; the marketing opt-ins go ahead; the archived records untouched');
-- the same details again within 10 minutes are a retry, whatever happened to the first (CodeAnt P2 on #726): a first
-- submission that matched nobody made a customer with those details; the retry must not see that customer as a match
-- (no second lead, no review), on the website and Meta. After 10 minutes the normal match runs; another business is
-- never a retry
select set_config('request.jwt.claims', '', true);   -- forms are the server, not a signed-in person
insert into got values ('w27', pg_temp.web('w27', 'Fresh Person', '+15555550881', 'fresh@retry.test', false, 'callback_request')),
                       ('w27b', pg_temp.web('w27b', 'Fresh Person', '+15555550881', 'fresh@retry.test', false, 'callback_request'));
insert into got values ('m9', pg_temp.meta('91000091', 'Meta Fresh', '+15555550882', 'yes')), ('m9b', pg_temp.meta('91000092', 'Meta Fresh', '+15555550882', 'yes'));
select pg_temp.check((select count(*) = 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1' and public.zella_digits(phone) = public.zella_digits('+15555550881'))
                     and (select count(*) = 1 from public.callbacks where business_id = '0f100000-0000-0000-0000-0000000000a1' and public.zella_digits(contact_number) = public.zella_digits('+15555550881'))
                     and not exists (select 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1' and notes like '%Fresh Person%' and phone is null)
                     and not exists (select 1 from public.duplicate_reviews r join public.customers c on c.id = r.customer_id where public.zella_digits(c.phone) = public.zella_digits('+15555550881'))
                     and (select v ->> 'ok' = 'true' and not v ? 'submission_id' from got where k = 'w27b'),
                     'website: the same new details twice within 10 minutes make one customer, one callback, no review; the second is a duplicate');
select pg_temp.check((select count(*) = 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1' and public.zella_digits(phone) = public.zella_digits('+15555550882'))
                     and not exists (select 1 from public.duplicate_reviews r join public.customers c on c.id = r.customer_id where public.zella_digits(c.phone) = public.zella_digits('+15555550882'))
                     and (select v ->> 'result' = 'duplicate' from got where k = 'm9b'),
                     'Meta: the same new details twice within 10 minutes make one customer and no review; the second is a duplicate');
update public.lead_submissions set created_at = created_at - interval '11 minutes'
 where business_id = '0f100000-0000-0000-0000-0000000000a1' and customer_id in (select id from public.customers where public.zella_digits(phone) = public.zella_digits('+15555550881'));
insert into got values ('w27c', pg_temp.web('w27c', 'Fresh Person', '+15555550881', 'fresh@retry.test', false, 'callback_request'));
select pg_temp.check(exists (select 1 from public.duplicate_reviews r join public.customers c on c.id = r.customer_id where public.zella_digits(c.phone) = public.zella_digits('+15555550881')),
                     'after 10 minutes the same details take the normal path: a review against the customer now on file');
insert into got values ('o13', pg_temp.webo('o13', 'Fresh Person', '+15555550881'));
select pg_temp.check((select v ? 'submission_id' from got where k = 'o13')
                     and exists (select 1 from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a3' and public.zella_digits(phone) = public.zella_digits('+15555550881')),
                     'the same details at another business are not a retry: that business gets its own customer');
-- the form leads' key is a keyed HMAC (owner, D-249; CodeAnt P2 on #726): not the plain md5 of the details, the same for
-- the same details in a business, different in another business; members can't read its secret or run it; with no
-- secret, a random token and no dedupe
insert into public.customers (id, business_id, first_name, last_name, phone) values
  ('0f100000-0000-0000-0000-0000000002c1', '0f100000-0000-0000-0000-0000000000a3', 'Kim', 'Twin', '+15555550886'),
  ('0f100000-0000-0000-0000-0000000002c2', '0f100000-0000-0000-0000-0000000000a1', 'Kim', 'Holder', '+15555550886'),
  ('0f100000-0000-0000-0000-0000000002c3', '0f100000-0000-0000-0000-0000000000a1', 'Nia', 'Holder', '+15555550887');
insert into got values ('k1', pg_temp.web('k1', 'Key Person', '+15555550886', 'keyperson@example.com', false)),
                       ('k2', pg_temp.webo2('k2', 'Key Person', '+15555550886', 'keyperson@example.com'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('k1', 'k2');
create function pg_temp.key_of(p_k text) returns text language sql as $$
  select c.metadata -> 'form_lead' ->> 'key' from public.customers c where c.id = pg_temp.lead_of(p_k);
$$;
select pg_temp.check(pg_temp.key_of('k1') ~ '^[0-9a-f]{64}$'
                     and pg_temp.key_of('k1') <> md5('0f100000-0000-0000-0000-0000000000a1|' || public.zella_digits('+15555550886') || '|keyperson@example.com'),
                     'a form lead''s key is not the plain md5 of the business and the details');
select pg_temp.check(pg_temp.key_of('k1') = public.zella_contact_key('0f100000-0000-0000-0000-0000000000a1', 'contact_form|' || public.zella_digits('+15555550886') || '|keyperson@example.com')
                     and pg_temp.key_of('k1') = public.zella_contact_key('0f100000-0000-0000-0000-0000000000a1', 'contact_form|' || public.zella_digits('+15555550886') || '|keyperson@example.com'),
                     'the same details in the same business give the same key (zella_contact_key)');
select pg_temp.check(pg_temp.key_of('k2') ~ '^[0-9a-f]{64}$' and pg_temp.key_of('k2') <> pg_temp.key_of('k1'),
                     'the same details in another business give a different key');
create function pg_temp.member_try(p_sql text) returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0f100000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  execute p_sql;
  execute 'reset role';
  return 'allowed';
exception when others then
  execute 'reset role';
  return sqlstate;
end $$;
select pg_temp.check(pg_temp.member_try('select decrypted_secret from vault.decrypted_secrets') = '42501'
                     and pg_temp.member_try('select decrypted_secret from vault.decrypted_secrets where name = ''zella_contact_hash_key''') = '42501'
                     and pg_temp.member_try('select public.zella_contact_key(''0f100000-0000-0000-0000-0000000000a1'', ''x'')') = '42501',
                     'an owner of the business can''t read the key''s secret or run the key helper (permission denied)');
select set_config('request.jwt.claims', '', true);
delete from vault.secrets where name = 'zella_contact_hash_key';
insert into got values ('k3', pg_temp.web('k3', 'No Secret', '+15555550887', 'nosecret@example.com', false)),
                       ('k3b', pg_temp.web('k3b', 'No Secret', '+15555550887', 'nosecret@example.com', false));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k in ('k3', 'k3b');
select pg_temp.check(pg_temp.lead_of('k3') is not null and pg_temp.lead_of('k3b') is not null and pg_temp.lead_of('k3') <> pg_temp.lead_of('k3b')
                     and pg_temp.key_of('k3') ~ '^[0-9a-f]{64}$' and pg_temp.key_of('k3b') ~ '^[0-9a-f]{64}$' and pg_temp.key_of('k3') <> pg_temp.key_of('k3b')
                     and pg_temp.key_of('k3') <> md5('0f100000-0000-0000-0000-0000000000a1|' || public.zella_digits('+15555550887') || '|nosecret@example.com'),
                     'with no secret each lead gets a random token and is not deduplicated: the same details twice make two leads');
-- a review or held lead keeps no phone or email, so a retry is found by one keyed hash per detail (CodeAnt P2 on #726;
-- D-249): a Meta form with a phone on file twice, with different emails, is one lead and one review; with an email on
-- file twice, with different phones, the same. The secret is back (the case above removed it)
select vault.create_secret('test-contact-hash-key', 'zella_contact_hash_key');
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000002d1', '0f100000-0000-0000-0000-0000000000a3', 'Lia', 'File', '+15555550894', null),
  ('0f100000-0000-0000-0000-0000000002d2', '0f100000-0000-0000-0000-0000000000a3', 'Mia', 'File', null, 'mia@o.example');
insert into got values ('dp1', pg_temp.meta_o('91000dp1', 'Lia Two', '+15555550894', 'one@o.example'));
insert into got values ('dp2', pg_temp.meta_o('91000dp2', 'Lia Two', '+15555550894', 'two@o.example'));
select pg_temp.check((select count(*) = 1 from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000002d1')
                     and (select v ->> 'result' from got where k = 'dp2') = 'duplicate'
                     and (select count(*) = 1 from public.customers c where c.business_id = '0f100000-0000-0000-0000-0000000000a3' and c.first_name = 'Lia' and c.last_name = 'Two'),
                     'Meta: the same phone on file twice with different emails is one lead and one review; the second is a duplicate');
insert into got values ('de1', pg_temp.meta_o('91000de1', 'Mia Two', '+15555550895', 'mia@o.example'));
insert into got values ('de2', pg_temp.meta_o('91000de2', 'Mia Two', '+15555550896', 'mia@o.example'));
select pg_temp.check((select count(*) = 1 from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000002d2')
                     and (select v ->> 'result' from got where k = 'de2') = 'duplicate'
                     and (select count(*) = 1 from public.customers c where c.business_id = '0f100000-0000-0000-0000-0000000000a3' and c.first_name = 'Mia' and c.last_name = 'Two'),
                     'Meta: the same email on file twice with different phones is one lead and one review; the second is a duplicate');
-- the keyed hashes are kept only as long as they are needed (PRV-1, D-248; owner ruling on #726): a lead's key,
-- phone_key and email_key are released after the 10-minute window, when a later submission with either detail comes in,
-- and as soon as its review is merged; within the window the retry still matches (above)
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000002e1', '0f100000-0000-0000-0000-0000000000a3', 'Ola', 'File', '+15555550901', null),
  ('0f100000-0000-0000-0000-0000000002e2', '0f100000-0000-0000-0000-0000000000a3', 'Pat', 'File', '+15555550902', null);
create function pg_temp.has_keys(p_lead uuid) returns boolean language sql as $$
  select (c.metadata -> 'form_lead') ?| array['key', 'phone_key', 'email_key'] from public.customers c where c.id = p_lead;
$$;
insert into got values ('rw1', pg_temp.meta_o('91000rw1', 'Ola Two', '+15555550901', 'ola1@o.example'));
update got set v = v || jsonb_build_object('lead', v ->> 'customer_id') where k = 'rw1';
select pg_temp.check(pg_temp.has_keys(pg_temp.lead_of('rw1')), 'a review lead keeps its keyed hashes during the window');
update public.customers set created_at = created_at - interval '11 minutes' where id = pg_temp.lead_of('rw1');
update public.lead_submissions set created_at = created_at - interval '11 minutes' where customer_id = pg_temp.lead_of('rw1');
insert into got values ('rw2', pg_temp.meta_o('91000rw2', 'Ola Two', '+15555550901', 'ola2@o.example'));
update got set v = v || jsonb_build_object('lead', v ->> 'customer_id') where k = 'rw2';
select pg_temp.check(pg_temp.lead_of('rw2') <> pg_temp.lead_of('rw1') and not pg_temp.has_keys(pg_temp.lead_of('rw1'))
                     and pg_temp.has_keys(pg_temp.lead_of('rw2')),
                     'after the 10-minute window a later submission with the same phone releases the first lead''s key, phone_key and email_key (and makes its own lead)');
insert into got values ('rv1', pg_temp.meta_o('91000rv1', 'Pat Two', '+15555550902', 'pat@o.example'));
update got set v = v || jsonb_build_object('lead', v ->> 'customer_id') where k = 'rv1';
insert into got values ('rv1r', to_jsonb(pg_temp.resolve_into(pg_temp.lead_of('rv1'), '0f100000-0000-0000-0000-0000000002e2')));
select pg_temp.check((select v #>> '{}' from got where k = 'rv1r') = 'ok' and not pg_temp.has_keys(pg_temp.lead_of('rv1')),
                     'once its review is merged, within the window, a lead keeps no key, phone_key or email_key');
select pg_temp.check(pg_temp.has_keys(pg_temp.lead_of('m1')),
                     'a lead kept separate keeps its keyed hashes through its window, so a retry still reuses it (option a)');
-- the keys are released on resolution only by a merge (CodeAnt P2 on #726, owner ruling): a dismissed lead keeps them
-- through its 10-minute window, so a retry is still the same lead; with several reviews, dismissing one of them
-- releases nothing; after a merge the retry matches the customer the lead became
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000002f1', '0f100000-0000-0000-0000-0000000000a3', 'Quin', 'File', '+15555550911', null),
  ('0f100000-0000-0000-0000-0000000002f2', '0f100000-0000-0000-0000-0000000000a3', 'Rae', 'File', '+15555550912', null),
  ('0f100000-0000-0000-0000-0000000002f3', '0f100000-0000-0000-0000-0000000000a3', 'Sol', 'File', null, 'sol@o.example'),
  ('0f100000-0000-0000-0000-0000000002f4', '0f100000-0000-0000-0000-0000000000a3', 'Tia', 'File', '+15555550914', null);
insert into got values ('ds1', pg_temp.meta_o('91000ds1', 'Quin Two', '+15555550911', 'quin@o.example'));
select pg_temp.resolve((select id from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000002f1'), 'dismiss', '0f100000-0000-0000-0000-0000000000e4');
insert into got values ('ds2', pg_temp.meta_o('91000ds2', 'Quin Two', '+15555550911', 'quin@o.example'));
select pg_temp.check((select string_agg(status, ',') from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000002f1') = 'dismissed'
                     and (select v ->> 'result' from got where k = 'ds2') = 'duplicate'
                     and (select v ->> 'customer_id' from got where k = 'ds2') = (select v ->> 'customer_id' from got where k = 'ds1')
                     and (select count(*) = 1 from public.customers c where c.business_id = '0f100000-0000-0000-0000-0000000000a3' and c.first_name = 'Quin' and c.last_name = 'Two'),
                     'a dismissed lead keeps its keyed hashes through its window: a retry within 10 minutes is a duplicate of it (one lead)');
insert into got values ('dt1', pg_temp.meta_o('91000dt1', 'Rae Two', '+15555550912', 'sol@o.example'));
select pg_temp.resolve((select id from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000002f2'), 'dismiss', '0f100000-0000-0000-0000-0000000000e4');
insert into got values ('dt2', pg_temp.meta_o('91000dt2', 'Rae Two', '+15555550912', 'sol@o.example'));
select pg_temp.check((select string_agg(status, ',') from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000002f2') = 'dismissed'
                     and (select string_agg(status, ',') from public.duplicate_reviews where customer_id = '0f100000-0000-0000-0000-0000000002f3') = 'open'
                     and pg_temp.has_keys((select (v ->> 'customer_id')::uuid from got where k = 'dt1'))
                     and (select v ->> 'result' from got where k = 'dt2') = 'duplicate'
                     and (select count(*) = 1 from public.customers c where c.business_id = '0f100000-0000-0000-0000-0000000000a3' and c.first_name = 'Rae' and c.last_name = 'Two'),
                     'one of a lead''s reviews dismissed while another stays open releases nothing: a retry is a duplicate of it (one lead)');
insert into got values ('dm1', pg_temp.meta_o('91000dm1', 'Tia Two', '+15555550914', 'tia@o.example'));
insert into got values ('dm1r', to_jsonb(pg_temp.resolve_into((select (v ->> 'customer_id')::uuid from got where k = 'dm1'), '0f100000-0000-0000-0000-0000000002f4')));
insert into got values ('dm2', pg_temp.meta_o('91000dm2', 'Tia Two', '+15555550914', 'tia@o.example'));
select pg_temp.check((select v #>> '{}' from got where k = 'dm1r') = 'ok'
                     and not pg_temp.has_keys((select (v ->> 'customer_id')::uuid from got where k = 'dm1'))
                     and (select v ->> 'result' from got where k = 'dm2') = 'duplicate'
                     and (select v ->> 'customer_id' from got where k = 'dm2') = '0f100000-0000-0000-0000-0000000002f4',
                     'after a merge the lead keeps no keyed hash, and a retry within the window matches the customer it was merged into');
-- the raw typed phone and email are not kept in a lead's form_lead metadata (CodeAnt P2 on #726; PRV-1, D-248): nothing
-- reads them there. The typed details stay only where a rule needs them: the lead's notes, the duplicate review, the
-- pending form consent and the held callback the call gate reads (the gate blocking on both typed details is checked
-- above, ab1 and ab2)
select pg_temp.check((select count(*) > 10 and bool_and(not ((metadata -> 'form_lead') ?| array['phone_digits', 'email'])) from public.customers where metadata ? 'form_lead'),
                     'no form lead keeps the raw typed phone or email in its form_lead metadata');
-- the retry rule is per form kind (CodeAnt P2 on #726): a newsletter signup and then a callback request with the same
-- details within 10 minutes are two submissions, so two leads, and the callback is acted on (held on its own lead
-- for the review); the same kind again within 10 minutes is still a retry (a duplicate, no third lead). The lead's
-- keys include the kind, as the retry check reads them
insert into public.customers (id, business_id, first_name, last_name, phone, email) values
  ('0f100000-0000-0000-0000-0000000001f1', '0f100000-0000-0000-0000-0000000000a1', 'Kin', 'Check', '+15555550951', 'kincheck@example.com');
insert into got values ('nk1', pg_temp.web('nk1', 'Kin Check', '+15555550951', 'kincheck@example.com', false, 'newsletter_signup'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'nk1';
insert into got values ('nk2', pg_temp.web('nk2', 'Kin Check', '+15555550951', 'kincheck@example.com', false, 'callback_request'));
update got set v = v || jsonb_build_object('lead', (select s.customer_id from public.lead_submissions s where s.id = (v ->> 'submission_id')::uuid)) where k = 'nk2';
create temp table nk_before on commit drop as select count(*) n from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1';
insert into got values ('nk3', pg_temp.web('nk3', 'Kin Check', '+15555550951', 'kincheck@example.com', false, 'callback_request'));
select pg_temp.check(pg_temp.lead_of('nk1') is not null and pg_temp.lead_of('nk2') is not null and pg_temp.lead_of('nk1') <> pg_temp.lead_of('nk2')
                     and (select (metadata -> 'form_lead') ? 'callback' from public.customers where id = pg_temp.lead_of('nk2'))
                     and exists (select 1 from public.duplicate_reviews r where r.incoming ->> 'duplicate_customer_id' = pg_temp.lead_of('nk2')::text and r.status = 'open'),
                     'a newsletter signup then a callback request with the same details make two leads; the callback is held on its own lead for the review');
select pg_temp.check((select v ->> 'ok' = 'true' from got where k = 'nk3')
                     and (select count(*) = 1 from public.lead_submissions s where s.customer_id = pg_temp.lead_of('nk2') and s.kind = 'callback_request' and s.status = 'duplicate')
                     and (select count(*) from public.customers where business_id = '0f100000-0000-0000-0000-0000000000a1') = (select n from nk_before),
                     'the same kind again within 10 minutes is still a retry: a duplicate of the callback''s lead, no third lead');
select 'ALL PASSED';
rollback;
