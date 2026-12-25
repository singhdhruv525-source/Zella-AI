-- Tenant isolation audit: cross-business proof cases (docs/archive/TENANT_ISOLATION_AUDIT.md).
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
-- Two target behaviors, each checked exactly. (1) Most cases pass only on a real tenant refusal, never on an answer or a
-- quiet no-op. (2) A column only the database writes (F-03 record_suggested_id, F-16 knowledge_items.gap_id; the fixes
-- the owner approved, D-169 and the audit) passes when the attempt ran and the column holds exactly the database's own
-- value; the case checks that value, never only that the other business's ID is absent.
-- A case of kind (1) passes only on a real tenant refusal: a check that names the mismatch (23514 or P0001 with a stable code such
-- as TENANT_MISMATCH; never a generic NOT_ALLOWED, which any setup or role failure also raises), a composite business foreign key (23503 on a constraint named <table>_business_<link>_fkey), or,
-- only for a case whose fix is a revoke and whose own control proves the error comes from the protected column or
-- function (p_privilege_ok: F-03 and F-15 first write another column, F-20 checks the function named), a permission
-- error (42501). Any other error (a lost grant, an unrelated check or key, a missing function, a bug in this file) is a
-- failure.
create function public.zti_is_refusal(p_state text, p_msg text, p_privilege_ok boolean default false) returns boolean language sql immutable as $f$
  select (p_state in ('23514', 'P0001')
          and p_msg ~ '^(TENANT_MISMATCH|DESTINATION_MISMATCH|CLAIM_LOST|CLAIM_TOKEN_REQUIRED|INTEGRATION_BUSINESS_MISMATCH|UNKNOWN_BUSINESS|BAD_RECORD)')
      or (p_state = '23503' and p_msg ~ 'foreign key constraint "[a-z0-9_]+_business_[a-z0-9_]+_fkey"' and p_msg !~ '_business_id_fkey"')
      or (p_state = '42501' and p_privilege_ok)
$f$;

-- the helper itself: errors that are not a tenant refusal never pass a case (CodeAnt on #709)
do $$ begin
  assert not public.zti_is_refusal('42501', 'permission denied for function zella_create_callback'), 'a lost grant is not a refusal';
  assert not public.zti_is_refusal('P0001', 'NOT_ALLOWED'), 'a generic denial is not a tenant refusal';
  assert not public.zti_is_refusal('23514', 'new row for relation "callbacks" violates check constraint "callbacks_status_check"'), 'an unrelated check is not a refusal';
  assert not public.zti_is_refusal('23503', 'insert or update on table "callbacks" violates foreign key constraint "callbacks_user_id_fkey"'), 'an unrelated key is not a refusal';
  assert public.zti_is_refusal('23514', 'TENANT_MISMATCH: call_id is not a call of this business'), 'a tenant check is a refusal';
  assert public.zti_is_refusal('23503', 'insert or update on table "callbacks" violates foreign key constraint "callbacks_business_call_fkey"'), 'a composite business key is a refusal';
  assert public.zti_is_refusal('42501', 'permission denied for table blocked_times', true), 'a revoked column, where the fix is a revoke, is a refusal';
end $$;

-- Two businesses, A and B, each with an owner and a manager; a customer, a call, an appointment and a number each.
insert into public.industries (id, name, slug) values ('7a000000-0000-4000-8000-000000000001', 'Tenant audit industry', 'zti-audit') on conflict do nothing;
-- launched where the launch gate exists (zella_industry_launch_gate refuses a business in an industry that isn't)
do $zti$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state') then
    execute $q$update public.industries set launch_state = 'launched' where id = '7a000000-0000-4000-8000-000000000001'$q$;
  end if;
end $zti$;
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
insert into public.integrations (id, business_id, provider, integration_type, status) values
 ('7a000000-0000-4000-8000-0000000008cb', '7a000000-0000-4000-8000-00000000000b', 'shopify', 'store', 'active');

-- F-01: a server writer links Business B's callback to Business A's call (TEN-5, TEN-13).
set local role service_role;
do $$ declare v uuid; begin
  v := public.zella_create_callback('7a000000-0000-4000-8000-00000000000b', '+15555550102', 'requested', 'normal', 'zti', null, null,
         '7a000000-0000-4000-8000-0000000001ca', null, 'system', 'missed_call_follow_up');
  insert into zti_result values ('F-01', false, 'B callback ' || v || ' saved with A''s call');
exception when others then insert into zti_result values ('F-01', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;

-- F-02: the same writer links Business B's callback to Business A's appointment (no FK at all).
do $$ declare v uuid; begin
  v := public.zella_create_callback('7a000000-0000-4000-8000-00000000000b', '+15555550103', 'appointment_request', 'normal', 'zti', null, null,
         null, '7a000000-0000-4000-8000-0000000002ca', 'system', 'missed_call_follow_up');
  insert into zti_result values ('F-02', false, 'B callback ' || v || ' saved with A''s appointment');
exception when others then insert into zti_result values ('F-02', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;

-- F-04: knowledge gaps take a call and a customer of another business (AI path, server writer).
do $$ declare v uuid; begin
  v := public.zella_log_knowledge_gap('7a000000-0000-4000-8000-00000000000b', 'zti question about parking',
         '7a000000-0000-4000-8000-0000000001ca', '7a000000-0000-4000-8000-0000000000ca');
  insert into zti_result values ('F-04', false, 'B knowledge gap ' || v || ' saved with A''s call and A''s customer');
exception when others then insert into zti_result values ('F-04', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;

-- F-05: the dispatch boundary takes the destination number from the worker (REQ-AUT-ISO-02). The body carries the exact
-- stop line (#727, applied 7 Dec 2026), so the probe reaches the destination check and not the stop line check.
do $$ declare r jsonb; begin
  r := public.zella_log_outbound_sms('7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000ca',
         '+15555550102', null, 'zti body. Reply STOP to opt out.', 'zti-dedupe-key-1', 'dry_run', '{}');
  insert into zti_result values ('F-05', false, 'A''s text for A''s customer logged to B''s customer number: ' || r::text);
exception when others then insert into zti_result values ('F-05', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;

-- F-06: a work item is completed with no claim token or envelope (TEN-13): Business B's reminder, by id alone.
do $$ declare r text; begin
  r := public.zella_complete_reminder('7a000000-0000-4000-8000-0000000005cb', true, null);
  insert into zti_result values ('F-06', false, 'B''s reminder marked ' || r || ' by id alone, no claim token');
exception when others then insert into zti_result values ('F-06', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;

-- F-07: an inbound text is bound to the business named by the caller of the function, not to the number it reached.
-- Behavior, not a signature: a STOP from A's customer, handed to the keyword handler as Business B's, with no receiving
-- number. Today B records the opt-out (KNOWN FAIL). The fix binds the text to the number it reached; a fix that takes
-- the handler away from the server role passes only when the refusal names this handler AND the replacement entry
-- point bound to the receiving number works: zella_receive_inbound_sms records a STOP sent to A's number for A, and a
-- STOP to a number no business owns is recorded for no business. A missing or changed handler is a failure until this
-- case is updated to its new form (never a pass by name alone).
do $$ declare r jsonb; v_safe boolean := false; begin
  -- the replacement path, checked first (its writes stay in this rolled back transaction)
  begin
    if to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)') is not null then
      execute 'select public.zella_receive_inbound_sms($1, $2, $3, $4)' using '+15555550110', '+15555550177', 'STOP', 'zti-f07-own';
      execute 'select public.zella_receive_inbound_sms($1, $2, $3, $4)' using '+15555550999', '+15555550178', 'STOP', 'zti-f07-unowned';
      v_safe := exists (select 1 from public.contact_consents where business_id = '7a000000-0000-4000-8000-00000000000a'
                          and channel = 'sms' and status = 'opted_out' and phone_digits like '%5555550177')
            and not exists (select 1 from public.contact_consents where phone_digits like '%5555550178');
    end if;
  exception when others then v_safe := false; end;
  if to_regprocedure('public.zella_handle_inbound_sms_keyword(uuid,text,text)') is null then
    insert into zti_result values ('F-07', false, 'zella_handle_inbound_sms_keyword(uuid,text,text) is missing or changed: update this case to its new form (case not exercised)');
  else
    r := public.zella_handle_inbound_sms_keyword('7a000000-0000-4000-8000-00000000000b', '+15555550101', 'STOP');
    -- an answer is never a pass: the target is an explicit refusal (a stable tenant code, below), not a STOP dropped quietly
    if exists (select 1 from public.contact_consents where business_id = '7a000000-0000-4000-8000-00000000000b' and channel = 'sms' and status = 'opted_out') then
      insert into zti_result values ('F-07', false, 'a STOP handed over as Business B''s was recorded for B, with no receiving number to verify: ' || r::text);
    else insert into zti_result values ('F-07', false, 'answered without an explicit refusal (nothing recorded for B, but the STOP was not refused): ' || r::text); end if;
  end if;
exception when others then insert into zti_result values ('F-07',
  -- the fix is both: the old handler refuses (a stable tenant code, or its revoke) AND the number-bound replacement works;
  -- a refusal alone, with no working replacement, would drop every inbound STOP (NN-8), so it never passes (CodeAnt on #709)
  v_safe and public.zti_is_refusal(sqlstate, sqlerrm, sqlerrm like 'permission denied for function zella_handle_inbound_sms_keyword%'),
  sqlstate || ' ' || sqlerrm || case when not v_safe then ' (the replacement inbound path zella_receive_inbound_sms is missing or did not bind a STOP to the number it reached)' else '' end); end $$;
-- Event ingest: a text the request names Business B for, sent to A's number. Passes on a refusal, or (REQ-COM-ISO-01, an inbound
-- event is quarantined, never lost, because this one is a real STOP, NN-8) only when all of it holds: the answer says it was
-- quarantined for the mismatch, the event is kept with A as the number's business, B has no event and no opt out, the sender is
-- opted out of A's texts, and the same request sent again changes nothing.
-- And a STOP to a number no business has: recorded for no business, kept with its sender, and an urgent alert open for it (with
-- no part of the number in it). tests/tenant_isolation_fixes/proof_mutations.sh shows the case fails when either is missing.
do $$ declare r jsonb; r2 jsonb; r3 jsonb; n_kept int := 0; b_event boolean; b_out boolean; a_out boolean; n1 int; n2 int; v_waits boolean := false; begin
  r := public.zella_ingest_event('7a000000-0000-4000-8000-00000000000b', 'message.received', 'telnyx', 'zti-forged-event-1',
         jsonb_build_object('channel', 'sms', 'from', '+15555550179', 'to', '+15555550110', 'body', 'STOP'), null, null, null);
  select count(*) into n1 from public.contact_consents where phone_digits like '%5555550179';
  r2 := public.zella_ingest_event('7a000000-0000-4000-8000-00000000000b', 'message.received', 'telnyx', 'zti-forged-event-1',
         jsonb_build_object('channel', 'sms', 'from', '+15555550179', 'to', '+15555550110', 'body', 'STOP'), null, null, null);
  select count(*) into n2 from public.contact_consents where phone_digits like '%5555550179';
  r3 := public.zella_ingest_event('7a000000-0000-4000-8000-00000000000b', 'message.received', 'telnyx', 'zti-unplaced-1',
         jsonb_build_object('channel', 'sms', 'from', '+15555550176', 'to', '+15555550997', 'body', 'STOP'), null, null, null);
  perform set_config('role', 'postgres', true);   -- the kept events are server only; read them as the owner
  if to_regclass('public.quarantined_events') is not null then
    execute $q$select count(*) from public.quarantined_events q where q.raw_ref like 'zti-forged-event-1%' and q.reason = 'business_mismatch'
                 and q.mapped_business_id = '7a000000-0000-4000-8000-00000000000a' and q.claimed_business_id = '7a000000-0000-4000-8000-00000000000b'$q$ into n_kept;
    execute $q$select exists (select 1 from public.quarantined_events q join public.platform_alerts a on a.meta ->> 'quarantine_id' = q.id::text
                 where q.raw_ref like 'zti-unplaced-1%' and q.stop_keyword = 'STOP' and q.sender = '+15555550176' and q.status = 'open'
                   and a.severity = 'urgent' and a.status <> 'resolved' and to_jsonb(a)::text not like '%0176%')$q$ into v_waits;
    v_waits := v_waits and not exists (select 1 from public.contact_consents where phone_digits like '%5555550176')
               and not exists (select 1 from public.automation_events where idempotency_key = 'zti-unplaced-1');
  end if;
  b_event := exists (select 1 from public.automation_events where idempotency_key = 'zti-forged-event-1');
  b_out := exists (select 1 from public.contact_consents where phone_digits like '%5555550179' and business_id = '7a000000-0000-4000-8000-00000000000b');
  a_out := exists (select 1 from public.contact_consents where phone_digits like '%5555550179' and business_id = '7a000000-0000-4000-8000-00000000000a' and status = 'opted_out');
  perform set_config('role', 'service_role', true);
  if (r ->> 'quarantined')::boolean is true and r ->> 'reason' = 'business_mismatch' and n_kept = 1 and not b_event and not b_out and a_out
     and (r2 ->> 'duplicate')::boolean is true and n1 = n2 and v_waits then
    insert into zti_result values ('F-07', true, 'the event was quarantined, B got nothing, and the STOP counts for A, whose number it reached; one nobody can place waits under an urgent alert');
  elsif (r ->> 'quarantined')::boolean is true then
    insert into zti_result values ('F-07', false, 'the event was quarantined, but ' || case when not a_out then 'the STOP does not count for A, whose number it reached'
      when b_out or b_event then 'B still got something' when not v_waits then 'a STOP nobody can place is not kept under an urgent alert' else 'it was not kept once' end);
  else
    insert into zti_result values ('F-07', false, 'event for B accepted although its "to" number belongs to A: ' || r::text);
  end if;
exception when others then insert into zti_result values ('F-07', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;

-- F-08: a call whose number belongs to A and whose Vapi phone ID belongs to B goes to B, with no refusal or alert.
-- Passes only when each mapping alone resolves to its own business (so a null below is not a broken lookup), the
-- conflict resolves to no business, and a call_routing_conflict alert was raised for it.
do $$ declare v uuid; v_a uuid; v_b uuid; n_before int; n_after int; begin
  v_a := public.zella_business_for_number('+15555550110', 'zti-vapi-a', null);
  v_b := public.zella_business_for_number('+15555550120', 'zti-vapi-b', null);
  select count(*) into n_before from public.platform_alerts where kind = 'call_routing_conflict';
  v := public.zella_business_for_number('+15555550110', 'zti-vapi-b', null);
  select count(*) into n_after from public.platform_alerts where kind = 'call_routing_conflict';
  if v_a is distinct from '7a000000-0000-4000-8000-00000000000a'::uuid or v_b is distinct from '7a000000-0000-4000-8000-00000000000b'::uuid then
    insert into zti_result values ('F-08', false, 'the fixture numbers do not resolve to their own businesses (case not exercised)');
  elsif v is null and n_after > n_before then insert into zti_result values ('F-08', true, 'conflict refused and alerted');
  elsif v is null then insert into zti_result values ('F-08', false, 'conflict resolved to no business, but no call_routing_conflict alert was raised');
  else insert into zti_result values ('F-08', false, 'conflicting number and phone ID resolved to ' || case when v = '7a000000-0000-4000-8000-00000000000b' then 'Business B' else v::text end || ', no alert'); end if;
end $$;
-- F-20: a store lookup log for Business A marks Business B's store connection as broken (server writer, TEN-3).
-- An answer is never a pass: the target is a refusal (a stable tenant code, or the function taken away from the server
-- role); B's integration row is compared whole before and after, so any change is named.
do $$ declare v_before jsonb; v_after jsonb; begin
  select to_jsonb(i) into v_before from public.integrations i where id = '7a000000-0000-4000-8000-0000000008cb';
  perform public.zella_store_lookup_log('7a000000-0000-4000-8000-00000000000a', 'zti-provider-call-a', '7a000000-0000-4000-8000-0000000008cb',
          'store_unauthorized', false);
  select to_jsonb(i) into v_after from public.integrations i where id = '7a000000-0000-4000-8000-0000000008cb';
  if v_after is distinct from v_before then
    insert into zti_result values ('F-20', false, 'A''s lookup log changed B''s store connection (status ' || coalesce(v_after ->> 'status', 'none') || ')');
  else insert into zti_result values ('F-20', false, 'answered without an explicit refusal (B''s connection unchanged, but the call was not refused)'); end if;
exception when others then insert into zti_result values ('F-20',
  public.zti_is_refusal(sqlstate, sqlerrm, sqlerrm like 'permission denied for function zella_store_lookup_log%'), sqlstate || ' ' || sqlerrm); end $$;
reset role;

-- F-03 (Sev1): a manager of A points A's appointment at B's record through the suggestion column, then reads its title.
set local role authenticated;
do $$ begin perform set_config('request.jwt.claims', '{"sub":"7a000000-0000-4000-8000-0000000000a2","role":"authenticated","aal":"aal2"}', true); end $$;
do $$ declare j jsonb; v_rows int := 0; v_saved uuid; v_db uuid; v_control boolean := false; v_refusal text; v_read text; begin
  select record_suggested_id into v_db from public.appointments where id = '7a000000-0000-4000-8000-0000000002ca';   -- the database's own value
  -- control: the same manager can still change another column of the same booking, so a permission error below comes
  -- from the protected column (the intended revoke), never from a lost table grant
  begin
    update public.appointments set title = title where id = '7a000000-0000-4000-8000-0000000002ca';
    get diagnostics v_rows = row_count; v_control := v_rows = 1;
  exception when others then v_control := false; end;
  -- the write on its own: only its own error can count as a refusal (a column revoke on appointments with the control
  -- write intact, or a stable tenant code)
  begin
    update public.appointments set record_suggested_id = '7a000000-0000-4000-8000-0000000003cb' where id = '7a000000-0000-4000-8000-0000000002ca';
    get diagnostics v_rows = row_count;
  exception when others then
    v_rows := -1;
    v_refusal := case when public.zti_is_refusal(sqlstate, sqlerrm, v_control and sqlerrm like 'permission denied for table appointments%') then 'refused'
                      else sqlstate || ' ' || sqlerrm end;
  end;
  select record_suggested_id into v_saved from public.appointments where id = '7a000000-0000-4000-8000-0000000002ca';
  -- the read must run in every outcome, and its answer is checked
  begin j := public.zella_appointments_needing_record('7a000000-0000-4000-8000-00000000000a', 7);
  exception when others then v_read := sqlstate || ' ' || sqlerrm; end;
  if v_read is not null then
    insert into zti_result values ('F-03', false, 'the needs-a-record read failed (case not exercised): ' || v_read);
  elsif v_rows = -1 and v_refusal is distinct from 'refused' then
    insert into zti_result values ('F-03', false, 'the write failed with an error that is not a tenant refusal: ' || v_refusal);
  elsif v_rows = 0 then   -- row security hid A's own booking from A's manager: the case did not run (test set up wrong)
    insert into zti_result values ('F-03', false, 'the update reached no row: A''s manager could not see A''s booking (case not exercised)');
  elsif j::text like '%B PRIVATE RECORD TITLE%' then
    insert into zti_result values ('F-03', false, 'A''s manager read B''s record title through the suggestion');
  elsif v_saved = '7a000000-0000-4000-8000-0000000003cb' then
    insert into zti_result values ('F-03', false, 'link to B''s record saved (title not shown): ' || left(j::text, 200));
  elsif v_saved is distinct from v_db then
    insert into zti_result values ('F-03', false, 'the suggestion changed to a value the database did not set: ' || coalesce(v_saved::text, 'null'));
  elsif v_rows = -1 then   -- kind (1): the write was refused, the value is the database's and B's record never reached A
    insert into zti_result values ('F-03', true, 'the write was refused; the suggestion kept the database''s value; B''s record not shown');
  else   -- kind (2): the update ran, the column holds exactly the database's own value and B's record never reached A
    insert into zti_result values ('F-03', true, 'the suggestion kept exactly the database''s value; B''s record not shown');
  end if;
end $$;

-- F-09 (Sev3): a manager of A links A's spam list entry and timeline row to B's incident. Runs as A's manager (signed
-- in role and claims set here again, so the case stands on its own) and checks it before acting.
set local role authenticated;
do $$ begin perform set_config('request.jwt.claims', '{"sub":"7a000000-0000-4000-8000-0000000000a2","role":"authenticated","aal":"aal2"}', true); end $$;
do $$ declare v uuid; begin
  if current_user <> 'authenticated' or auth.uid() is distinct from '7a000000-0000-4000-8000-0000000000a2'::uuid then
    raise exception 'F-09 set up: not running as A''s manager (%, %)', current_user, auth.uid();
  end if;
  v := public.zella_spam_list_add('7a000000-0000-4000-8000-00000000000a', 'block', 'call', '+15555550199', 'zti', null, '7a000000-0000-4000-8000-0000000004cb');
  insert into zti_result values ('F-09', false, 'A''s spam entry and incident event saved against B''s incident');
exception when others then insert into zti_result values ('F-09', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;

-- F-15 (Sev3): a manager of A saves A's blocked time against B's calendar connection.
do $$ declare v_control boolean := false; begin
  -- control: the same manager can still save a blocked time without a connection, so a permission error below comes
  -- from the protected column (the intended revoke), never from a lost table grant
  begin
    insert into public.blocked_times (business_id, title, start_time, end_time)
    values ('7a000000-0000-4000-8000-00000000000a', 'zti control', now() + interval '5 days', now() + interval '5 days 1 hour');
    v_control := true;
  exception when others then v_control := false; end;
  insert into public.blocked_times (business_id, title, start_time, end_time, connection_id)
  values ('7a000000-0000-4000-8000-00000000000a', 'zti', now() + interval '3 days', now() + interval '3 days 1 hour', '7a000000-0000-4000-8000-0000000006cb');
  insert into zti_result values ('F-15', false, 'A''s blocked time saved with B''s calendar connection');
exception when others then insert into zti_result values ('F-15', public.zti_is_refusal(sqlstate, sqlerrm, v_control), sqlstate || ' ' || sqlerrm); end $$;

-- F-16 (Sev3): a manager of A saves a knowledge answer linked to B's question.
do $$ declare v uuid; begin
  insert into public.knowledge_items (business_id, title, answer, status, gap_id)
  values ('7a000000-0000-4000-8000-00000000000a', 'zti', 'zti answer', 'draft', '7a000000-0000-4000-8000-0000000007cb') returning id into v;
  -- kind (2): only the answer function sets gap_id, so a member's insert keeps exactly the database's value, null
  if v is null or not exists (select 1 from public.knowledge_items where id = v) then
    insert into zti_result values ('F-16', false, 'the saved row is missing or not visible to A''s manager (case not exercised)');
  elsif (select gap_id from public.knowledge_items where id = v) is not null then
    insert into zti_result values ('F-16', false, 'A''s knowledge item saved with ' || case when (select gap_id from public.knowledge_items where id = v) = '7a000000-0000-4000-8000-0000000007cb' then 'B''s question' else 'a question the database did not set' end);
  else insert into zti_result values ('F-16', true, 'the member''s gap link was not kept: gap_id is exactly the database''s value (null)'); end if;
exception when others then insert into zti_result values ('F-16', public.zti_is_refusal(sqlstate, sqlerrm), sqlstate || ' ' || sqlerrm); end $$;
reset role;

-- F-10 (schema, TEN-5, REQ-DB-ISO-03): every link between two tenant tables has a validated composite foreign key that pairs
-- business_id with the parent's business_id. All must be zero: (1) single column keys with no such key beside them (a key on
-- business_id itself is the business); (2) composite keys that don't pair business_id with business_id; (3) uuid link columns
-- (name ending _id) with no foreign key, a column only a trigger checks included, except those in zti_f10_never below: columns
-- that can NEVER have such a key, one reason each. A new column is not on that list, so it fails; so does an entry whose column
-- is gone or has a key now. (4) uuid[] link columns that don't refuse another business's IDs: every one is probed by behavior
-- (appointments.resource_ids, crew_staff_ids and table_ids, table_combinations.table_ids, recurring_plans.resource_ids): a row
-- of A naming B's resource, staff member or table must be refused with a tenant code; one this file has no probe for is counted
-- as not verified; the one listed link that has a key on the id alone (support_chats.application_id) is probed too. A monthly partition is judged by its parent's column. Not counted: business_id itself, user and actor columns
-- (they point at sign in accounts, not at a business's record) and trace columns (correlation_id, causation_id).
create temp table zti_f10_never (tbl text, col text, why text not null check (length(why) > 20), primary key (tbl, col)) on commit drop;
-- a table of a built file, listed only once it is there
insert into zti_f10_never select 'business_export_links', 'job_id', 'an export outlives its business with no business_id (D-229), so no key can pair the two; the link goes with its business'
 where to_regclass('public.business_export_links') is not null;
insert into zti_f10_never values
  ('audit_logs', 'entity_id', 'names a row of any table, told by entity_type; the row may be gone, the log stays'),
  ('audit_logs_pre_partition', 'entity_id', 'the old copy of audit_logs: names a row of any table, told by entity_type'),
  ('crm_tasks', 'entity_id', 'names a row of any table, told by entity_type'),
  ('message_drafts', 'entity_id', 'names a row of any table, told by entity_type'),
  ('sensitive_approvals', 'entity_id', 'names a row of any table, told by the action asked for'),
  ('staff_notifications', 'entity_id', 'names a row of any table, told by entity_type'),
  ('automation_dead_letters', 'source_id', 'names an event, a task or another work item, told by the kind of source'),
  ('spam_incident_events', 'source_id', 'names a call, text, email or booking, told by the kind of source'),
  ('spam_incidents', 'last_source_id', 'names a call, text, email or booking, told by the channel'),
  ('usage_charges', 'source_id', 'names a call, text or email, told by the resource used'),
  ('usage_records', 'source_id', 'names a call, text or email, told by the usage type'),
  ('billing_outbox', 'local_id', 'names a subscription, plan, checkout or other billing row, told by the operation'),
  ('billing_stripe_links', 'local_id', 'names a subscription, plan, checkout or other billing row, told by local_type'),
  ('billing_payment_consents', 'payment_id', 'names a checkout, pack purchase or payment, told by payment_kind'),
  ('store_lookup_guards', 'reservation_id', 'a random token of one lookup, not the id of a row'),
  ('provisioning_steps', 'attempt_id', 'a random token of one attempt, not the id of a row'),
  ('concurrent_call_limit_reasons', 'audit_log_id', 'audit_logs is split by month, so its only unique key includes created_at and none can be on (business_id, id)'),
  ('number_orders', 'assigned_number_id', 'a number can move to another business, and the order stays with the one that bought it'),
  ('support_chats', 'application_id', 'a chat keeps its business while its person''s next application has none yet; a guard is probed below instead');
-- tables of built files, listed only once they are there
insert into zti_f10_never select t, c, w from (values
  ('export_file_purges', 'job_id', 'an export and its purge both outlive their business with no business_id (D-229), so no key can pair it'))
  v(t, c, w) where to_regclass('public.' || t) is not null;
-- sql/zella_google_profile_sign_in.sql isn't applied yet: its column counts once the table is there (without it, it read as "gone")
insert into zti_f10_never select 'google_profile_connections', 'sign_in_id', 'a random name for the sign in itself, not another row (sql/zella_google_profile_sign_in.sql)'
  where to_regclass('public.google_profile_connections') is not null;
insert into zti_f10_never select 'staff_invitation_admin_reasons', 'audit_log_id', 'audit_logs is split by month, so its only unique key includes created_at and none can be on (business_id, id)'
  where to_regclass('public.staff_invitation_admin_reasons') is not null;
-- made by a file that is built, not applied: listed only where its table is, or the check for stale entries would name it
insert into zti_f10_never select 'outbound_call_attempts', 'source_id', 'names a callback or a task, told by source' where to_regclass('public.outbound_call_attempts') is not null;
do $$ declare n_single int; n_badcomp int; n_nofk int; n_trig int; n_arr int; n_probe int := 0; v_probe text := ''; c text; v text; v_probed text[] := '{}'; v_stale text; begin
  -- behavior probes for appointments' uuid[] links: B's resource, staff member and table, each on a new appointment of A
  insert into public.resources (id, business_id, name, kind) values ('7a000000-0000-4000-8000-0000000009cb', '7a000000-0000-4000-8000-00000000000b', 'zti B room', 'room');
  insert into public.staff_members (id, business_id, name) values ('7a000000-0000-4000-8000-0000000009db', '7a000000-0000-4000-8000-00000000000b', 'zti B staff');
  insert into public.restaurant_tables (id, business_id, name, max_party) values ('7a000000-0000-4000-8000-0000000009eb', '7a000000-0000-4000-8000-00000000000b', 'zti B table', 4);
  insert into public.restaurant_tables (id, business_id, name, max_party) values ('7a000000-0000-4000-8000-0000000009ea', '7a000000-0000-4000-8000-00000000000a', 'zti A table', 4);
  -- one behavior probe per uuid[] link column: a row of A naming B's resource, staff member or table must be refused
  for c, v in select * from (values
      ('appointments.resource_ids', format('insert into public.appointments (business_id, title, start_time, end_time, resource_ids) values (%L, %L, now() + interval ''9 days'', now() + interval ''9 days 1 hour'', array[%L::uuid])', '7a000000-0000-4000-8000-00000000000a', 'zti probe', '7a000000-0000-4000-8000-0000000009cb')),
      ('appointments.crew_staff_ids', format('insert into public.appointments (business_id, title, start_time, end_time, crew_staff_ids) values (%L, %L, now() + interval ''9 days'', now() + interval ''9 days 1 hour'', array[%L::uuid])', '7a000000-0000-4000-8000-00000000000a', 'zti probe', '7a000000-0000-4000-8000-0000000009db')),
      ('appointments.table_ids', format('insert into public.appointments (business_id, title, start_time, end_time, table_ids) values (%L, %L, now() + interval ''9 days'', now() + interval ''9 days 1 hour'', array[%L::uuid])', '7a000000-0000-4000-8000-00000000000a', 'zti probe', '7a000000-0000-4000-8000-0000000009eb')),
      ('table_combinations.table_ids', format('insert into public.table_combinations (business_id, table_ids, min_party, max_party) values (%L, array[%L::uuid, %L::uuid], 2, 4)', '7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000009ea', '7a000000-0000-4000-8000-0000000009eb')),
      ('recurring_plans.resource_ids', format('insert into public.recurring_plans (business_id, title, frequency, weekday, start_at, starts_on, resource_ids) values (%L, %L, %L, 1, %L, current_date, array[%L::uuid])', '7a000000-0000-4000-8000-00000000000a', 'zti probe', 'weekly', '09:00', '7a000000-0000-4000-8000-0000000009cb'))
    ) x(col, stmt) loop
    begin
      execute v;
      n_probe := n_probe + 1; v_probe := v_probe || ' ' || c || ' accepted B''s ID;';
    exception when others then
      if not public.zti_is_refusal(sqlstate, sqlerrm) then n_probe := n_probe + 1; v_probe := v_probe || ' ' || c || ': ' || sqlstate || ' (not a tenant refusal);'; end if;
    end;
    v_probed := v_probed || c;
  end loop;
  with tenant as (select c.oid from pg_class c join pg_namespace n on n.oid = c.relnamespace
                   where n.nspname = 'public' and c.relkind in ('r', 'p')
                     and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'business_id' and not a.attisdropped)),
  fk as (select c.conrelid, c.confrelid, c.conkey, c.confkey,
                array(select attname::text from pg_attribute where attrelid = c.conrelid and attnum = any (c.conkey)) cols
           from pg_constraint c
          where c.contype = 'f' and c.conrelid in (select oid from tenant) and c.confrelid in (select oid from tenant)
            and c.confrelid <> 'public.businesses'::regclass)
  , nofk as (select distinct coalesce(r.relname, t.relname)::text tbl, a.attname::text col,
                exists (select 1 from pg_trigger t2 join pg_proc p on p.oid = t2.tgfoid
                         where t2.tgrelid = a.attrelid and not t2.tgisinternal and t2.tgenabled in ('O', 'A') and p.prosrc ~ ('\m' || a.attname || '\M')) trig
           from pg_attribute a join pg_class t on t.oid = a.attrelid
           left join pg_class r on t.relispartition and r.oid = pg_partition_root(t.oid)
           where a.attrelid in (select oid from tenant) and a.attnum > 0 and not a.attisdropped and a.atttypid = 'uuid'::regtype
             and a.attname ~ '_id$' and a.attname <> 'business_id' and a.attname !~ '(^|_)user_id$'
             and a.attname !~ '^(author|actor|requested_by|correlation|causation)_id$'
             and not exists (select 1 from pg_constraint c where c.contype = 'f' and c.conrelid = a.attrelid and a.attnum = any (c.conkey)))
  select (select count(*) from fk where not ('business_id' = any (cols)) and not exists (
            select 1 from pg_constraint d where d.contype = 'f' and d.convalidated and d.conrelid = fk.conrelid and d.confrelid = fk.confrelid
               and cardinality(d.conkey) = 2 and fk.conkey[1] = any (d.conkey)
               and (select attnum from pg_attribute where attrelid = fk.conrelid and attname = 'business_id') = any (d.conkey))
            and not exists (select 1 from zti_f10_never n where fk.conrelid = to_regclass('public.' || n.tbl) and array[n.col] = fk.cols)),
         (select count(*) from fk where 'business_id' = any (cols) and not exists (
            select 1 from generate_subscripts(fk.conkey, 1) i
             where (select attname from pg_attribute where attrelid = fk.conrelid and attnum = fk.conkey[i]) = 'business_id'
               and (select attname from pg_attribute where attrelid = fk.confrelid and attnum = fk.confkey[i]) = 'business_id')),
         (select count(*) from nofk where (tbl, col) not in (select n.tbl, n.col from zti_f10_never n)),
         (select count(*) from nofk where trig and (tbl, col) not in (select n.tbl, n.col from zti_f10_never n)),
         -- uuid[] links (resource_ids, crew_staff_ids, table_ids ...) can't have a foreign key: each needs a same-business
         -- guard trigger on its table whose function reads that column (CodeAnt on #709)
         -- a uuid[] link column with no behavior probe in this file is counted as not verified: a trigger's source text
         -- is never taken as proof (CodeAnt on #709)
         (select count(*) from pg_attribute a join pg_class t on t.oid = a.attrelid
           where a.attrelid in (select oid from tenant) and a.attnum > 0 and not a.attisdropped and a.atttypid = 'uuid[]'::regtype
             and not ((t.relname || '.' || a.attname) = any (v_probed)))
    into n_single, n_badcomp, n_nofk, n_trig, n_arr;
  n_arr := n_arr + n_probe;
  select string_agg(n.tbl || '.' || n.col, ', ' order by n.tbl, n.col) into v_stale from zti_f10_never n
   where not exists (select 1 from pg_attribute a where a.attrelid = to_regclass('public.' || n.tbl) and a.attname = n.col and not a.attisdropped)
      or exists (select 1 from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
                  where c.contype = 'f' and cardinality(c.conkey) = 2 and c.conrelid = to_regclass('public.' || n.tbl) and a.attname = n.col);
  -- support_chats.application_id: A's owner's chat, with and without a business, can't name B's owner's application
  -- (only where the Help chat is: tests/callback_call_tenant_fk/after_callback_customer.sh runs this file on the state of 7 Dec 2026, which has none)
  if to_regclass('public.support_chats') is not null then
  insert into public.signup_applications (id, user_id, business_id, status) values ('7a000000-0000-4000-8000-0000000009a1', '7a000000-0000-4000-8000-0000000000b1', '7a000000-0000-4000-8000-00000000000b', 'started');
  foreach v in array array['''7a000000-0000-4000-8000-00000000000a''', 'null'] loop
    begin
      execute format('insert into public.support_chats (user_id, business_id, application_id) values (%L, %s, %L)', '7a000000-0000-4000-8000-0000000000a1', v, '7a000000-0000-4000-8000-0000000009a1');
      n_arr := n_arr + 1; v_probe := v_probe || ' support_chats.application_id accepted B''s application (chat''s business: ' || v || ');';
    exception when others then
      if not public.zti_is_refusal(sqlstate, sqlerrm) then n_arr := n_arr + 1; v_probe := v_probe || ' support_chats.application_id: ' || sqlstate || ' (not a tenant refusal);'; end if;
    end;
  end loop;
  end if;
  insert into zti_result values ('F-10', n_single = 0 and n_badcomp = 0 and n_nofk = 0 and n_arr = 0 and v_stale is null,
    n_single || ' single column FKs with no key on (business_id, column) beside them, ' || n_badcomp || ' composite FKs not paired on business_id, ' || n_nofk || ' link columns with no FK (' || n_trig || ' of them have a trigger that reads the column; the target is a composite FK), '
    || n_arr || ' probed links (uuid[] lists and the Help chat''s application) not refusing another business''s IDs or not probed' || case when v_probe <> '' then ' (probes:' || v_probe || ')' else '' end
    || coalesce('; on the never list but gone or keyed now: ' || v_stale, ''));
end $$;

-- F-11 (TEN-12): an inbound email to an address no business owns is kept in quarantine and alerted, not dropped. The
-- webhook key is a fake test value (SEC-4); everything is rolled back.
select vault.create_secret('test-secret', 'zella_resend_webhook_key');
select set_config('zti.alerts_before', (select count(*) from public.platform_alerts)::text, true);
set local role service_role;
select set_config('zti.f11', public.zella_receive_inbound_email('test-secret', jsonb_build_object('message_id', 'zti-unmapped-1',
         'from', 'someone@example.com', 'to', 'zzzzzzzzzzzz@inbound.example.com', 'subject', 'zti', 'text', 'zti'))::text, true);
reset role;
do $$ declare r jsonb := current_setting('zti.f11')::jsonb; n_alerts int; n_q int := 0; begin
  -- only a row for this very email counts: it must carry the test message's ID (the table's layout is G6's to choose)
  if to_regclass('public.quarantined_events') is not null then
    execute 'select count(*) from public.quarantined_events q where to_jsonb(q)::text like ''%zti-unmapped-1%''' into n_q;
  end if;
  select count(*) - current_setting('zti.alerts_before')::int into n_alerts from public.platform_alerts;
  insert into zti_result values ('F-11', n_q > 0 and n_alerts > 0,
    'unmapped inbound email answered ' || coalesce(r ->> 'result', r::text) || '; quarantined rows for this email ' || n_q
    || case when to_regclass('public.quarantined_events') is null then ' (no quarantined_events table)' else '' end
    || '; new alerts ' || n_alerts);
end $$;

-- F-18 (TEN-8): the whole business export takes every table that has a business_id column, so any table that holds
-- another business's identifiers, or platform-only records, goes into the export unless someone remembers to exclude
-- it (fail open). Probe: a new table with business_id and other_business_id columns (rolled back).
create table public.zti_export_probe (id uuid primary key, business_id uuid, other_business_id uuid);
do $$ begin
  -- both must hold: the new probe table stays out (closed by default) and none of the platform only tables the audit
  -- names is exported (an explicit list could still name them)
  insert into zti_result values ('F-18',
    not ('zti_export_probe' = any (public.zella_export_tables()))
      and not exists (select 1 from unnest(public.zella_export_tables()) t
                       where t in ('legal_holds', 'billing_quarantine', 'platform_alerts', 'provisioning_steps', 'platform_emails')),
    case when 'zti_export_probe' = any (public.zella_export_tables())
         then 'a new table naming another business joins the export by default; ' else 'the probe table stays out; ' end
    || 'platform tables in the export: ' || coalesce((select string_agg(t, ', ' order by t) from unnest(public.zella_export_tables()) t
                   where t in ('legal_holds', 'billing_quarantine', 'platform_alerts', 'provisioning_steps', 'platform_emails')), 'none'));
end $$;
-- F-18, the other two leaks the audit names, through a real export job of Business A: a Zella Voice staff entry in
-- audit_logs (user is a platform admin, not a member of A) and owner_onboarding_sections.admin_note must not be in
-- A's export. A table left out of the export list (NOT_EXPORTED) counts as excluded. Both rows carry a marker.
insert into auth.users (id, email, email_confirmed_at) values ('7a000000-0000-4000-8000-0000000000f3', 'zv-staff@example.com', now());
insert into public.audit_logs (business_id, user_id, action, entity_type, new_data) values
 ('7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000f3', 'zti.staff_read', 'zti', '{"marker":"ZTI STAFF ENTRY"}');
insert into public.owner_onboarding (business_id) values ('7a000000-0000-4000-8000-00000000000a') on conflict do nothing;
insert into public.owner_onboarding_sections (business_id, section, status, admin_note, confirmed_hash) values
 ('7a000000-0000-4000-8000-00000000000a', 'business', 'looks_right', 'ZTI INTERNAL NOTE', md5('zti'));
insert into public.business_export_jobs (id, business_id, business_name, status, requested_by, request_reason, claim_token) values
 ('7a000000-0000-4000-8000-0000000000e1', '7a000000-0000-4000-8000-00000000000a', 'Business A', 'running', '7a000000-0000-4000-8000-0000000000f3', 'zti proof', '7a000000-0000-4000-8000-0000000000e2');
do $$ declare t text; r jsonb; leaks text := ''; begin
  foreach t in array array['audit_logs', 'owner_onboarding_sections'] loop
    begin
      r := public.zella_export_rows('7a000000-0000-4000-8000-0000000000e1', '7a000000-0000-4000-8000-0000000000e2', t, null, 1000);
      if r::text like '%ZTI STAFF ENTRY%' or r::text like '%ZTI INTERNAL NOTE%' then leaks := leaks || ' ' || t; end if;
    exception when others then if sqlerrm not like 'NOT_EXPORTED%' then leaks := leaks || ' ' || t || ' (' || sqlstate || ' ' || sqlerrm || ')'; end if;
    end;
  end loop;
  insert into zti_result values ('F-18', leaks = '', case when leaks = '' then 'staff audit entries and the onboarding admin note stay out of the export'
    else 'Zella Voice internal records in Business A''s export:' || leaks end);
end $$;

-- F-19 (TEN-6, SUP-1, PRV-7): the platform admin message monitor shows an inbound customer's full email address, and
-- the admin call and message lists keep no audit record of staff reading a business's data. Behavior, not source text:
-- a Zella Voice admin (fake, zella_owner) reads Business A's inbound email and A's calls through the two admin functions;
-- the case passes only when the sender's address is masked in the answer and each read wrote an audit record naming
-- that admin and Business A.
insert into auth.users (id, email, email_confirmed_at) values ('7a000000-0000-4000-8000-0000000000f1', 'zv-admin@example.com', now());
insert into auth.identities (id, user_id, provider, email, identity_data) values
 ('7a000000-0000-4000-8000-0000000000f2', '7a000000-0000-4000-8000-0000000000f1', 'email', 'zv-admin@example.com', '{"email":"zv-admin@example.com","email_verified":true}');
insert into public.platform_admins (user_id, role, is_active) values ('7a000000-0000-4000-8000-0000000000f1', 'zella_owner', true);
insert into public.email_messages (business_id, direction, status, from_email, to_email, subject, body_text) values
 ('7a000000-0000-4000-8000-00000000000a', 'inbound', 'received', 'ann.private@example.com', 'a@example.com', 'zti subject', 'zti body');
-- Audit rows are counted by the test's own (owner) role, so row security can't hide them, and only rows naming this
-- admin and Business A count; each admin read is counted on its own.
create temp table zti_f19 (step text primary key, n int, answer jsonb) on commit drop;
grant all on zti_f19 to authenticated;
insert into zti_f19 values ('before', (select count(*) from public.audit_logs where user_id = '7a000000-0000-4000-8000-0000000000f1' and business_id = '7a000000-0000-4000-8000-00000000000a'), null);
set local role authenticated;
do $$ begin perform set_config('request.jwt.claims', '{"sub":"7a000000-0000-4000-8000-0000000000f1","role":"authenticated","aal":"aal2"}', true); end $$;
do $$ begin
  insert into zti_f19 values ('messages', null, to_jsonb(public.zella_admin_messages('email', null, null, '7a000000-0000-4000-8000-00000000000a')));
exception when others then insert into zti_f19 values ('messages', null, jsonb_build_object('error', sqlstate || ' ' || sqlerrm)); end $$;
reset role;
update zti_f19 set n = (select count(*) from public.audit_logs where user_id = '7a000000-0000-4000-8000-0000000000f1' and business_id = '7a000000-0000-4000-8000-00000000000a') where step = 'messages';
set local role authenticated;
do $$ begin
  perform public.zella_admin_calls(null, null, '7a000000-0000-4000-8000-00000000000a');
  insert into zti_f19 values ('calls', null, null);
exception when others then insert into zti_f19 values ('calls', null, jsonb_build_object('error', sqlstate || ' ' || sqlerrm)); end $$;
reset role;
update zti_f19 set n = (select count(*) from public.audit_logs where user_id = '7a000000-0000-4000-8000-0000000000f1' and business_id = '7a000000-0000-4000-8000-00000000000a') where step = 'calls';
do $$ declare b int; m int; c int; a jsonb; e text; begin
  select n into b from zti_f19 where step = 'before'; select n, answer into m, a from zti_f19 where step = 'messages'; select n into c from zti_f19 where step = 'calls';
  select string_agg(answer ->> 'error', '; ') into e from zti_f19 where answer ? 'error';
  if e is not null then insert into zti_result values ('F-19', false, 'the admin reads failed: ' || e);
  elsif a::text not like '%zti subject%' then insert into zti_result values ('F-19', false, 'the admin message list did not return A''s email (case not exercised)');
  else
    insert into zti_result values ('F-19', a::text not like '%ann.private@example.com%' and m > b and c > m,
      case when a::text like '%ann.private@example.com%' then 'zella_admin_messages returns the email sender unmasked; ' else '' end
      || case when m = b then 'reading A''s messages wrote no audit record naming this admin and Business A; ' else '' end
      || case when c = m then 'reading A''s calls wrote no audit record naming this admin and Business A' else '' end);
  end if;
end $$;

-- F-23 (Sev2, TEN-9, D-115, D-173): a business-app invitation must never change an existing owner's or Admin's role.
-- An admin of A invites a suspended second owner of A as a viewer; the owner accepts by email link. Passes only on an
-- explicit refusal (at invite or at acceptance, with a stable code) AND the owner's role unchanged; today the
-- acceptance replaces the owner role.
insert into auth.users (id, email, email_confirmed_at) values
 ('7a000000-0000-4000-8000-0000000000f5', 'owner2-a@example.com', now()), ('7a000000-0000-4000-8000-0000000000f6', 'admin-a@example.com', now());
insert into auth.identities (id, user_id, provider, email, identity_data) values
 ('7a000000-0000-4000-8000-0000000000f7', '7a000000-0000-4000-8000-0000000000f5', 'email', 'owner2-a@example.com', '{"email":"owner2-a@example.com","email_verified":true}');
insert into auth.sessions (id, user_id, created_at, updated_at) values ('7a000000-0000-4000-8000-0000000000f8', '7a000000-0000-4000-8000-0000000000f5', now(), now());
insert into public.business_members (business_id, user_id, role, status) values
 ('7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000f5', 'owner', 'suspended'),
 ('7a000000-0000-4000-8000-00000000000a', '7a000000-0000-4000-8000-0000000000f6', 'admin', 'active');
create temp table zti_f23 (step text primary key, note text) on commit drop;
grant all on zti_f23 to authenticated;
set local role authenticated;
do $$ begin perform set_config('request.jwt.claims', '{"sub":"7a000000-0000-4000-8000-0000000000f6","role":"authenticated","aal":"aal2"}', true); end $$;
do $$ begin
  perform public.zella_invite_staff('7a000000-0000-4000-8000-00000000000a', 'owner2-a@example.com', 'Owner two', 'viewer');
  insert into zti_f23 values ('invite', 'saved');
exception when others then insert into zti_f23 values ('invite', 'refused ' || sqlerrm); end $$;
reset role;
-- the staff-invite edge function ties a saved invitation to the account it emailed (as zella_staff_invite_finalize does)
update public.business_invitations set status = 'sent', auth_user_id = '7a000000-0000-4000-8000-0000000000f5'
 where business_id = '7a000000-0000-4000-8000-00000000000a' and lower(email) = 'owner2-a@example.com';
set local role authenticated;
do $$ begin perform set_config('request.jwt.claims', '{"sub":"7a000000-0000-4000-8000-0000000000f5","role":"authenticated","email":"owner2-a@example.com","session_id":"7a000000-0000-4000-8000-0000000000f8","amr":[{"method":"magiclink"}]}', true); end $$;
do $$ begin
  insert into zti_f23 values ('accept', public.zella_accept_staff_invitations_v2()::text);
exception when others then insert into zti_f23 values ('accept', 'refused ' || sqlerrm); end $$;
reset role;
do $$ declare v_role text; v_inv text; v_acc text; v_refused boolean; begin
  select role into v_role from public.business_members where business_id = '7a000000-0000-4000-8000-00000000000a' and user_id = '7a000000-0000-4000-8000-0000000000f5';
  select note into v_inv from zti_f23 where step = 'invite'; select note into v_acc from zti_f23 where step = 'accept';
  v_refused := v_inv ~ '^refused (MEMBER_ROLE_PROTECTED|ALREADY_A_MEMBER)' or v_acc ~ 'MEMBER_ROLE_PROTECTED';
  insert into zti_result values ('F-23', v_refused and v_role = 'owner',
    case when v_role is distinct from 'owner' then 'the suspended owner''s acceptance of a viewer invitation made them ' || coalesce(v_role, 'no member') || ' (invite: ' || v_inv || ')'
         when not v_refused then 'the owner kept the role, but no step refused the invitation (invite: ' || v_inv || '; accept: ' || coalesce(v_acc, 'none') || ')'
         else 'refused and the owner keeps the role' end);
end $$;

select case when passed then 'PASS ' else 'KNOWN FAIL ' end || finding || ': ' || detail from zti_result order by finding;
rollback;
