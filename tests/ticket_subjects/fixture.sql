-- Made up people, a business, a call and alerts for tests/ticket_subjects/run.sh (SEC-4): an isolated test database only (QA-1). Variable: Z (id prefix).
-- A Maple Test Salon: 01 its owner, 02 a manager. B Birch Test Salon: 09 its owner.
-- Zella Voice admins, each in a role whose permissions run.sh makes up for one check at a time (perms): 21 support_admin. 22 zella_owner, 23 super_admin (every
-- permission by their role). 24 a support_admin who is no longer active.
-- Words that must never be in an answer without support.manage: QUOKKA7, WOMBAT3, NUMBAT9 (the subjects run.sh sends), BILBY5 (an alert from before the file),
-- DINGO2 (a ticket a Zella Voice admin opened: its subject is in the audit record too).
\set ON_ERROR_STOP on
set client_min_messages = warning;
select :'Z' || 'a1' as "A", :'Z' || 'b1' as "B" \gset
set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select (:'Z' || lpad(n::text, 2, '0'))::uuid, 'person' || n || '@tickets.test', now() from unnest(array[1, 2, 9, 21, 22, 23, 24]) n;
insert into public.profiles (id, first_name, last_name) select (:'Z' || lpad(n::text, 2, '0'))::uuid, 'Person' || n, 'Testperson' from unnest(array[1, 2, 9, 21, 22, 23, 24]) n;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, country) values
  (:'A', 'Maple Test Salon', 'America/New_York', true, 'active', 'US'), (:'B', 'Birch Test Salon', 'America/Chicago', true, 'active', 'US');
insert into public.business_members (business_id, user_id, role, status) values
  (:'A', (:'Z' || '01')::uuid, 'owner', 'active'), (:'A', (:'Z' || '02')::uuid, 'manager', 'active'), (:'B', (:'Z' || '09')::uuid, 'owner', 'active');
insert into public.platform_admins (user_id, role, is_active) values ((:'Z' || '21')::uuid, 'support_admin', true), ((:'Z' || '22')::uuid, 'zella_owner', true),
  ((:'Z' || '23')::uuid, 'super_admin', true), ((:'Z' || '24')::uuid, 'support_admin', false);
delete from public.platform_role_permissions where role = 'support_admin';

-- a call with two callbacks: one as the database allows them (a fixed word), one whose reason holds a number, which only a database whose list of reasons was
-- opened could hold (run.sh drops that check in this throwaway copy to show the function hides it)
insert into public.calls (id, business_id, direction, status, from_number, to_number, created_at) values ((:'Z' || 'c1')::uuid, :'A', 'inbound', 'completed', '+15555550141', '+15555550100', now() - interval '1 hour');
insert into public.callbacks (id, business_id, call_id, reason, status, outcome, created_at) values
  ((:'Z' || 'd1')::uuid, :'A', (:'Z' || 'c1')::uuid, 'missed_call', 'new', 'Left a message, call 555-010-4477 back', now() - interval '50 minutes');

-- alerts from before the file, as the trigger wrote them then: the business and the start of the subject, and only the ticket's id in meta. One is open, one was
-- acknowledged. And two alerts that have nothing to do with a ticket.
insert into public.support_tickets (id, business_id, created_by, subject, description, status, priority, category, metadata, created_at) values
  ((:'Z' || 'e1')::uuid, :'A', (:'Z' || '01')::uuid, 'Old words BILBY5 before the change', 'More of BILBY5', 'open', 'urgent', 'other', '{"kind": "issue", "source": "business_settings"}', now() - interval '2 days'),
  ((:'Z' || 'e2')::uuid, :'B', (:'Z' || '09')::uuid, 'Please cancel BILBY5', '', 'open', 'high', 'billing', '{"kind": "cancellation", "source": "business_settings"}', now() - interval '3 days'),
  ((:'Z' || 'e3')::uuid, :'A', (:'Z' || '22')::uuid, 'Opened for them DINGO2', 'DINGO2 in the description', 'open', 'normal', 'other', '{}', now() - interval '1 day');
insert into public.platform_alerts (id, kind, severity, business_id, title, detail, meta, dedupe_key, status, first_seen_at, last_seen_at) values
  ((:'Z' || 'f1')::uuid, 'support_urgent_ticket', 'urgent', :'A', 'Urgent support request', 'Maple Test Salon: Old words BILBY5 before the change', jsonb_build_object('ticket_id', :'Z' || 'e1'), :'Z' || 'e1', 'open', now() - interval '2 days', now() - interval '2 days'),
  ((:'Z' || 'f2')::uuid, 'support_cancellation_request', 'urgent', :'B', 'A business asked to cancel', 'Birch Test Salon: Please cancel BILBY5', jsonb_build_object('ticket_id', :'Z' || 'e2'), :'Z' || 'e2', 'acknowledged', now() - interval '3 days', now() - interval '3 days'),
  ((:'Z' || 'f3')::uuid, 'provider_down', 'urgent', null, 'Telnyx is not responding', 'Two checks in a row failed', '{}', 'telnyx', 'open', now() - interval '3 hours', now() - interval '3 hours'),
  ((:'Z' || 'f4')::uuid, 'queue_backlog', 'warning', null, 'Messages are waiting', '12 messages have waited more than 10 minutes', '{}', 'messages', 'open', now() - interval '2 hours', now() - interval '2 hours');
-- the audit record of those tickets, as zella_business_request and the admin's ticket_create write it
insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data, created_at) values
  (:'A', (:'Z' || '01')::uuid, 'business.request_issue', 'support_ticket', (:'Z' || 'e1')::uuid, '{"subject": "Old words BILBY5 before the change"}', now() - interval '2 days'),
  (:'A', (:'Z' || '22')::uuid, 'ticket.created', 'support_ticket', (:'Z' || 'e3')::uuid, '{"subject": "Opened for them DINGO2"}', now() - interval '1 day');
set session_replication_role = origin;
