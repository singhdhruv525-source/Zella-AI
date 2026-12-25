-- Zella Voice: no event of an erased customer is ever run again (D-139 follow up 3, D-232, PRV-5; review of 25 Dec 2026).
-- The erasure redacts a run's steps, so their statuses read '[removed]' and the retries' check "a step already
-- succeeded" counted none: a failed event whose run had already sent a text could be sent back after the erasure, to
-- run again on a redacted payload for an erased person. Three ways put an event back to run, and each is tried here:
--   a. zella_retry_event (a Zella Voice admin, Platform operations),
--   b. zella_admin_run_retry (a Zella Voice admin, Automations; it also takes a rejected event),
--   c. zella_retry_dead_letter (the business's own owner or manager; in production it checks nothing about the event;
--      with sql/zella_dead_letter_retry.sql, built and not applied, it makes zella_retry_event's checks. Either way an
--      erased customer's dead letter is dismissed, so its first check refuses: ALREADY_RESOLVED).
-- After the erasure each refuses the erased customer's events, whose status and attempts stay as the erasure left them,
-- and the worker's claim takes none; a direct change of such an event's status is refused too (the trigger
-- zella_erased_event_final). A customer who was not erased is untouched and retried exactly as before.
-- Isolated test database only (QA-1); fake values (SEC-4).
begin;
create temporary table rx (who text, kind text, ev uuid, run uuid, dl uuid) on commit drop;
grant select on rx to authenticated;
create function pg_temp.try(q text) returns text language plpgsql as $$
declare v text;
begin
  execute q into v; return v;
exception when others then return 'ERR:' || sqlerrm;
end $$;

-- an event that failed, its failed run and its open dead letter; kind says what the run had done before it failed
create function pg_temp.make(biz uuid, cust uuid, who text, kind text, m text) returns void language plpgsql as $$
declare ev uuid; run uuid; dl uuid;
begin
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload, status, attempts, next_attempt_at, error_category, error_message, processed_at)
    values (biz, 'sms.received', 'telnyx', 'retry-' || who || '-' || kind || '-' || gen_random_uuid(), jsonb_build_object('customer_id', cust, 'text', m || ' hello'),
            case kind when 'waiting' then 'received' when 'rejected_b' then 'rejected' else 'failed' end, case when kind = 'waiting' then 2 else 5 end,
            case when kind = 'waiting' then now() + interval '1 hour' end, 'invalid_input', m || ' failed', case when kind = 'waiting' then null else now() end)
    returning id into ev;
  insert into public.workflow_executions (business_id, workflow_key, event_id, status, steps, error_category, error_message, needs_manual, finished_at)
    values (biz, 'sms_reply', ev, 'failed',
            case when kind like 'sent%' then jsonb_build_array(jsonb_build_object('step', 'send_text', 'status', 'sent', 'at', '2026-12-01T10:00:00Z', 'n', 3, 'ok', true),
                                                                jsonb_build_object('step', 'log', 'status', 'failed'))
                 else jsonb_build_array(jsonb_build_object('step', 'route', 'status', 'failed')) end,
            'invalid_input', m || ' failed', kind <> 'waiting', now())
    returning id into run;
  if kind <> 'waiting' then
    insert into public.automation_dead_letters (business_id, source_table, source_id, event_id, reason, error_category)
      values (biz, 'automation_events', ev, ev, m || ' failed', 'invalid_input') returning id into dl;
  end if;
  insert into rx values (who, kind, ev, run, dl);
end $$;

do $$
declare owner_id constant uuid := gen_random_uuid(); admin_id constant uuid := gen_random_uuid(); biz uuid; target uuid; kept uuid; k text;
begin
  insert into public.businesses (name, industry_id, is_active) select 'Retry after erasure test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'retry-owner-' || owner_id || '@example.com', now()), (admin_id, 'retry-admin-' || admin_id || '@example.com', now());
  -- an admin's email address must be verified (zella_platform_admin_email_check)
  insert into auth.identities (user_id, provider, email, identity_data)
    select u.id, 'email', u.email, jsonb_build_object('sub', u.id, 'email', u.email, 'email_verified', true) from auth.users u where u.id = admin_id;
  insert into public.platform_admins (user_id, role) values (admin_id, 'zella_owner');
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone, created_at) values (biz, 'RETRYSECRET', '+15555550171', now() - interval '1 day') returning id into target;
  insert into public.customers (business_id, first_name, phone, created_at) values (biz, 'RETRYKEPT', '+15555550172', now() - interval '1 day') returning id into kept;
  -- the erased customer: one failed event with a text already sent for each way back, and one waiting for its next try
  foreach k in array array['sent_a', 'sent_b', 'sent_c', 'waiting'] loop perform pg_temp.make(biz, target, 'target', k, 'RETRYSECRET'); end loop;
  -- the customer who stays: one with a text already sent, a clean failure for each way back, and a rejected event
  -- (zella_admin_run_retry takes those too)
  foreach k in array array['sent_a', 'clean_a', 'clean_b', 'clean_c', 'rejected_b'] loop perform pg_temp.make(biz, kept, 'kept', k, 'RETRYKEPT'); end loop;
  perform set_config('zr.biz', biz::text, true); perform set_config('zr.target', target::text, true);
  perform set_config('zr.owner', owner_id::text, true); perform set_config('zr.admin', admin_id::text, true);
end $$;

create function pg_temp.as_admin() returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', current_setting('zr.admin'), 'role', 'authenticated', 'aal', 'aal2')::text, true); $$;
create function pg_temp.as_owner() returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', current_setting('zr.owner'), 'role', 'authenticated', 'aal', 'aal1')::text, true); $$;
-- every event, run and dead letter of one customer's fixtures, as stored
create function pg_temp.state(p_who text) returns jsonb language sql as $$
  select jsonb_build_object(
    'events', (select jsonb_agg(to_jsonb(e) order by e.id) from public.automation_events e join rx on rx.ev = e.id where rx.who = p_who),
    'runs', (select jsonb_agg(to_jsonb(w) order by w.id) from public.workflow_executions w join rx on rx.run = w.id where rx.who = p_who),
    'dead_letters', (select jsonb_agg(to_jsonb(d) order by d.id) from public.automation_dead_letters d join rx on rx.dl = d.id where rx.who = p_who)) $$;

-- before the erasure: an event whose run already sent a text is refused, for both customers (the admin's two ways)
do $$
declare r record; v text;
begin
  perform pg_temp.as_admin(); set local role authenticated;
  for r in select * from rx where kind like 'sent%' loop
    v := pg_temp.try(format('select public.zella_retry_event(%L, %L)', r.ev, 'Test retry'));
    if v not like 'ERR:NOT_RETRYABLE: 1 step(s) of an earlier run already succeeded%' then raise exception 'TEST_FAIL: before the erasure, zella_retry_event on a sent event (%): %', r.who, v; end if;
    v := pg_temp.try(format('select public.zella_admin_run_retry(%L, %L, %L)::text', 'workflow', r.run, 'Test retry'));
    if v not like 'ERR:NOT_RETRYABLE: 1 step(s) already succeeded%' then raise exception 'TEST_FAIL: before the erasure, zella_admin_run_retry on a sent run (%): %', r.who, v; end if;
  end loop;
  reset role;
end $$;

create temporary table kept_before on commit drop as select pg_temp.state('kept') as s;
do $$
begin
  perform pg_temp.as_owner(); set local role authenticated;
  if public.zella_erase_customer(current_setting('zr.biz')::uuid, current_setting('zr.target')::uuid) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
  reset role;
  if pg_temp.state('kept') is distinct from (select s from kept_before) then raise exception 'TEST_FAIL: the erasure changed the events, runs or dead letters of a customer who was not erased'; end if;
end $$;

-- after the erasure: each way back refuses every event of the erased customer, and nothing about them changes
create temporary table target_after on commit drop as select pg_temp.state('target') as s;
do $$
declare r record; v text; bad text := ''; way text;
begin
  -- each event has its own way tried first (sent_a: a, sent_b: b, sent_c: c, waiting: b), then the other ways
  for r in select * from rx where who = 'target' order by kind loop
    foreach way in array case right(r.kind, 1) when 'b' then array['b', 'a', 'c'] when 'c' then array['c', 'a', 'b'] when 'g' then array['b', 'a'] else array['a', 'b', 'c'] end loop
      if way = 'a' then
        perform pg_temp.as_admin(); set local role authenticated;
        v := pg_temp.try(format('select public.zella_retry_event(%L, %L)', r.ev, 'Test retry'));
        reset role;
        if v not like 'ERR:NOT_RETRYABLE%' then bad := bad || format(E'\n  a. zella_retry_event on the %s event: %s', r.kind, v); end if;
      elsif way = 'b' then
        perform pg_temp.as_admin(); set local role authenticated;
        v := pg_temp.try(format('select public.zella_admin_run_retry(%L, %L, %L)::text', 'workflow', r.run, 'Test retry'));
        reset role;
        if v not like 'ERR:NOT_RETRYABLE%' then bad := bad || format(E'\n  b. zella_admin_run_retry on the %s run: %s', r.kind, v); end if;
      elsif r.dl is not null then
        perform pg_temp.as_owner(); set local role authenticated;
        v := pg_temp.try(format('select public.zella_retry_dead_letter(%L)::text', r.dl));
        reset role;
        if v <> 'ERR:ALREADY_RESOLVED' then bad := bad || format(E'\n  c. zella_retry_dead_letter on the %s event: %s', r.kind, v); end if;
      end if;
    end loop;
  end loop;
  if bad <> '' then raise exception E'TEST_FAIL: an erased customer''s event was sent back to run:%', bad; end if;
  -- the dead letter's reason is a copy of the event's error, which the erasure clears: it goes too
  if pg_temp.state('target')::text ~ '(RETRYSECRET|5555550171)' then raise exception 'TEST_FAIL: the erased customer''s words are left: %', pg_temp.state('target') -> 'dead_letters'; end if;
  if pg_temp.state('target') is distinct from (select s from target_after) then
    raise exception 'TEST_FAIL: a refused retry changed an erased customer''s event, run or dead letter: %', pg_temp.state('target');
  end if;
  -- as the erasure left them: final, marked, attempts as they were, nothing waiting for a worker or a person
  if exists (select 1 from public.automation_events e join rx on rx.ev = e.id where rx.who = 'target'
              and (e.status <> 'rejected' or e.error_category is distinct from 'customer_erased' or e.error_message is not null
                   or e.attempts <> case when rx.kind = 'waiting' then 2 else 5 end)) then
    raise exception 'TEST_FAIL: an erased customer''s event is not rejected and marked customer_erased with its attempts kept: %', pg_temp.state('target') -> 'events';
  end if;
  if exists (select 1 from public.workflow_executions w join rx on rx.run = w.id where rx.who = 'target'
              and (w.status <> 'cancelled' or w.error_category is distinct from 'customer_erased' or w.needs_manual or w.finished_at is null)) then
    raise exception 'TEST_FAIL: an erased customer''s failed run is not ended (cancelled, customer_erased, nothing left for a person): %', pg_temp.state('target') -> 'runs';
  end if;
  if exists (select 1 from public.automation_dead_letters d join rx on rx.dl = d.id where rx.who = 'target'
              and (d.status <> 'dismissed' or d.reason <> '[removed]' or d.resolved_at is null)) then
    raise exception 'TEST_FAIL: an erased customer''s dead letter is still open or keeps its words: %', pg_temp.state('target') -> 'dead_letters';
  end if;
end $$;

-- the customer who was not erased is retried exactly as before, each way
do $$
declare r record; v text;
begin
  perform pg_temp.as_admin(); set local role authenticated;
  select * into r from rx where who = 'kept' and kind = 'sent_a';
  v := pg_temp.try(format('select public.zella_retry_event(%L, %L)', r.ev, 'Test retry'));
  if v not like 'ERR:NOT_RETRYABLE: 1 step(s) of an earlier run already succeeded%' then raise exception 'TEST_FAIL: the kept customer''s sent event: %', v; end if;
  select * into r from rx where who = 'kept' and kind = 'clean_a';
  v := pg_temp.try(format('select public.zella_retry_event(%L, %L)', r.ev, 'Test retry'));
  if v <> 'queued' or (select status || ':' || attempts from public.automation_events where id = r.ev) <> 'received:0' then
    raise exception 'TEST_FAIL: a. a clean failed event of a customer who was not erased is no longer sent back: %', v; end if;
  select * into r from rx where who = 'kept' and kind = 'clean_b';
  v := pg_temp.try(format('select public.zella_admin_run_retry(%L, %L, %L)::text', 'workflow', r.run, 'Test retry'));
  if v::jsonb <> '{"requeued": true}'::jsonb or (select status || ':' || attempts from public.automation_events where id = r.ev) <> 'received:5' then
    raise exception 'TEST_FAIL: b. a clean failed run of a customer who was not erased is no longer sent back: %', v; end if;
  select * into r from rx where who = 'kept' and kind = 'rejected_b';
  v := pg_temp.try(format('select public.zella_admin_run_retry(%L, %L, %L)::text', 'workflow', r.run, 'Test retry'));
  if v::jsonb <> '{"requeued": true}'::jsonb or (select status || ':' || attempts from public.automation_events where id = r.ev) <> 'received:5' then
    raise exception 'TEST_FAIL: b. a rejected event of a customer who was not erased is no longer sent back: %', v; end if;
  reset role;
  perform pg_temp.as_owner(); set local role authenticated;
  select * into r from rx where who = 'kept' and kind = 'clean_c';
  v := pg_temp.try(format('select public.zella_retry_dead_letter(%L)::text', r.dl));
  reset role;
  if v <> 'true' or (select status || ':' || attempts from public.automation_events where id = r.ev) <> 'received:0'
     or (select status from public.automation_dead_letters where id = r.dl) <> 'retried' then
    raise exception 'TEST_FAIL: c. a dead letter of a customer who was not erased is no longer retried: %', v; end if;
  -- an event the erasure ended keeps its status, whoever writes it (trigger zella_erased_event_final); its payload can
  -- still be redacted again, and it can still be deleted
  select * into r from rx where who = 'target' and kind = 'sent_a';
  v := pg_temp.try(format('update public.automation_events set status = %L where id = %L returning status', 'received', r.ev));
  if v not like 'ERR:NOT_RETRYABLE: This event is about a customer who was erased%' then raise exception 'TEST_FAIL: an erased customer''s event changed its status: %', v; end if;
  v := pg_temp.try(format('update public.automation_events set payload = %L where id = %L returning status', '{}', r.ev));
  if v <> 'rejected' then raise exception 'TEST_FAIL: an erased customer''s event can no longer be redacted again: %', v; end if;
  -- the worker's claim takes the four sent back, and none of the erased customer's
  select string_agg(rx.who || ' ' || rx.kind, ', ' order by rx.who, rx.kind) into v from public.zella_claim_events(100) c join rx on rx.ev = c.id;
  if v is distinct from 'kept clean_a, kept clean_b, kept clean_c, kept rejected_b' then
    raise exception 'TEST_FAIL: the worker claimed an erased customer''s event, or not the four sent back: %', v;
  end if;
end $$;
rollback;
