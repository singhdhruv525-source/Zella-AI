-- Made up people, businesses, leads, calendar syncs, reviews and connections for tests/integrations_page/run.sh (SEC-4): an isolated test database only (QA-1).
-- Variables: Z (id prefix), U (user id prefix).
-- Businesses: A Example Salon (America/Los_Angeles, everything), B Example Clinic (Asia/Kolkata, its own), C Example Studio (nothing at all),
--   P Example Diner (its plan payment failed), and seven more that only name a CRM: d1 (cancelled), e1, f1, a2, a3, a6, a4 (a blank).
-- People: 01 A's owner, 02 Admin (has a second step), 03 manager, 04 staff, 05 viewer, 06 left, 07 Zella Voice admin who sees businesses and not
--   Support, 08 C's owner, 09 B's owner (has a second step), 10 Zella Voice admin who sees neither, 11 P's owner, 12 Zella Voice admin who sees
--   businesses and Support (support.manage).
\set ON_ERROR_STOP on
set client_min_messages = warning;
select :'Z' || 'a1' as "A", :'Z' || 'b1' as "B", :'Z' || 'c1' as "C", :'Z' || 'a5' as "P" \gset
select (now() at time zone 'America/Los_Angeles')::date as "TA", (now() at time zone 'Asia/Kolkata')::date as "TB" \gset
create schema if not exists zip;
-- a moment on a business's own clock: n days before its today, at that time
create or replace function zip.la(p_days integer, p_time time) returns timestamptz language sql stable as $$ select (((now() at time zone 'America/Los_Angeles')::date - p_days) + p_time) at time zone 'America/Los_Angeles' $$;
create or replace function zip.ko(p_days integer, p_time time) returns timestamptz language sql stable as $$ select (((now() at time zone 'Asia/Kolkata')::date - p_days) + p_time) at time zone 'Asia/Kolkata' $$;

set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select (:'U' || lpad(n::text, 2, '0'))::uuid, 'member' || n || '@integrations.test', now() from generate_series(1, 12) n;
insert into public.profiles (id, first_name, last_name, phone) select (:'U' || lpad(n::text, 2, '0'))::uuid, 'Member' || n, 'Testperson' || n, '+1555555' || lpad((100 + n)::text, 4, '0') from generate_series(1, 12) n;
insert into auth.mfa_factors (user_id, friendly_name, factor_type, status) values ((:'U' || '02')::uuid, 'Test code', 'totp', 'verified'), ((:'U' || '09')::uuid, 'Test code', 'totp', 'verified');
insert into public.businesses (id, name, timezone, is_active, onboarding_status, country, cancelled_at, setup_data) values
  (:'A', 'Example Salon', 'America/Los_Angeles', true, 'active', 'US', null, '{"review_link": "https://reviews.example.test/salon"}'),
  (:'B', 'Example Clinic', 'Asia/Kolkata', true, 'active', 'IN', null, '{"other_crm": "HubSpot"}'),
  (:'C', 'Example Studio', 'America/New_York', true, 'active', 'US', null, '{}'),
  (:'P', 'Example Diner', 'America/Chicago', true, 'active', 'US', null, '{"other_crm": "Square"}'),
  ((:'Z' || 'd1')::uuid, 'Example Garage', 'America/Chicago', false, 'active', 'US', now() - interval '3 days', '{"other_crm": "Jobber"}'),   -- cancelled: not counted
  ((:'Z' || 'e1')::uuid, 'Example Bakery', 'America/Chicago', true, 'active', 'US', null, '{"other_crm": "hubspot"}'),
  ((:'Z' || 'f1')::uuid, 'Example Florist', 'America/Chicago', true, 'active', 'US', null, '{"other_crm": "  HubSpot "}'),
  ((:'Z' || 'a2')::uuid, 'Example Plumbing', 'America/Chicago', true, 'active', 'US', null, '{"other_crm": "Jobber"}'),
  ((:'Z' || 'a3')::uuid, 'Example Dental', 'America/Chicago', true, 'active', 'US', null, '{"other_crm": "SQUARE"}'),
  ((:'Z' || 'a6')::uuid, 'Example Bistro', 'America/Chicago', true, 'active', 'US', null, '{"other_crm": "Square"}'),
  ((:'Z' || 'a4')::uuid, 'Example Gym', 'America/Chicago', true, 'active', 'US', null, '{"other_crm": "   "}');                              -- blank: no name
insert into public.business_members (business_id, user_id, role, status) values
  (:'A', (:'U' || '01')::uuid, 'owner', 'active'), (:'A', (:'U' || '02')::uuid, 'admin', 'active'), (:'A', (:'U' || '03')::uuid, 'manager', 'active'),
  (:'A', (:'U' || '04')::uuid, 'staff', 'active'), (:'A', (:'U' || '05')::uuid, 'viewer', 'active'), (:'A', (:'U' || '06')::uuid, 'admin', 'suspended'),
  (:'C', (:'U' || '08')::uuid, 'owner', 'active'), (:'B', (:'U' || '09')::uuid, 'owner', 'active'), (:'P', (:'U' || '11')::uuid, 'owner', 'active');
insert into public.platform_admins (user_id, role, is_active) values ((:'U' || '07')::uuid, 'support_admin', true), ((:'U' || '10')::uuid, 'security_admin', true),
  ((:'U' || '12')::uuid, 'platform_operations', true);
-- the roles' permissions are made up for this test: 07 sees businesses only, 12 businesses and Support, 10 neither
delete from public.platform_role_permissions where role in ('support_admin', 'security_admin', 'platform_operations');
insert into public.platform_role_permissions (role, permission) values ('support_admin', 'businesses.view'), ('security_admin', 'security.view'),
  ('platform_operations', 'businesses.view'), ('platform_operations', 'support.manage');
-- P's plan payment failed an hour ago
insert into public.subscriptions (business_id, status, past_due_since) values (:'P', 'past_due', now() - interval '1 hour');

-- customers: their names, numbers and addresses must never be in an answer
insert into public.customers (id, business_id, first_name, last_name, phone, email, source, lead_stage) values
  ((:'Z' || '11')::uuid, :'A', 'Mia', 'Sampleton', '+15555550141', 'mia@customers.test', 'website', 'new'),
  ((:'Z' || '12')::uuid, :'A', 'Noah', 'Fakename', '+15555550142', 'noah@customers.test', 'google_ads', 'new'),
  ((:'Z' || '13')::uuid, :'B', 'Priya', 'Madeup', '+15555550143', 'priya@customers.test', 'instagram', 'new');

-- leads. A: 4 from the website form, 3 from Google Ads, 2 from the chat box, 2 from Facebook and Instagram = 11 in its 30 days
insert into public.lead_submissions (business_id, kind, channel, status, customer_id, summary, created_at) values
  (:'A', 'contact', 'website', 'accepted', (:'Z' || '11')::uuid, 'Contact form: Mia Sampleton asks about highlights, call +15555550141 or mia@customers.test', zip.la(29, '00:10')),   -- the first ten minutes of the 30 days
  (:'A', 'contact', 'website', 'accepted', (:'Z' || '11')::uuid, 'Contact form: ten minutes too early', zip.la(30, '23:50')),                                                      -- the day before them: not counted
  (:'A', 'quote_request', 'website', 'accepted', null, 'Quote request', zip.la(5, '10:00')),
  (:'A', 'quote_request', 'website', 'accepted', null, 'Quote request', zip.la(5, '15:00')),
  (:'A', 'contact', 'website', 'accepted', (:'Z' || '11')::uuid, 'Contact form', zip.la(1, '09:00')),
  (:'A', 'contact', 'website_chat', 'accepted', null, 'Chat', zip.la(3, '11:00')),
  (:'A', 'contact', 'website_chat', 'accepted', null, 'Chat', zip.la(3, '12:00')),
  (:'A', 'google_lead_form', 'google_ads', 'accepted', (:'Z' || '12')::uuid, 'Google Ads lead form: Noah Fakename', zip.la(2, '08:00')),
  (:'A', 'google_lead_form', 'google_ads', 'accepted', null, 'Google Ads lead form', zip.la(10, '13:00')),
  (:'A', 'google_lead_form', 'google_ads', 'accepted', null, 'Google Ads lead form', zip.la(10, '14:00')),
  (:'A', 'social_lead', 'facebook', 'accepted', null, null, zip.la(4, '10:00')),
  (:'A', 'social_lead', 'instagram', 'accepted', null, null, zip.la(4, '10:30')),
  -- never counted: not accepted, or a source that is no connection
  (:'A', 'contact', 'website', 'spam', null, null, zip.la(1, '10:00')),
  (:'A', 'contact', 'website', 'duplicate', (:'Z' || '11')::uuid, null, zip.la(1, '10:05')),
  (:'A', 'google_lead_form', 'google_ads', 'rate_limited', null, null, zip.la(1, '10:10')),
  (:'A', 'contact', 'referral', 'accepted', null, 'A referral', zip.la(1, '10:15')),
  -- B, on its own clock: the same two edges the other way round (20 minutes into its 30 days is still the day before in UTC)
  (:'B', 'social_lead', 'instagram', 'accepted', (:'Z' || '13')::uuid, 'Instagram lead form: Priya Madeup', zip.ko(29, '00:20')),
  (:'B', 'contact', 'website', 'accepted', null, 'Contact form', zip.ko(30, '23:40'));

-- calendars. A: Google, connected 20 days ago, synced yesterday at 6:30 PM; its Outlook was disconnected (a later time there is no sync of this business now)
insert into public.calendar_connections (id, business_id, provider, status, account_email, connected_at, last_pushed_at, last_pulled_at, last_error) values
  ((:'Z' || '21')::uuid, :'A', 'google', 'active', 'calendar@salon.test', zip.la(20, '09:00'), zip.la(1, '16:00'), zip.la(1, '18:30'), null),
  ((:'Z' || '22')::uuid, :'A', 'outlook', 'disconnected', 'old@salon.test', zip.la(60, '09:00'), zip.la(1, '20:00'), null, null),
  -- B: Outlook, connected 10 days ago, its sign in ended two days ago; the provider's own words must never be shown
  ((:'Z' || '23')::uuid, :'B', 'outlook', 'error', 'calendar@clinic.test', zip.ko(10, '09:00'), zip.ko(4, '12:00'), null, 'invalid_grant: Token has been expired or revoked.');
insert into public.staff_notifications (business_id, kind, severity, title, created_at) values
  (:'B', 'calendar_disconnected', 'urgent', 'Reconnect your calendar', zip.ko(2, '08:00')),
  (:'B', 'calendar_disconnected', 'urgent', 'Reconnect your calendar', zip.ko(12, '08:00')),   -- an earlier time it ended, before it was connected again
  (:'A', 'calendar_disconnected', 'urgent', 'Reconnect your calendar', zip.la(25, '08:00'));   -- A's calendar is connected now: no line
-- what was copied to A's calendar. Yesterday: two appointments for the first time, one of them changed later, one removed, one that failed.
-- Eight days ago: one for the first time, and one that had been copied to the calendar before this one was connected (a change)
insert into public.calendar_sync_queue (business_id, appointment_id, action, status, completed_at) values
  (:'A', (:'Z' || '31')::uuid, 'upsert', 'done', zip.la(1, '15:00')), (:'A', (:'Z' || '32')::uuid, 'upsert', 'done', zip.la(1, '16:00')),
  (:'A', (:'Z' || '31')::uuid, 'upsert', 'done', zip.la(1, '17:00')), (:'A', (:'Z' || '33')::uuid, 'delete', 'done', zip.la(1, '17:30')),
  (:'A', (:'Z' || '34')::uuid, 'upsert', 'failed', zip.la(1, '17:45')),
  (:'A', (:'Z' || '35')::uuid, 'upsert', 'done', zip.la(21, '10:00')), (:'A', (:'Z' || '35')::uuid, 'upsert', 'done', zip.la(8, '10:00')),
  (:'A', (:'Z' || '36')::uuid, 'upsert', 'done', zip.la(8, '11:00'));

-- other records. Only lead ads on Facebook and Instagram and the store are the page's; messaging and anything unknown are not
insert into public.integrations (business_id, provider, integration_type, status, account_email, last_synced_at, error_message, created_at) values
  (:'A', 'shopify', 'store', 'active', 'store@salon.test', zip.la(2, '12:00'), null, zip.la(14, '10:00')),
  (:'A', 'meta_lead_ads', 'lead_source', 'active', null, null, null, zip.la(6, '10:00')),
  (:'A', 'meta_whatsapp', 'messaging', 'active', null, zip.la(1, '23:00'), null, zip.la(6, '11:00')),
  (:'A', 'zapier', 'other', 'active', null, zip.la(1, '22:00'), 'provider said: 401 Unauthorized', zip.la(6, '12:00'));
insert into public.website_forms (business_id, name, allowed_origins, created_at) values (:'A', 'Website', '{https://www.salon.test}', zip.la(18, '10:00'));

-- reviews. A: one 5 star two days ago, two a week ago, one 1 star nine days ago; a typed in one from another site and an old one are not lines
insert into public.reviews (business_id, provider, external_id, author_name, rating, body, reviewed_at, created_at) values
  (:'A', 'google', 'ip-a-1', 'Ana Reviewer', 5, 'Loved it', zip.la(2, '19:00'), zip.la(2, '19:30')),
  (:'A', 'google', 'ip-a-2', 'Ben Reviewer', 4, 'Good', zip.la(7, '09:00'), zip.la(7, '09:30')),
  (:'A', 'google', 'ip-a-3', 'Cal Reviewer', 1, 'Bad', zip.la(7, '10:00'), zip.la(7, '10:30')),
  (:'A', 'google', 'ip-a-4', 'Dee Reviewer', 1, 'Worse', zip.la(9, '10:00'), zip.la(9, '10:30')),
  (:'A', 'manual', 'ip-a-5', 'Eve Reviewer', 5, 'From another site', zip.la(1, '21:00'), zip.la(1, '21:30')),
  (:'A', 'google', 'ip-a-6', 'Fay Reviewer', 5, 'Long ago', zip.la(40, '10:00'), zip.la(1, '21:40')),
  (:'B', 'google', 'ip-b-1', 'Gus Reviewer', 1, 'Poor', zip.ko(3, '10:00'), zip.ko(3, '10:30'));

-- the audit record of connections made and ended, as the functions that make them write it
insert into public.audit_logs (business_id, user_id, action, entity_type, old_data, new_data, created_at) values
  (:'A', (:'U' || '01')::uuid, 'calendar_connected', 'calendar_connection', null, '{"provider": "google", "account": "calendar@salon.test"}', zip.la(20, '09:00')),
  (:'A', (:'U' || '01')::uuid, 'calendar_disconnected', 'calendar_connection', '{"provider": "outlook", "account": "old@salon.test"}', null, zip.la(20, '08:55')),
  (:'A', (:'U' || '01')::uuid, 'business_email.mailbox_connected', 'business', '{}', '{"route": "mailbox", "mailbox_provider": "gmail", "mailbox_account": "hello@salon.test"}', zip.la(15, '10:00')),
  (:'A', (:'U' || '01')::uuid, 'business_email.disconnected', 'business', '{"route": "domain", "domain": "salon.test"}', '{"route": "fallback"}', zip.la(16, '10:00')),
  (:'A', (:'U' || '01')::uuid, 'google_profile.connected', 'google_profile_connection', null, '{"google_email": "o***@salon.test", "reconnect": false}', zip.la(12, '10:00')),
  (:'A', (:'U' || '01')::uuid, 'google_lead_key_created', 'business', null, '{"hint": "ab12"}', zip.la(11, '10:00')),
  (:'A', (:'U' || '01')::uuid, 'google_lead_key_created', 'business', null, '{"hint": "cd34", "replaced_hint": "ab12"}', zip.la(3, '09:00')),   -- a key replaced: no new connection
  (:'A', (:'U' || '01')::uuid, 'store_connected', 'integration', null, '{"provider": "shopify", "shop": "salon.myshopify.test"}', zip.la(14, '10:00')),
  (:'A', (:'U' || '01')::uuid, 'integration.remove', 'integration', '{"status": "active", "provider": "meta_whatsapp"}', '{"status": "disconnected", "provider": "meta_whatsapp"}', zip.la(2, '10:00')),
  (:'A', (:'U' || '01')::uuid, 'integration.off', 'integration', '{"status": "active", "provider": "shopify"}', '{"status": "inactive", "provider": "shopify"}', zip.la(1, '11:00')),
  (:'A', (:'U' || '01')::uuid, 'review_link_changed', 'business', null, '{"set": true}', zip.la(1, '12:00')),
  (:'A', (:'U' || '01')::uuid, 'calendar_connected', 'calendar_connection', null, '{"provider": "outlook"}', zip.la(31, '09:00')),                -- before the 30 days
  (:'B', (:'U' || '09')::uuid, 'business_email.domain_verified', 'business', '{"domain": "clinic.test", "domain_status": "pending"}', '{"domain": "clinic.test", "domain_status": "verified"}', zip.ko(20, '10:00')),
  (:'B', (:'U' || '09')::uuid, 'business_email.mailbox_connected', 'business', '{}', '{"route": "mailbox", "mailbox_provider": "outlook", "mailbox_account": "hello@clinic.test"}', zip.ko(19, '10:00')),
  (:'B', (:'U' || '09')::uuid, 'business_email.disconnected', 'business', '{"route": "mailbox", "mailbox_provider": "outlook", "mailbox_account": "hello@clinic.test"}', '{"route": "fallback"}', zip.ko(18, '10:00')),
  (:'B', (:'U' || '09')::uuid, 'integration.remove', 'integration', '{"status": "active", "provider": "Facebook"}', '{"status": "disconnected", "provider": "Facebook"}', zip.ko(15, '10:00')),
  (:'B', (:'U' || '09')::uuid, 'google_lead_key_revoked', 'business', null, null, zip.ko(14, '10:00')),
  (:'B', (:'U' || '09')::uuid, 'store_disconnected', 'integration', '{"provider": "shopify", "shop": "clinic.myshopify.test"}', null, zip.ko(13, '10:00')),
  (:'B', (:'U' || '09')::uuid, 'google_profile.disconnected', 'google_profile_connection', null, '{"google_email": "o***@clinic.test"}', zip.ko(12, '10:00'));
set session_replication_role = origin;
