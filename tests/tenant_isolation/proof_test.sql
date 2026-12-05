-- Tenant isolation audit: cross-business proof cases (docs/TENANT_ISOLATION_AUDIT.md).
--
-- KNOWN FAILURES. Each case asserts the TARGET behavior from the owner's brief (TEN-3, TEN-5, TEN-11, TEN-12, TEN-13):
-- Business A's event or actor combined with Business B's record must be refused. Each case that fails today is a
-- finding of the audit, printed as "KNOWN FAIL <finding>". It is not part of green CI; a fix group turns its cases
-- into "PASS" and moves them into its own test. Runs only on the isolated Postgres (tests/tenant_isolation/run.sh).
-- Test data uses fake values only (SEC-4). Everything runs in one transaction that is rolled back.
\set ON_ERROR_STOP on
begin;
create temp table zti_result (finding text, passed boolean, detail text) on commit drop;
grant all on zti_result to authenticated, service_role;

-- Two businesses, A and B, each with an owner and a manager; a customer, a call, an appointment and a number each.
insert into public.industries (id, name, slug) values ('7a000000-0000-4000-8000-000000000001', 'Tenant audit industry', 'zti-audit') on conflict do nothing;
insert into auth.users (id, email, email_confirmed_at) values
 ('7a000000-0000-4000-8000-0000000000a1', 'owner-a@example.com', now()), ('7a000000-0000-4000-8000-0000000000a2', 'manager-a@example.com', now()),
 ('7a000000-0000-4000-8000-0000000000b1', 'owner-b@example.com', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('7a000000-0000-4000-8000-00000000000a', 'Business A', 'UTC', true, 'active', '7a000000-0000-4000-8000-000000000001'),
 ('7a000000-0000-4000-8000-00000000000b', 'Business B', 'UTC', true, 'active', '7a000000-0000-4000-8000-000000000001');
insert into public.business_members (business_id, user_id, role, status) values
 ('7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000a1', 'owner', 'active'),
 ('7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000a2', 'manager', 'active'),
 ('7a000000-0000-4000-8000-00000000000b', '7a000000-0000-4000-8000-0000000000b1', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
 ('7a000000-0000-4000-8000-0000000000ca', '7a000000-0000-4000-8000-00000000000a', 'Ann', '+15555550101'),
 ('7a000000-0000-4000-8000-0000000000cb', '7a000000-0000-4000-8000-00000000000b', 'Bea', '+15555550102');
insert into public.calls (id, business_id, direction, status, from_number) values
 ('7a000000-0000-4000-8000-0000000001ca', '7a000000-0000-4000-8000-00000000000a', 'inbound', 'completed', '+15555550101'),
 ('7a000000-0000-4000-8000-0000000001cb', '7a000000-0000-4000-8000-00000000000b', 'inbound', 'completed', '+15555550102');
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time) values
 ('7a000000-0000-4000-8000-0000000002ca', '7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000ca', 'Visit A', now() + interval '2 days', now() + interval '2 days 1 hour'),
 ('7a000000-0000-4000-8000-0000000002cb', '7a000000-0000-4000-8000-00000000000b', '7a000000-0000-4000-8000-0000000000cb', 'Visit B', now() + interval '2 days', now() + interval '2 days 1 hour');
insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, status) values
 ('7a000000-0000-4000-8000-00000000000a', '+15555550110', 'zti-vapi-a', 'active'),
 ('7a000000-0000-4000-8000-00000000000b', '+15555550120', 'zti-vapi-b', 'active');
-- Business B's private record (no customer on it) and B's spam incident; A's record type for the record suggestion.
insert into public.crm_record_types (business_id, key, singular, plural, statuses, appointment_link) values
 ('7a000000-0000-4000-8000-00000000000a', 'pets', 'Pet', 'Pets', '["active"]', true),
 ('7a000000-0000-4000-8000-00000000000b', 'pets', 'Pet', 'Pets', '["active"]', true);
insert into public.crm_records (id, business_id, type_key, title, status, customer_id) values
 ('7a000000-0000-4000-8000-0000000003ca', '7a000000-0000-4000-8000-00000000000a', 'pets', 'Rex (A)', 'active', '7a000000-0000-4000-8000-0000000000ca'),
 ('7a000000-0000-4000-8000-0000000003cb', '7a000000-0000-4000-8000-00000000000b', 'pets', 'B PRIVATE RECORD TITLE', 'active', null);
insert into public.spam_incidents (id, business_id, channel, sender, risk_score, risk_level, action, dedupe_key) values
 ('7a000000-0000-4000-8000-0000000004cb', '7a000000-0000-4000-8000-00000000000b', 'call', '+15555550199', 90, 'high', 'blocked', 'zti-incident-b');
insert into public.calendar_connections (id, business_id) values ('7a000000-0000-4000-8000-0000000006cb', '7a000000-0000-4000-8000-00000000000b');
insert into public.knowledge_gaps (id, business_id, question, question_key) values ('7a000000-0000-4000-8000-0000000007cb', '7a000000-0000-4000-8000-00000000000b', 'B question', 'b question');
insert into public.appointment_reminders (id, business_id, appointment_id, customer_id, kind, due_at, status) values
 ('7a000000-0000-4000-8000-0000000005cb', '7a000000-0000-4000-8000-00000000000b', '7a000000-0000-4000-8000-0000000002cb', '7a000000-0000-4000-8000-0000000000cb', 'reminder', now(), 'sending');

-- F-01: a server writer links Business B's callback to Business A's call (TEN-5, TEN-13).
set local role service_role;
do $$ declare v uuid; begin
  v := public.zella_create_callback('7a000000-0000-4000-8000-00000000000b', '+15555550102', 'requested', 'normal', 'zti', null, null,
         '7a000000-0000-4000-8000-0000000001ca', null, 'system', 'missed_call_follow_up');
  insert into zti_result values ('F-01', false, 'B callback ' || v || ' saved with A''s call');
exception when others then insert into zti_result values ('F-01', true, sqlerrm); end $$;

-- F-02: the same writer links Business B's callback to Business A's appointment (no FK at all).
do $$ declare v uuid; begin
  v := public.zella_create_callback('7a000000-0000-4000-8000-00000000000b', '+15555550103', 'appointment_request', 'normal', 'zti', null, null,
         null, '7a000000-0000-4000-8000-0000000002ca', 'system', 'missed_call_follow_up');
  insert into zti_result values ('F-02', false, 'B callback ' || v || ' saved with A''s appointment');
exception when others then insert into zti_result values ('F-02', true, sqlerrm); end $$;

-- F-04: knowledge gaps take a call and a customer of another business (AI path, server writer).
do $$ declare v uuid; begin
  v := public.zella_log_knowledge_gap('7a000000-0000-4000-8000-00000000000b', 'zti question about parking',
         '7a000000-0000-4000-8000-0000000001ca', '7a000000-0000-4000-8000-0000000000ca');
  insert into zti_result values ('F-04', false, 'B knowledge gap ' || v || ' saved with A''s call and A''s customer');
exception when others then insert into zti_result values ('F-04', true, sqlerrm); end $$;

-- F-05: the dispatch boundary takes the destination number from the worker (REQ-AUT-ISO-02).
do $$ declare r jsonb; begin
  r := public.zella_log_outbound_sms('7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000ca',
         '+15555550102', null, 'zti body', 'zti-dedupe-key-1', 'dry_run', '{}');
  insert into zti_result values ('F-05', false, 'A''s text for A''s customer logged to B''s customer number: ' || r::text);
exception when others then insert into zti_result values ('F-05', true, sqlerrm); end $$;

-- F-06: a work item is completed with no claim token or envelope (TEN-13): Business B's reminder, by id alone.
do $$ declare r text; begin
  r := public.zella_complete_reminder('7a000000-0000-4000-8000-0000000005cb', true, null);
  insert into zti_result values ('F-06', false, 'B''s reminder marked ' || r || ' by id alone, no claim token');
exception when others then insert into zti_result values ('F-06', true, sqlerrm); end $$;

-- F-07: an inbound text is bound to the business named by the caller of the function, not to the number it reached.
do $$ begin
  if exists (select 1 from pg_proc where proname = 'zella_handle_inbound_sms_keyword'
               and pg_get_function_identity_arguments(oid) !~ '(p_to|p_receiving|p_number)') then
    insert into zti_result values ('F-07', false, 'zella_handle_inbound_sms_keyword(p_business_id, p_from, p_body): business from the event payload, no receiving number to verify');
  else insert into zti_result values ('F-07', true, 'bound to the receiving number'); end if;
end $$;
do $$ declare r jsonb; begin
  r := public.zella_ingest_event('7a000000-0000-4000-8000-00000000000b', 'message.received', 'telnyx', 'zti-forged-event-1',
         jsonb_build_object('channel', 'sms', 'from', '+15555550102', 'to', '+15555550110', 'body', 'STOP'), null, null, null);
  insert into zti_result values ('F-07', false, 'event for B accepted although its "to" number belongs to A: ' || r::text);
exception when others then insert into zti_result values ('F-07', true, sqlerrm); end $$;

-- F-08: a call whose number belongs to A and whose Vapi phone ID belongs to B goes to B, with no refusal or alert.
do $$ declare v uuid; begin
  v := public.zella_business_for_number('+15555550110', 'zti-vapi-b', null);
  if v is null then insert into zti_result values ('F-08', true, 'conflict refused');
  else insert into zti_result values ('F-08', false, 'conflicting number and phone ID resolved to ' || case when v = '7a000000-0000-4000-8000-00000000000b' then 'Business B' else v::text end); end if;
end $$;
reset role;

-- F-03 (Sev1): a manager of A points A's appointment at B's record through the suggestion column, then reads its title.
set local role authenticated;
do $$ begin perform set_config('request.jwt.claims', '{"sub":"7a000000-0000-4000-8000-0000000000a2","role":"authenticated","aal":"aal2"}', true); end $$;
do $$ declare j jsonb; begin
  update public.appointments set record_suggested_id = '7a000000-0000-4000-8000-0000000003cb' where id = '7a000000-0000-4000-8000-0000000002ca';
  j := public.zella_appointments_needing_record('7a000000-0000-4000-8000-00000000000a', 7);
  if j::text like '%B PRIVATE RECORD TITLE%' then
    insert into zti_result values ('F-03', false, 'A''s manager read B''s record title through the suggestion');
  else insert into zti_result values ('F-03', false, 'link to B''s record saved (title not shown): ' || left(j::text, 200)); end if;
exception when others then insert into zti_result values ('F-03', true, sqlerrm); end $$;

-- F-09 (Sev3): a manager of A links A's spam list entry and timeline row to B's incident.
do $$ declare v uuid; begin
  v := public.zella_spam_list_add('7a000000-0000-4000-8000-00000000000a', 'block', 'call', '+15555550199', 'zti', null, '7a000000-0000-4000-8000-0000000004cb');
  insert into zti_result values ('F-09', false, 'A''s spam entry and incident event saved against B''s incident');
exception when others then insert into zti_result values ('F-09', true, sqlerrm); end $$;

-- F-15 (Sev3): a manager of A saves A's blocked time against B's calendar connection.
do $$ begin
  insert into public.blocked_times (business_id, title, start_time, end_time, connection_id)
  values ('7a000000-0000-4000-8000-00000000000a', 'zti', now() + interval '3 days', now() + interval '3 days 1 hour', '7a000000-0000-4000-8000-0000000006cb');
  insert into zti_result values ('F-15', false, 'A''s blocked time saved with B''s calendar connection');
exception when others then insert into zti_result values ('F-15', true, sqlerrm); end $$;

-- F-16 (Sev3): a manager of A saves a knowledge answer linked to B's question.
do $$ declare v uuid; begin
  insert into public.knowledge_items (business_id, title, answer, status, gap_id)
  values ('7a000000-0000-4000-8000-00000000000a', 'zti', 'zti answer', 'draft', '7a000000-0000-4000-8000-0000000007cb') returning id into v;
  if (select gap_id from public.knowledge_items where id = v) is not null then
    insert into zti_result values ('F-16', false, 'A''s knowledge item saved with B''s question');
  else insert into zti_result values ('F-16', true, 'link cleared'); end if;
exception when others then insert into zti_result values ('F-16', true, sqlerrm); end $$;
reset role;

-- F-10 (schema, TEN-5): every link between two tenant tables has a composite FK with business_id or a guard trigger.
do $$ declare n_single int; n_composite int; begin
  select count(*) filter (where not ('business_id' = any (cols))), count(*) filter (where 'business_id' = any (cols))
    into n_single, n_composite
    from (select array(select attname::text from pg_attribute where attrelid = c.conrelid and attnum = any (c.conkey)) cols
            from pg_constraint c join pg_namespace n on n.oid = c.connamespace
           where c.contype = 'f' and n.nspname = 'public' and c.confrelid <> 'public.businesses'::regclass
             and exists (select 1 from pg_attribute where attrelid = c.conrelid and attname = 'business_id')
             and exists (select 1 from pg_attribute where attrelid = c.confrelid and attname = 'business_id')) f;
  insert into zti_result values ('F-10', n_single = 0, n_single || ' tenant links use a single column FK, ' || n_composite || ' are composite');
end $$;

-- F-11 (TEN-12): unmapped or conflicting provider events have a quarantine table.
do $$ begin
  insert into zti_result values ('F-11', to_regclass('public.quarantined_events') is not null,
    case when to_regclass('public.quarantined_events') is null then 'no quarantined_events table' else 'present' end);
end $$;

select case when passed then 'PASS ' else 'KNOWN FAIL ' end || finding || ': ' || detail from zti_result order by finding;
rollback;
