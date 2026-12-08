-- sql/zella_one_callback_per_transfer.sql: a refused or failed transfer leaves exactly one open callback for the call
-- (owner decision D-95, 5 Dec 2026; AI-20). Three businesses (TEN-7). Fake data only (SEC-4); nothing is sent (NN-3).
-- Every case is checked and listed; the file fails at the end if any case failed. Everything is rolled back.
\set ON_ERROR_STOP on
begin;
create temp table zt_result (n serial, name text, ok boolean, detail text);
-- A switched transfers off (the refusal fallback of #235); C has no transfer number (the "nobody available" step);
-- B is another business with transfers off, for the cross tenant cases
insert into public.businesses (id, name) values ('f4000000-0000-0000-0000-00000000000a', 'One callback A'),
  ('f4000000-0000-0000-0000-00000000000b', 'One callback B'), ('f4000000-0000-0000-0000-00000000000c', 'One callback C');
insert into public.ai_agents (id, business_id, name, agent_type, is_default) values
  ('f5000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-00000000000a', 'Receptionist', 'receptionist', true),
  ('f5000000-0000-0000-0000-00000000000b', 'f4000000-0000-0000-0000-00000000000b', 'Receptionist', 'receptionist', true),
  ('f5000000-0000-0000-0000-00000000000c', 'f4000000-0000-0000-0000-00000000000c', 'Receptionist', 'receptionist', true);
insert into public.ai_agent_configs (agent_id, business_id, business_context, escalation_rules) values
  ('f5000000-0000-0000-0000-00000000000a', 'f4000000-0000-0000-0000-00000000000a', '{"disabled_tools": ["transfer_to_human"]}', '{"transfer_enabled": true, "transfer_number": "+15555550191", "transfer_open_hours_only": false}'),
  ('f5000000-0000-0000-0000-00000000000b', 'f4000000-0000-0000-0000-00000000000b', '{"disabled_tools": ["transfer_to_human"]}', '{"transfer_enabled": true, "transfer_number": "+15555550192", "transfer_open_hours_only": false}'),
  ('f5000000-0000-0000-0000-00000000000c', 'f4000000-0000-0000-0000-00000000000c', '{}', '{"transfer_enabled": false}');

-- open callbacks of one call, and a short picture of them for the failure text
create temp view zt_open as
  select c.external_call_id, b.* from public.callbacks b join public.calls c on c.id = b.call_id
   where b.status not in ('completed', 'cancelled', 'needs_review');
create function pg_temp.zt_seen(p_ext text) returns text language sql as $$
  select coalesce(string_agg(reason || '/' || priority || '/' || coalesce(summary, '-') || '/' || coalesce(note, '-'), ' | ' order by created_at), 'none')
    from zt_open where external_call_id = p_ext $$;
create function pg_temp.zt_check(p_name text, p_ok boolean, p_detail text) returns void language sql as $$
  insert into zt_result (name, ok, detail) values (p_name, coalesce(p_ok, false), p_detail) $$;
-- exactly one open callback for the call, urgent, with both reasons' words somewhere in its summary or note
create function pg_temp.zt_one_urgent(p_name text, p_ext text, p_words text[]) returns void language plpgsql as $$
declare n integer; r record; w text; missing text := '';
begin
  select count(*) into n from zt_open where external_call_id = p_ext;
  select * into r from zt_open where external_call_id = p_ext limit 1;
  foreach w in array p_words loop
    if position(w in coalesce(r.summary, '') || ' ' || coalesce(r.note, '')) = 0 then missing := missing || ' [' || w || ']'; end if;
  end loop;
  perform pg_temp.zt_check(p_name, n = 1 and r.priority = 'urgent' and missing = '',
    n || ' open: ' || pg_temp.zt_seen(p_ext) || case when missing <> '' then '; missing' || missing else '' end);
end $$;

do $$
declare r jsonb; v_call uuid; v_other uuid; n integer; before_a text;
begin
  -- 1. the refusal fallback (#235, legacy action): the calls trigger's transfer_failed, then the fallback's needs_human
  r := public.zella_ai_voice('zt-one-1', 'f4000000-0000-0000-0000-00000000000a', 'transfer', '{"phone": "+15555550141", "caller_number": "+15555550141", "reason": "Wants the manager"}');
  perform pg_temp.zt_one_urgent('refused transfer (legacy action): one urgent callback with both reasons', 'zt-one-1',
    array['transfer did not connect', 'Wants the manager']);

  -- 2. the refusal fallback through the Brain's transfer_to_human, and its repeat (idempotent)
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f4000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-one-2', '+15555550142');
  r := public.zella_ai_tool('zt-one-2', 'f4000000-0000-0000-0000-00000000000a', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-one-2-k');
  r := public.zella_ai_tool('zt-one-2', 'f4000000-0000-0000-0000-00000000000a', 'transfer_to_human', '{"reason": "customer_requests_human"}', 'zt-one-2-k');
  perform pg_temp.zt_one_urgent('refused transfer (Brain, asked twice): one urgent callback', 'zt-one-2', array['transfer did not connect']);

  -- 3. production's "nobody available" step (no transfer number): the same two writers in the same order
  r := public.zella_ai_voice('zt-one-3', 'f4000000-0000-0000-0000-00000000000c', 'transfer', '{"phone": "+15555550143", "caller_number": "+15555550143", "reason": "Billing question"}');
  perform pg_temp.zt_one_urgent('nobody available: one urgent callback with both reasons', 'zt-one-3', array['transfer did not connect', 'Billing question']);

  -- 4. the other order: the call is marked for a person first (needs_human, high), then the transfer finds nobody
  insert into public.calls (business_id, direction, status, external_call_id, from_number, escalation_reason)
  values ('f4000000-0000-0000-0000-00000000000c', 'inbound', 'answered', 'zt-one-4', '+15555550144', 'Caller is upset') returning id into v_call;
  update public.calls set needs_human = true where id = v_call;
  update public.calls set transfer_status = 'no_one_available' where id = v_call;
  perform pg_temp.zt_one_urgent('marked for a person, then nobody available: one urgent callback with both reasons', 'zt-one-4',
    array['Caller is upset', 'transfer did not connect']);

  -- 5. the shared writer called directly, in both orders
  insert into public.calls (business_id, direction, status, external_call_id, from_number) values
    ('f4000000-0000-0000-0000-00000000000c', 'inbound', 'answered', 'zt-one-5a', '+15555550145') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550145', 'needs_human', 'high', 'Asked for a person.', null, null, v_call, null, 'phone_assistant', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550145', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  perform pg_temp.zt_one_urgent('writer: needs_human then transfer_failed', 'zt-one-5a', array['Asked for a person.', 'The transfer did not connect.']);
  insert into public.calls (business_id, direction, status, external_call_id, from_number) values
    ('f4000000-0000-0000-0000-00000000000c', 'inbound', 'answered', 'zt-one-5b', '+15555550146') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550146', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550146', 'needs_human', 'high', 'Asked for a person.', null, null, v_call, null, 'phone_assistant', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550146', 'needs_human', 'high', 'Asked for a person.', null, null, v_call, null, 'phone_assistant', null);
  perform pg_temp.zt_one_urgent('writer: transfer_failed then needs_human (twice)', 'zt-one-5b', array['The transfer did not connect.', 'Asked for a person.']);
  select count(*) into n from zt_open where external_call_id = 'zt-one-5b' and note like '%Asked for a person.%Asked for a person.%';
  perform pg_temp.zt_check('writer: a repeated reason is added to the note once', n = 0, pg_temp.zt_seen('zt-one-5b'));

  -- 6. the provider reports a failed transfer after the assistant queued its own needs_human callback (created by
  --    'ai', which the calls trigger does not replace)
  insert into public.calls (business_id, direction, status, external_call_id, from_number, transfer_status) values
    ('f4000000-0000-0000-0000-00000000000c', 'inbound', 'answered', 'zt-one-6', '+15555550147', 'attempted') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550147', 'needs_human', 'high', 'Asked for a person.', null, null, v_call, null, 'phone_assistant', null);
  update public.calls set transfer_status = 'failed' where id = v_call;
  perform pg_temp.zt_one_urgent('provider reports failed: one urgent callback', 'zt-one-6', array['Asked for a person.', 'transfer did not connect']);

  -- 7. an emergency, then a refused transfer on the same call: the emergency callback keeps its words and urgency, and
  --    the transfer's words are added as a note
  r := public.zella_ai_voice('zt-one-7', 'f4000000-0000-0000-0000-00000000000a', 'emergency', '{"phone": "+15555550148", "caller_number": "+15555550148", "summary": "Water pouring through the ceiling"}');
  r := public.zella_ai_voice('zt-one-7', 'f4000000-0000-0000-0000-00000000000a', 'transfer', '{"phone": "+15555550148", "reason": "customer_requests_human"}');
  perform pg_temp.zt_one_urgent('emergency then refused transfer: one urgent callback', 'zt-one-7', array['transfer did not connect']);
  perform pg_temp.zt_check('emergency then refused transfer: the emergency words stay the summary',
    exists (select 1 from zt_open where external_call_id = 'zt-one-7' and summary like 'EMERGENCY - Water pouring through the ceiling%'), pg_temp.zt_seen('zt-one-7'));

  -- 8. a different call from the same caller keeps its own callback: call 8a is marked for a person (open needs_human);
  --    call 8b from the same number has a refused transfer
  insert into public.calls (business_id, direction, status, external_call_id, from_number, escalation_reason) values
    ('f4000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-one-8a', '+15555550149', 'First call') returning id into v_other;
  update public.calls set needs_human = true where id = v_other;
  insert into public.calls (business_id, direction, status, external_call_id, from_number) values
    ('f4000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-one-8b', '+15555550149');
  r := public.zella_ai_voice('zt-one-8b', 'f4000000-0000-0000-0000-00000000000a', 'transfer', '{"phone": "+15555550149", "reason": "Second call"}');
  perform pg_temp.zt_one_urgent('same caller, second call: its own urgent callback', 'zt-one-8b', array['transfer did not connect', 'Second call']);
  perform pg_temp.zt_check('same caller, first call: its callback is untouched',
    (select count(*) = 1 and bool_and(reason = 'needs_human' and priority = 'high' and summary = 'First call' and note is null) from zt_open where external_call_id = 'zt-one-8a'),
    pg_temp.zt_seen('zt-one-8a'));

  -- 9. another business: B's caller has the same number as A's call 1 and a refused transfer of its own. B gets one
  --    callback; nothing of A's changes (TEN-7)
  select string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status || coalesce(call_id::text, ''), ',' order by id) into before_a
    from public.callbacks where business_id = 'f4000000-0000-0000-0000-00000000000a';
  r := public.zella_ai_voice('zt-one-9', 'f4000000-0000-0000-0000-00000000000b', 'transfer', '{"phone": "+15555550141", "caller_number": "+15555550141", "reason": "Another business"}');
  perform pg_temp.zt_one_urgent('another business: its own urgent callback', 'zt-one-9', array['transfer did not connect', 'Another business']);
  perform pg_temp.zt_check('another business: A''s callbacks unchanged',
    before_a = (select string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status || coalesce(call_id::text, ''), ',' order by id)
                  from public.callbacks where business_id = 'f4000000-0000-0000-0000-00000000000a'), 'A changed');
  -- B's writer named with A's call merges nothing of A's
  select id into v_call from public.calls where external_call_id = 'zt-one-1';
  begin
    perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000b', '+15555550141', 'needs_human', 'high', 'Wrong business', null, null, v_call, null, 'system', null);
  exception when others then null;   -- refused by the tenant link checks: also fine
  end;
  perform pg_temp.zt_check('another business: a writer naming A''s call changes nothing of A''s',
    before_a = (select string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status || coalesce(call_id::text, ''), ',' order by id)
                  from public.callbacks where business_id = 'f4000000-0000-0000-0000-00000000000a'), pg_temp.zt_seen('zt-one-1'));

  -- 10. a full note (staff wrote 995 characters) keeps the new reason's words: the old note is shortened, never the
  --     new words, and the note stays within 1,000 characters (CodeAnt, PR #278)
  insert into public.calls (business_id, direction, status, external_call_id, from_number) values
    ('f4000000-0000-0000-0000-00000000000c', 'inbound', 'answered', 'zt-one-10', '+15555550149') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550149', 'needs_human', 'high', 'Asked for a person.', null, null, v_call, null, 'phone_assistant', null);
  update public.callbacks set note = repeat('n', 995) where call_id = v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', '+15555550149', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  perform pg_temp.zt_check('a full note keeps the new reason''s words, within 1,000 characters',
    exists (select 1 from zt_open where external_call_id = 'zt-one-10' and priority = 'urgent'
              and note like 'nnn%Also: The transfer did not connect.' and length(note) <= 1000),
    (select coalesce(string_agg(priority || ' ' || length(note) || ' ' || right(note, 60), ' | '), 'none') from zt_open where external_call_id = 'zt-one-10'));

  -- 11. ordered: the call is marked for a person (the calls trigger's system needs_human callback), then the emergency
  --     lands on that callback (its words become the summary; the row stays the system's), then the provider reports
  --     the transfer failed. The calls trigger cancels the system needs_human callback before it queues the urgent
  --     transfer_failed one, so the emergency's words must reach the live callback, never stay only on the cancelled
  --     row (CodeAnt nitpick on #278)
  insert into public.calls (business_id, direction, status, external_call_id, from_number, escalation_reason, transfer_status) values
    ('f4000000-0000-0000-0000-00000000000a', 'inbound', 'answered', 'zt-one-11', '+15555550150', 'Caller wants a person', 'attempted') returning id into v_call;
  update public.calls set needs_human = true where id = v_call;
  r := public.zella_ai_voice('zt-one-11', 'f4000000-0000-0000-0000-00000000000a', 'emergency', '{"phone": "+15555550150", "caller_number": "+15555550150", "summary": "Gas smell in the kitchen"}');
  perform pg_temp.zt_check('fixture: the emergency landed on the system needs_human callback',
    exists (select 1 from public.callbacks b where b.call_id = v_call and b.created_by = 'system' and b.reason = 'needs_human'
              and b.summary like 'EMERGENCY - Gas smell in the kitchen%' and b.status not in ('completed', 'cancelled', 'needs_review')),
    (select coalesce(string_agg(created_by || '/' || reason || '/' || status || '/' || coalesce(summary, '-'), ' | '), 'none') from public.callbacks b where b.call_id = v_call));
  update public.calls set transfer_status = 'failed' where id = v_call;
  perform pg_temp.zt_one_urgent('emergency, then the provider reports failed: one urgent callback', 'zt-one-11', array['transfer did not connect']);
  perform pg_temp.zt_check('emergency, then the provider reports failed: the live callback keeps the emergency words as its summary',
    exists (select 1 from zt_open where external_call_id = 'zt-one-11' and summary like 'EMERGENCY - Gas smell in the kitchen%'), pg_temp.zt_seen('zt-one-11'));

end $$;
-- the writer stays server only: signed in people and the public can't call it (SEC-7)
set local role authenticated;
do $$ begin
  begin
    perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000a', '+15555550141', 'needs_human', 'high', 'x', null, null, null, null, 'staff', null);
    perform set_config('zt.writer', 'ran', true);
  exception when insufficient_privilege then perform set_config('zt.writer', 'refused', true);
  end;
end $$;
reset role;
select pg_temp.zt_check('signed in people can''t call the writer', current_setting('zt.writer') = 'refused', current_setting('zt.writer'));
-- and the public role can't either (SEC-6, SEC-7)
select pg_temp.zt_check('the public (anon) can''t call the writer',
  not has_function_privilege('anon', 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)', 'execute'), 'anon has execute');

-- the merge's pick is deterministic (review of #292, D-108): when a call has two open callbacks of the other reason (an
-- emergency that gave another number keeps its own callback, #725), a transfer_failed lands on the most urgent one,
-- then on the one with the emergency marker, then the older, then the smaller id. Both made in one transaction (the
-- same now(), as the assistant and the calls trigger make them), in either order, on 20 calls: the random id must
-- never decide
do $$
declare v_call uuid; i integer; n1 text; n2 text; bad_n integer := 0; bad_m integer := 0; seen text := '';
begin
  for i in 1..20 loop
    -- numbers of their own per call, so #725's key (one open callback per number and reason) never joins two calls
    n1 := '+155557' || lpad((2 * i)::text, 5, '0'); n2 := '+155557' || lpad((2 * i + 1)::text, 5, '0');
    insert into public.calls (business_id, direction, status, external_call_id, from_number)
    values ('f4000000-0000-0000-0000-00000000000c', 'inbound', 'answered', 'zt-pick-' || i, n1) returning id into v_call;
    if i % 2 = 0 then
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n1, 'needs_human', 'high', 'emergency', null, null, v_call, null, 'system', null);
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n2, 'needs_human', 'urgent', 'EMERGENCY - Pipe burst', null, null, v_call, null, 'system', null);
    else
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n2, 'needs_human', 'urgent', 'EMERGENCY - Pipe burst', null, null, v_call, null, 'system', null);
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n1, 'needs_human', 'high', 'emergency', null, null, v_call, null, 'system', null);
    end if;
    perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n1, 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
    if not exists (select 1 from public.callbacks b where b.call_id = v_call and b.summary = 'EMERGENCY - Pipe burst' and b.priority = 'urgent'
                     and position('The transfer did not connect.' in coalesce(b.note, '')) > 0)
       or exists (select 1 from public.callbacks b where b.call_id = v_call and b.summary = 'emergency'
                    and (b.priority <> 'high' or coalesce(b.note, '') <> '' or b.status in ('cancelled', 'completed')))
       or (select count(*) from public.callbacks b where b.call_id = v_call) <> 2 then
      bad_n := bad_n + 1; seen := pg_temp.zt_seen('zt-pick-' || i);
    end if;
  end loop;
  perform pg_temp.zt_check('two open callbacks of one call, made at the same moment: transfer_failed lands on the urgent one, 20 of 20; the other is left as it was',
    bad_n = 0, bad_n || ' of 20 wrong, e.g. ' || seen);
  -- the same priority: the one with the emergency marker, whatever the order
  for i in 1..20 loop
    n1 := '+155558' || lpad((2 * i)::text, 5, '0'); n2 := '+155558' || lpad((2 * i + 1)::text, 5, '0');
    insert into public.calls (business_id, direction, status, external_call_id, from_number)
    values ('f4000000-0000-0000-0000-00000000000c', 'inbound', 'answered', 'zt-mark-' || i, n1) returning id into v_call;
    if i % 2 = 0 then
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n1, 'needs_human', 'urgent', 'Asked for a person.', null, null, v_call, null, 'system', null);
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n2, 'needs_human', 'urgent', 'EMERGENCY - Smoke', null, null, v_call, null, 'system', null);
    else
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n2, 'needs_human', 'urgent', 'EMERGENCY - Smoke', null, null, v_call, null, 'system', null);
      perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n1, 'needs_human', 'urgent', 'Asked for a person.', null, null, v_call, null, 'system', null);
    end if;
    perform public.zella_create_callback('f4000000-0000-0000-0000-00000000000c', n1, 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
    if not exists (select 1 from public.callbacks b where b.call_id = v_call and b.summary = 'EMERGENCY - Smoke'
                     and position('The transfer did not connect.' in coalesce(b.note, '')) > 0) then
      bad_m := bad_m + 1; seen := pg_temp.zt_seen('zt-mark-' || i);
    end if;
  end loop;
  perform pg_temp.zt_check('the same priority: transfer_failed lands on the emergency callback, 20 of 20', bad_m = 0, bad_m || ' of 20 wrong, e.g. ' || seen);
end $$;

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else ': ' || detail end from zt_result order by n;
select (select count(*) filter (where ok)) || ' passed, ' || (select count(*) filter (where not ok)) || ' failed' from zt_result;
do $$ begin
  if exists (select 1 from zt_result where not ok) then raise exception 'one callback per transfer: % case(s) failed', (select count(*) from zt_result where not ok); end if;
end $$;
rollback;
