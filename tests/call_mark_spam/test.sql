-- Mark as spam and Not spam on a call, as each person may. Everything is rolled back; made up people and 555 numbers.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) select ('cb110000-0000-4000-8000-00000000000' || n)::uuid, 'p' || n || '@spam.test', now() from generate_series(1, 6) n;
insert into public.profiles (id) select id from auth.users where email like '%@spam.test' on conflict do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) select ('cb110000-0000-4000-8000-0000000000' || b)::uuid, 'Spam ' || b, 'America/New_York', true, 'active', (select id from public.industries where slug = 'plumbing') from unnest(array['a1', 'b1']) b;
insert into public.business_members (business_id, user_id, role, status) select 'cb110000-0000-4000-8000-0000000000a1', ('cb110000-0000-4000-8000-00000000000' || n)::uuid, r, 'active' from unnest(array['owner', 'admin', 'manager', 'staff', 'viewer']) with ordinality x(r, n);
insert into public.business_members (business_id, user_id, role, status) values ('cb110000-0000-4000-8000-0000000000b1', 'cb110000-0000-4000-8000-000000000006', 'owner', 'active');
insert into public.business_modules (business_id, module_id, enabled) select b.id, im.id, true from public.businesses b join public.industry_modules im on im.industry_id = b.industry_id and im.slug = 'calls' where b.id::text like 'cb110000%'
  on conflict (business_id, module_id) do update set enabled = true;
-- (a statement can't see what its own function call changed: the marks run first)
\set A '''cb110000-0000-4000-8000-0000000000a1'''
-- c1 missed; c2 the same sender the same day, booked; c3 and c4 hidden numbers; c5 waits for a person; c6 still under way; c7 outgoing; c8 another day
insert into public.calls (id, business_id, direction, status, from_number, created_at, ended_at, outcome, outcome_note, outcome_at, ai_handled)
select ('cb110000-0000-4000-8000-0000000000' || c)::uuid, :A, d, st, num, at, e, o, n, case when o is not null then at end, true from (values
 ('c1', 'inbound', 'missed', '+15555550101', timestamptz '2026-12-10 12:00+00', timestamptz '2026-12-10 12:01+00', null, null),
 ('c2', 'inbound', 'completed', '(555) 555-0101', '2026-12-10 13:00+00', '2026-12-10 13:02+00', 'booked', 'Friday'),
 ('c3', 'inbound', 'completed', null, '2026-12-10 14:00+00', '2026-12-10 14:02+00', null, null), ('c4', 'inbound', 'completed', null, '2026-12-10 15:00+00', '2026-12-10 15:02+00', null, null),
 ('c5', 'inbound', 'completed', '+15555550105', '2026-12-10 16:00+00', '2026-12-10 16:02+00', null, null), ('c6', 'inbound', 'answered', '+15555550106', '2026-12-10 17:00+00', null, null, null),
 ('c7', 'outbound', 'completed', '+15555550107', '2026-12-10 18:00+00', '2026-12-10 18:02+00', null, null), ('c8', 'inbound', 'missed', '+15555550101', '2026-12-12 12:00+00', '2026-12-12 12:01+00', null, null)) x(c, d, st, num, at, e, o, n);
update public.calls set needs_human = true, escalation_reason = 'asked_for_person', escalated_at = now() where id = 'cb110000-0000-4000-8000-0000000000c5';
delete from public.spam_incident_events where business_id = :A; delete from public.spam_incidents where business_id = :A;   -- only what the function makes is counted
create function pg_temp.c(k text) returns uuid language sql as $$ select ('cb110000-0000-4000-8000-0000000000' || k)::uuid $$;
create function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub', 'cb110000-0000-4000-8000-00000000000' || n, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.is(what text, got text, want text) returns text language plpgsql as $$ begin if got is distinct from want then raise exception '%: got %, expected %', what, got, want; end if; return 'PASS ' || what; end $$;
create function pg_temp.t(q text) returns text language plpgsql as $$ begin execute q; return 'allowed'; exception when others then return sqlerrm; end $$;
create function pg_temp.mark(k text, s boolean) returns text language plpgsql as $$ declare r jsonb; begin r := public.zella_call_mark_spam(pg_temp.c(k), s); return (r ->> 'changed') || ' ' || (r ->> 'callbacks_canceled'); exception when others then return sqlerrm; end $$;
create function pg_temp.open(k text) returns text language sql security definer as $$ select count(*)::text from public.callbacks where call_id = pg_temp.c(k) and status not in ('completed', 'cancelled') $$;
create function pg_temp.all_open() returns text language sql security definer as $$ select count(*)::text from public.callbacks where business_id = 'cb110000-0000-4000-8000-0000000000a1' and status not in ('completed', 'cancelled') $$;
create function pg_temp.sent() returns text language sql security definer as $$ select (select count(*) from public.callbacks) || ' ' || (select count(*) from public.followup_tasks) || ' ' || (select count(*) from public.sms_messages) || ' ' || (select count(*) from public.email_messages) || ' ' || (select count(*) from public.calls) $$;
-- two missed calls from one number share one callback, kept on the later one (c8); a person added one of their own for c8's caller too
insert into public.callbacks (id, business_id, call_id, reason, status, contact_number, due_at, created_by) values
 ('cb110000-0000-4000-8000-0000000000e1', :A, pg_temp.c('c8'), 'requested', 'scheduled', '+15555550101', now() + interval '1 day', 'staff');
create function pg_temp.auto() returns text language sql security definer as $$ select count(*)::text from public.callbacks where business_id = 'cb110000-0000-4000-8000-0000000000a1' and public.zella_digits(contact_number) = '5555550101' and created_by <> 'staff' and status not in ('completed', 'cancelled') $$;
-- one phone, two people (D-235): c9 missed from it, with its automatic callback; Kid asked by web form, and somebody asked for a call back, on the same number
insert into public.customers (id, business_id, first_name, phone, source) values ('cb110000-0000-4000-8000-0000000000f1', :A, 'Kid', '+15555550109', 'website');
insert into public.calls (id, business_id, direction, status, from_number, created_at, ended_at, ai_handled) values (pg_temp.c('c9'), :A, 'inbound', 'missed', '+15555550109', '2026-12-11 12:00+00', '2026-12-11 12:01+00', true);
delete from public.callbacks where business_id = :A and contact_number = '+15555550109';
update public.calls set customer_id = null where id = pg_temp.c('c9');
insert into public.callbacks (id, business_id, customer_id, call_id, reason, status, contact_number, due_at, created_by) values
 ('cb110000-0000-4000-8000-0000000000e2', :A, null, pg_temp.c('c9'), 'missed_call', 'scheduled', '+15555550109', now() + interval '1 hour', 'ai'),
 ('cb110000-0000-4000-8000-0000000000e3', :A, 'cb110000-0000-4000-8000-0000000000f1', null, 'new_lead', 'scheduled', '+15555550109', now() + interval '1 hour', 'system'),
 ('cb110000-0000-4000-8000-0000000000e4', :A, null, null, 'requested', 'scheduled', '+15555550109', now() + interval '1 hour', 'ai');
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;
select pg_temp.me(1) \gset
select pg_temp.is('the two missed calls share one automatic callback before', pg_temp.auto(), '1');
select pg_temp.me(4) \gset
select pg_temp.is('staff may not', pg_temp.mark('c1', true) || ' ' || pg_temp.mark('c1', false), 'NOT_ALLOWED NOT_ALLOWED');
select pg_temp.me(5) \gset
select pg_temp.is('a viewer may not', pg_temp.mark('c1', true), 'NOT_ALLOWED');
select pg_temp.me(6) \gset
select pg_temp.is('another business''s owner may not, and learns nothing: a call that isn''t there answers the same', pg_temp.mark('c1', true) || ' ' || pg_temp.t('select public.zella_call_mark_spam(''cb110000-0000-4000-8000-0000000000ff'', true)'), 'NOT_ALLOWED NOT_ALLOWED');
select pg_temp.is('nothing changed for any of them', pg_temp.auto(), '1');
select pg_temp.me(3) \gset
select pg_temp.sent() before \gset
select pg_temp.is('a manager marks the first, and the shared automatic callback is canceled', pg_temp.mark('c1', true) || ' ' || pg_temp.auto(), 'true 1 0');
select pg_temp.is('the outcome is Spam, and the incident is confirmed and linked to the call', (select outcome from public.calls where id = pg_temp.c('c1')) || ' ' ||
  (select i.status || ' ' || i.channel || ' ' || (i.last_source_id = pg_temp.c('c1')) from public.spam_incidents i join public.spam_incident_events e on e.incident_id = i.id and e.source_id = pg_temp.c('c1')), 'spam confirmed_spam call true');
select pg_temp.is('the callback says why', (select outcome || ' ' || (note like '%marked as spam%') from public.callbacks where business_id = :A and outcome = 'marked_spam'), 'marked_spam true');
select pg_temp.is('the same sender is not blocked by it', (select count(*)::text from public.spam_list_entries where business_id = :A), '0');
select pg_temp.is('marking it again changes nothing', pg_temp.mark('c1', true), 'false 0');
select pg_temp.mark('c2', true) m0 \gset
select pg_temp.is('the sender''s other call that day joins the same incident', :'m0' || ' ' || (select count(*) || ' ' || max(occurrences) from public.spam_incidents where sender = '5555550101'), 'true 0 1 2');
select pg_temp.me(2) \gset
select pg_temp.mark('c3', true) m0 \gset
select pg_temp.mark('c4', true) m1 \gset
select pg_temp.is('an Admin marks hidden numbers: each its own incident', :'m0' || ' ' || :'m1' || ' ' || (select count(*) from public.spam_incidents where sender = 'unknown'), 'true 0 true 0 2');
select pg_temp.mark('c5', true) m0 \gset
select pg_temp.is('a caller waiting for a person no longer waits', :'m0' || ' ' || (select (escalation_resolved_at is not null)::text || ' ' || (escalation_resolved_by = auth.uid()) from public.calls where id = pg_temp.c('c5')), 'true 2 true true');
select pg_temp.is('a call under way, one we made and a missing answer are refused', pg_temp.mark('c6', true) || ' ' || pg_temp.mark('c7', true) || ' ' || pg_temp.mark('c1', null), 'CALL_IN_PROGRESS NOT_INBOUND BAD_INPUT');
select pg_temp.is('a callback a person added for another call stays', (select status from public.callbacks where id = 'cb110000-0000-4000-8000-0000000000e1'), 'scheduled');
select pg_temp.mark('c9', true) m0 \gset
select pg_temp.is('two people on one phone: only the spam call''s own callback is canceled, not what somebody else asked for', :'m0' || ' ' ||
  (select string_agg(right(id::text, 2) || ' ' || status, ', ' order by id) from public.callbacks where contact_number = '+15555550109'), 'true 1 e2 cancelled, e3 scheduled, e4 scheduled');
select pg_temp.is('marking started nothing: no new callback, follow up, text, email or call', pg_temp.sent(), :'before');
select pg_temp.me(1) \gset
select pg_temp.all_open() open \gset
select pg_temp.mark('c2', false) m0 \gset
select pg_temp.is('Not spam: the outcome from before comes back', :'m0' || ' ' || (select outcome || ' ' || outcome_note || ' ' || (metadata ? 'before_spam') || ' ' || (outcome_at is not null) from public.calls where id = pg_temp.c('c2')), 'true 0 booked Friday false true');
select pg_temp.mark('c1', false) m0 \gset
select pg_temp.is('and one without an outcome has none again', :'m0' || ' ' || coalesce((select outcome from public.calls where id = pg_temp.c('c1')), 'none') || ' ' || (select status from public.spam_incidents where sender = '5555550101'), 'true 0 none false_positive');
select pg_temp.is('Not spam opens no callback again and starts nothing', pg_temp.all_open() || ' ' || pg_temp.open('c1') || ' ' || pg_temp.sent(), :'open' || ' 0 ' || :'before');
select pg_temp.is('again: nothing', pg_temp.mark('c1', false), 'false 0');
select pg_temp.is('a call that was never spam: nothing', pg_temp.mark('c8', false), 'false 0');
select pg_temp.mark('c1', true) m0 \gset
select pg_temp.is('it can be marked again after', :'m0' || ' ' || (select status from public.spam_incidents where sender = '5555550101'), 'true 0 confirmed_spam');
reset role;
select pg_temp.is('every change is in the audit log with who made it', (select string_agg(action || ':' || right(user_id::text, 1) || ':' || right(entity_id::text, 2), ' ' order by created_at, ctid) from public.audit_logs where business_id = :A and action like 'call.marked%'),
  'call.marked_spam:3:c1 call.marked_spam:3:c2 call.marked_spam:2:c3 call.marked_spam:2:c4 call.marked_spam:2:c5 call.marked_spam:2:c9 call.marked_not_spam:1:c2 call.marked_not_spam:1:c1 call.marked_spam:1:c1');
select pg_temp.is('nobody is alerted about what a person decided', (select count(*)::text from public.staff_notifications where business_id = :A and kind like 'spam%'), '0');
select pg_temp.is('signed out: refused', has_function_privilege('anon', 'public.zella_call_mark_spam(uuid,boolean)', 'execute')::text, 'false');
rollback;
