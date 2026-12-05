-- Saved values from before the change (fake values, SEC-4): kept by run.sh to check the migration's data step.
\set ON_ERROR_STOP on
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('cb500000-0000-0000-0000-000000000010', 'Saved three A', 'UTC', true, 'active'),
  ('cb500000-0000-0000-0000-000000000020', 'Saved two B', 'UTC', true, 'active');
insert into public.automations (id, business_id, name, trigger_type, status, trigger_config, actions) values
  ('cb500000-0000-0000-0000-000000000011', 'cb500000-0000-0000-0000-000000000010', 'Missed', 'missed_call_follow_up', 'active', '{"max_attempts":3,"minutes_after":0}', '[]'),
  ('cb500000-0000-0000-0000-000000000012', 'cb500000-0000-0000-0000-000000000010', 'Quote', 'quote_follow_up', 'active', '{"max_attempts":3}', '[]'),
  ('cb500000-0000-0000-0000-000000000021', 'cb500000-0000-0000-0000-000000000020', 'Lead', 'new_lead_callback', 'active', '{"max_attempts":2}', '[]');
insert into public.callbacks (id, business_id, contact_number, reason, status, attempts, max_attempts) values
  ('cb500000-0000-0000-0000-000000000013', 'cb500000-0000-0000-0000-000000000010', '+15555550121', 'missed_call', 'retry_scheduled', 1, 3),
  ('cb500000-0000-0000-0000-000000000014', 'cb500000-0000-0000-0000-000000000010', '+15555550122', 'missed_call', 'completed', 3, 3),
  ('cb500000-0000-0000-0000-000000000022', 'cb500000-0000-0000-0000-000000000020', '+15555550123', 'new_lead', 'scheduled', 0, 2);
-- a contacted callback saved with 3: closed for the backfill, but staff can schedule it again (CodeAnt, PR #286)
insert into public.callbacks (id, business_id, contact_number, reason, status, attempts, max_attempts, auto_call) values
  ('cb500000-0000-0000-0000-000000000015', 'cb500000-0000-0000-0000-000000000010', '+15555550124', 'missed_call', 'contacted', 1, 3, true),
-- a contacted callback that already had its 2 attempts (CodeAnt review, PR #286): scheduled again, no third AI call
  ('cb500000-0000-0000-0000-000000000017', 'cb500000-0000-0000-0000-000000000010', '+15555550126', 'missed_call', 'contacted', 2, 2, true);
-- an open callback already at its limit (2 of 2) with auto_call still on, reopened before the file: the claim doesn't
-- read max_attempts, so the file turns the AI off; one whose final attempt is in progress keeps it (CodeAnt, PR #286)
insert into public.callbacks (id, business_id, contact_number, reason, status, attempts, max_attempts, auto_call) values
  ('cb500000-0000-0000-0000-000000000018', 'cb500000-0000-0000-0000-000000000010', '+15555550127', 'missed_call', 'scheduled', 2, 2, true),
  ('cb500000-0000-0000-0000-000000000019', 'cb500000-0000-0000-0000-000000000010', '+15555550128', 'missed_call', 'in_progress', 2, 2, true);
