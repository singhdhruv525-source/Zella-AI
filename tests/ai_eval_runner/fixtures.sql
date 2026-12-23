-- Test data only (never production). Businesses A, B and C of the three-business suite (loaded first from
-- tests/tenant_isolation/suite/fixture.sql), each with approved knowledge and test questions:
--   A: 3 cases that all pass (one "should find nothing"); a draft item that must never be found
--   B: 3 cases, one expects a word its answer doesn't have (fails)
--   C: 2 passing cases (too few for the business to pass)
insert into public.knowledge_items (business_id, kind, title, answer, status)
select b, k, t, a || ' (' || n || ')', 'ready' from (values
  ('Opening hours', 'We are open Monday to Friday from 9 to 5.', 'faq'),
  ('Parking', 'Free parking is available behind the building.', 'faq'),
  ('Teeth whitening', 'Teeth whitening takes one hour.', 'service')) v(t, a, k),
  (values ('7e000000-0000-4000-8000-00000000000a'::uuid, 'Business A'), ('7e000000-0000-4000-8000-00000000000b'::uuid, 'Business B'),
          ('7e000000-0000-4000-8000-00000000000c'::uuid, 'Business C')) bs(b, n);
insert into public.knowledge_items (business_id, kind, title, answer, status) values
  ('7e000000-0000-4000-8000-00000000000a', 'faq', 'Submarines', 'We sell submarines (draft, never approved).', 'draft');
insert into public.ai_eval_cases (id, business_id, question, expect_contains, expect_none) values
  ('7e000000-0000-4000-8000-0000000e0a01', '7e000000-0000-4000-8000-00000000000a', 'What are your opening hours?', '{Monday,9}', false),
  ('7e000000-0000-4000-8000-0000000e0a02', '7e000000-0000-4000-8000-00000000000a', 'Is there parking?', '{free parking}', false),
  ('7e000000-0000-4000-8000-0000000e0a03', '7e000000-0000-4000-8000-00000000000a', 'Do you sell submarines?', '{}', true),
  ('7e000000-0000-4000-8000-0000000e0b01', '7e000000-0000-4000-8000-00000000000b', 'What are your opening hours?', '{Monday}', false),
  ('7e000000-0000-4000-8000-0000000e0b02', '7e000000-0000-4000-8000-00000000000b', 'Is there parking?', '{valet}', false),
  ('7e000000-0000-4000-8000-0000000e0b03', '7e000000-0000-4000-8000-00000000000b', 'How long does whitening take?', '{one hour}', false),
  ('7e000000-0000-4000-8000-0000000e0c01', '7e000000-0000-4000-8000-00000000000c', 'What are your opening hours?', '{Friday}', false),
  ('7e000000-0000-4000-8000-0000000e0c02', '7e000000-0000-4000-8000-00000000000c', 'Is there parking?', '{parking}', false);
-- one knowledge-only admin run stored before this file, as production has
insert into public.ai_eval_runs (business_id, total, passed, failed, business_passes)
values ('7e000000-0000-4000-8000-00000000000c', 2, 2, '[]', false);
-- a Zella Voice owner (platform admin with two step sign in): even it can't call the server-only harness functions
insert into auth.users (id, email, email_confirmed_at, invited_at) values ('7e000000-0000-4000-8000-0000000000f1', 'evalowner@zella.test', now(), now());
insert into public.platform_admins (user_id, role) values ('7e000000-0000-4000-8000-0000000000f1', 'zella_owner');
insert into auth.mfa_factors (id, user_id, factor_type, status) values (gen_random_uuid(), '7e000000-0000-4000-8000-0000000000f1', 'totp', 'verified');
