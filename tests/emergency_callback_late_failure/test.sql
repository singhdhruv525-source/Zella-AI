-- sql/zella_emergency_callback_late_failure.sql: an emergency call's one open callback keeps its "EMERGENCY - " words and
-- urgency when the transfer failure is reported late, in either order (owner decision D-108, 5 Dec 2026; AI-20, D-95).
-- Two businesses (TEN-7). Fake data only (SEC-4); nothing is sent (NN-3). Every case is checked and listed; the file
-- fails at the end if any case failed. Everything is rolled back.
\set ON_ERROR_STOP on
begin;
create temp table zt_result (n serial, name text, ok boolean, detail text);
-- A and B pass calls to a person (transfer on), so an emergency asks for a transfer that the provider reports later
insert into public.businesses (id, name) values ('f4000000-0000-0000-0000-0000000000ea', 'Emergency A'),
  ('f4000000-0000-0000-0000-0000000000eb', 'Emergency B');
insert into public.ai_agents (id, business_id, name, agent_type, is_default) values
  ('f5000000-0000-0000-0000-0000000000ea', 'f4000000-0000-0000-0000-0000000000ea', 'Receptionist', 'receptionist', true),
  ('f5000000-0000-0000-0000-0000000000eb', 'f4000000-0000-0000-0000-0000000000eb', 'Receptionist', 'receptionist', true);
insert into public.ai_agent_configs (agent_id, business_id, business_context, escalation_rules) values
  ('f5000000-0000-0000-0000-0000000000ea', 'f4000000-0000-0000-0000-0000000000ea', '{}', '{"transfer_enabled": true, "transfer_number": "+15555550181", "transfer_open_hours_only": false}'),
  ('f5000000-0000-0000-0000-0000000000eb', 'f4000000-0000-0000-0000-0000000000eb', '{}', '{"transfer_enabled": true, "transfer_number": "+15555550182", "transfer_open_hours_only": false}');

create temp view zt_open as
  select c.external_call_id, b.* from public.callbacks b join public.calls c on c.id = b.call_id
   where b.status not in ('completed', 'cancelled', 'needs_review');
create function pg_temp.zt_seen(p_ext text) returns text language sql as $$
  select coalesce(string_agg(b.reason || '/' || b.priority || '/' || b.status || '/' || coalesce(b.summary, '-') || '/' || coalesce(b.note, '-'), ' | ' order by b.created_at), 'none')
    from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = p_ext $$;
create function pg_temp.zt_check(p_name text, p_ok boolean, p_detail text) returns void language sql as $$
  insert into zt_result (name, ok, detail) values (p_name, coalesce(p_ok, false), p_detail) $$;
-- exactly one callback for the call (open, none cancelled), urgent, its summary the emergency words, the transfer's
-- words kept in its note
create function pg_temp.zt_emergency_kept(p_name text, p_ext text, p_emergency text, p_note text) returns void language plpgsql as $$
declare n_open integer; n_all integer; r record;
begin
  select count(*) into n_open from zt_open where external_call_id = p_ext;
  select count(*) into n_all from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = p_ext;
  select * into r from zt_open where external_call_id = p_ext limit 1;
  perform pg_temp.zt_check(p_name, n_open = 1 and n_all = 1 and r.priority = 'urgent' and r.summary like 'EMERGENCY - ' || p_emergency || '%'
    and position(p_note in coalesce(r.note, '')) > 0, n_open || ' open of ' || n_all || ': ' || pg_temp.zt_seen(p_ext));
end $$;

do $$
declare r jsonb; v_call uuid; before_b text; before_bb text; v_err text; i integer;
begin
  -- 1. the owner's case: an emergency (urgent "EMERGENCY - " needs_human callback of the call, by the system), the
  --    assistant starts the transfer, and the provider reports it failed later
  r := public.zella_ai_voice('zt-em-1', 'f4000000-0000-0000-0000-0000000000ea', 'emergency', '{"phone": "+15555550171", "caller_number": "+15555550171", "summary": "Water pouring through the ceiling"}');
  update public.calls set transfer_status = 'failed' where external_call_id = 'zt-em-1';
  perform pg_temp.zt_emergency_kept('emergency, then the provider reports the transfer failed: the emergency callback stays, urgent, nothing cancelled',
    'zt-em-1', 'Water pouring through the ceiling', 'transfer did not connect');

  -- 2. the other order: the provider reports the failed transfer first, then the emergency is reported on the same call
  insert into public.calls (business_id, direction, status, external_call_id, from_number, transfer_status)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-2', '+15555550172', 'attempted');
  update public.calls set transfer_status = 'failed' where external_call_id = 'zt-em-2';
  r := public.zella_ai_voice('zt-em-2', 'f4000000-0000-0000-0000-0000000000ea', 'emergency', '{"phone": "+15555550172", "caller_number": "+15555550172", "summary": "Gas smell in the kitchen"}');
  perform pg_temp.zt_emergency_kept('failed transfer reported first, then the emergency: one urgent callback with the emergency words',
    'zt-em-2', 'Gas smell in the kitchen', 'transfer did not connect');

  -- 3. an emergency, then the provider reports no one available: the same one callback
  r := public.zella_ai_voice('zt-em-3', 'f4000000-0000-0000-0000-0000000000ea', 'emergency', '{"phone": "+15555550173", "caller_number": "+15555550173", "summary": "Boiler leaking"}');
  update public.calls set transfer_status = 'no_one_available' where external_call_id = 'zt-em-3';
  perform pg_temp.zt_emergency_kept('emergency, then no one available: the emergency callback stays', 'zt-em-3', 'Boiler leaking', 'transfer did not connect');

  -- 4. the shared writer called directly in the other order: transfer_failed first, then the emergency words
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-4', '+15555550174') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550174', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550174', 'needs_human', 'urgent', 'EMERGENCY - Smoke in the hall', null, null, v_call, null, 'system', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550174', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  perform pg_temp.zt_emergency_kept('writer: transfer_failed, the emergency, transfer_failed again: the emergency words win', 'zt-em-4', 'Smoke in the hall', 'The transfer did not connect.');
  perform pg_temp.zt_check('writer: the transfer words are in the note once',
    (select count(*) = 0 from zt_open where external_call_id = 'zt-em-4' and note like '%transfer did not connect.%transfer did not connect.%'), pg_temp.zt_seen('zt-em-4'));

  -- 4b. the same reason: an open generic needs_human callback of the call, then the emergency (also needs_human). The
  --     emergency's words become the summary and the earlier words go to the note, as with the other reason (CodeAnt
  --     on #292)
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-4b', '+15555550184') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550184', 'needs_human', 'high', 'The caller asked for a person.', null, null, v_call, null, 'system', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550184', 'needs_human', 'urgent', 'EMERGENCY - Sparks from the socket', null, null, v_call, null, 'system', null);
  perform pg_temp.zt_emergency_kept('same reason: a person asked for, then the emergency: the emergency words win, the earlier ones in the note',
    'zt-em-4b', 'Sparks from the socket', 'The caller asked for a person.');

  -- 5. not an emergency: a person was asked for (system needs_human), then the provider reports the transfer failed.
  --    One urgent callback with both reasons' words, as for no one available (D-95), none cancelled
  insert into public.calls (business_id, direction, status, external_call_id, from_number, escalation_reason, transfer_status)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-5', '+15555550175', 'Caller is upset', 'attempted') returning id into v_call;
  update public.calls set needs_human = true where id = v_call;
  update public.calls set transfer_status = 'failed' where id = v_call;
  perform pg_temp.zt_check('not an emergency, failed reported late: one urgent callback with both reasons, none cancelled',
    -- the one callback of the call, open by exactly zt_open's rule (needs_review counts as closed; CodeAnt on #292)
    (select count(*) = 1 from public.callbacks b where b.call_id = v_call)
    and (select count(*) = 1 and bool_and(b.priority = 'urgent'
            and position('Caller is upset' in coalesce(b.summary, '') || ' ' || coalesce(b.note, '')) > 0
            and position('transfer did not connect' in coalesce(b.summary, '') || ' ' || coalesce(b.note, '')) > 0)
       from zt_open b where b.call_id = v_call), pg_temp.zt_seen('zt-em-5'));

  -- 6. a person took the call: the system needs_human callback is still closed, as before
  insert into public.calls (business_id, direction, status, external_call_id, from_number, escalation_reason, transfer_status)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-6', '+15555550176', 'Wants the manager', 'attempted') returning id into v_call;
  update public.calls set needs_human = true where id = v_call;
  update public.calls set transfer_status = 'connected' where id = v_call;
  perform pg_temp.zt_check('transfer connected: the callback is closed as before',
    (select count(*) = 1 and bool_and(b.status = 'cancelled' and b.outcome = 'transfer_connected') from public.callbacks b where b.call_id = v_call), pg_temp.zt_seen('zt-em-6'));

  -- 7. the same caller's other call keeps its own callback: emergency on 7a, a failed transfer on 7b
  r := public.zella_ai_voice('zt-em-7a', 'f4000000-0000-0000-0000-0000000000ea', 'emergency', '{"phone": "+15555550177", "caller_number": "+15555550177", "summary": "Window smashed"}');
  insert into public.calls (business_id, direction, status, external_call_id, from_number, transfer_status)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-7b', '+15555550177', 'attempted');
  update public.calls set transfer_status = 'failed' where external_call_id = 'zt-em-7b';
  perform pg_temp.zt_check('same caller, other call: the emergency callback of the first call is untouched',
    -- nothing of call 7b reaches it; its own earlier words (the call's escalation reason) are kept in its note since the
    -- same-reason merge (CodeAnt on #292)
    (select count(*) = 1 and bool_and(priority = 'urgent' and summary like 'EMERGENCY - Window smashed%' and coalesce(note, '') not like '%transfer%'
                                      and coalesce(note, '') not like '%Number given%') from zt_open where external_call_id = 'zt-em-7a'),
    pg_temp.zt_seen('zt-em-7a'));
  perform pg_temp.zt_check('same caller, other call: its own urgent transfer_failed callback',
    (select count(*) = 1 and bool_and(reason = 'transfer_failed' and priority = 'urgent' and summary like '%transfer did not connect%') from zt_open where external_call_id = 'zt-em-7b'),
    pg_temp.zt_seen('zt-em-7b'));

  -- 9. an emergency that gives another number to call back, then the provider reports the transfer failed late (review
  --    of #292). #725 keeps two callbacks: the emergency's, urgent, to the number given, and the call's plain one to the
  --    caller ID. The late failure lands on the emergency's, every time (#278's pick: the most urgent first), its words
  --    and urgency kept and the transfer's words in its note; the caller ID's is left as it was; nothing cancelled
  r := public.zella_ai_voice('zt-em-9', 'f4000000-0000-0000-0000-0000000000ea', 'emergency', '{"phone": "+15555550199", "caller_number": "+15555550179", "summary": "Pipe burst upstairs"}');
  update public.calls set transfer_status = 'failed' where external_call_id = 'zt-em-9';
  perform pg_temp.zt_check('emergency giving another number, then a late failure: the emergency callback (to the number given) keeps its words and urgency and gets the transfer''s words',
    (select count(*) = 1 from zt_open b where b.external_call_id = 'zt-em-9' and b.contact_number = '+15555550199' and b.priority = 'urgent'
       and b.summary like 'EMERGENCY - Pipe burst upstairs%' and position('transfer did not connect' in coalesce(b.note, '')) > 0),
    pg_temp.zt_seen('zt-em-9'));
  perform pg_temp.zt_check('emergency giving another number: the caller ID''s callback is left as it was, and none is cancelled',
    (select count(*) = 1 from zt_open b where b.external_call_id = 'zt-em-9' and b.contact_number = '+15555550179' and b.priority = 'high'
       and coalesce(b.note, '') = '')
    and (select count(*) from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-em-9') = 2
    and not exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-em-9' and b.status = 'cancelled'),
    pg_temp.zt_seen('zt-em-9'));

  -- 10. the other order of case 9 (CodeAnt on #292, D-108): the provider reports the failed transfer first, on the caller
  --     ID, then the emergency is reported giving another number to call back. The emergency keeps its own callback to
  --     the number given (#725 case 8's rule), urgent, with its words, and the transfer's words in its note; the caller
  --     ID's transfer callback stays open (as the caller ID's stays in case 9); nothing cancelled
  insert into public.calls (business_id, direction, status, external_call_id, from_number, transfer_status)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-10', '+15555550190', 'attempted');
  update public.calls set transfer_status = 'failed' where external_call_id = 'zt-em-10';
  r := public.zella_ai_voice('zt-em-10', 'f4000000-0000-0000-0000-0000000000ea', 'emergency', '{"phone": "+15555550191", "caller_number": "+15555550190", "summary": "Fire alarm going off"}');
  perform pg_temp.zt_check('failed transfer on the caller ID first, then an emergency giving another number: the emergency has its own urgent callback to that number, its words kept and the transfer''s in its note',
    (select count(*) = 1 from zt_open b where b.external_call_id = 'zt-em-10' and public.zella_digits(b.contact_number) = public.zella_digits('+15555550191') and b.priority = 'urgent'
       and b.summary like 'EMERGENCY - Fire alarm going off%' and position('transfer did not connect' in coalesce(b.note, '')) > 0),
    pg_temp.zt_seen('zt-em-10'));
  -- exactly one callback to the caller ID, exactly as the failed transfer made it, with the voice tool's own request in
  -- its note once; two callbacks for the call in all (CodeAnt nitpick on #292: any count and any contents passed)
  perform pg_temp.zt_check('that order: the caller ID''s transfer callback stays open, exactly one and as it was, and nothing is cancelled',
    (select count(*) = 1 and bool_and(b.reason = 'transfer_failed' and b.priority = 'urgent' and b.contact_number = '+15555550190'
                                      and b.summary like 'The caller asked for a person but the transfer did not connect.%'
                                      and b.note = 'Also: emergency')
       from zt_open b where b.external_call_id = 'zt-em-10' and public.zella_digits(b.contact_number) = public.zella_digits('+15555550190'))
    and (select count(*) = 2 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-em-10')
    and not exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'zt-em-10' and b.status = 'cancelled'),
    pg_temp.zt_seen('zt-em-10'));
  -- the same through the shared writer alone (transfer_failed, then the emergency to another number)
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-10w', '+15555550192') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550192', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550193', 'needs_human', 'urgent', 'EMERGENCY - Roof caved in', null, null, v_call, null, 'system', null);
  perform pg_temp.zt_check('writer: transfer_failed on the caller ID, then the emergency to another number: one callback each, the emergency''s to its own number with the transfer''s words',
    (select count(*) = 1 from zt_open b where b.call_id = v_call and public.zella_digits(b.contact_number) = public.zella_digits('+15555550193') and b.priority = 'urgent'
       and b.summary like 'EMERGENCY - Roof caved in%' and position('transfer did not connect' in coalesce(b.note, '')) > 0)
    and (select count(*) = 1 from zt_open b where b.call_id = v_call and public.zella_digits(b.contact_number) = public.zella_digits('+15555550192')
       and b.reason = 'transfer_failed' and coalesce(b.summary, '') not like 'EMERGENCY - %')
    and (select count(*) = 2 from public.callbacks b where b.call_id = v_call),
    pg_temp.zt_seen('zt-em-10w'));

  -- 11. the emergency's own callback to the number given meets another live callback with the same key (business,
  --     number, reason, customer: an earlier call of the same customer asked for a person at that number). The insert
  --     lands on it (on conflict), and the transfer's words this file collected for the emergency's note must be kept
  --     there, once, never dropped (CodeAnt nitpick on #292: the conflict's update ignored excluded.note)
  insert into public.customers (id, business_id, first_name, phone)
  values ('f6000000-0000-0000-0000-0000000000e1', 'f4000000-0000-0000-0000-0000000000ea', 'Dana', '+15555550195');
  insert into public.calls (business_id, direction, status, external_call_id, from_number, customer_id)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-11y', '+15555550195', 'f6000000-0000-0000-0000-0000000000e1') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550195', 'needs_human', 'high', 'Wants to talk about the invoice.', null,
    'f6000000-0000-0000-0000-0000000000e1', v_call, null, 'phone_assistant', null);
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-11', '+15555550194') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550194', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  for i in 1 .. 2 loop   -- the emergency reported twice: its words are added once
    perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550195', 'needs_human', 'urgent', 'EMERGENCY - Basement flooding', null,
      'f6000000-0000-0000-0000-0000000000e1', v_call, null, 'phone_assistant', null);
  end loop;
  perform pg_temp.zt_check('an emergency that lands on another live callback of the same key keeps the transfer''s words in its note',
    (select count(*) = 1 from public.callbacks b where b.business_id = 'f4000000-0000-0000-0000-0000000000ea' and b.customer_id = 'f6000000-0000-0000-0000-0000000000e1'
       and b.reason = 'needs_human' and b.status not in ('completed', 'cancelled', 'needs_review') and b.priority = 'urgent'
       and b.summary like 'EMERGENCY - Basement flooding%' and position('Also: The transfer did not connect.' in coalesce(b.note, '')) > 0),
    (select coalesce(string_agg(b.reason || '/' || b.priority || '/' || coalesce(b.summary, '-') || '/' || coalesce(b.note, '-'), ' | '), 'none')
       from public.callbacks b where b.customer_id = 'f6000000-0000-0000-0000-0000000000e1'));
  perform pg_temp.zt_check('and reported twice, the transfer''s words are in the note once',
    (select (length(b.note) - length(replace(b.note, 'Also: The transfer did not connect.', ''))) / length('Also: The transfer did not connect.') = 1
       from public.callbacks b where b.customer_id = 'f6000000-0000-0000-0000-0000000000e1' and b.reason = 'needs_human'
        and b.status not in ('completed', 'cancelled', 'needs_review')),
    (select coalesce(string_agg(coalesce(b.note, '-'), ' | '), 'none') from public.callbacks b where b.customer_id = 'f6000000-0000-0000-0000-0000000000e1'));

  -- 12. a full note (reviews of #292, QA-3): the kept callback's note is near 1,000 characters when the conflict adds
  --     words to it. The oldest words go, never the newest: (a) the transfer's words the emergency brings, and (b) the
  --     "The caller also asked for a person." sentence a later request adds to an emergency callback. The note keeps
  --     its newest end, starts with the marker "… " once, and stays within 1,000 characters
  insert into public.customers (id, business_id, first_name, phone) values
    ('f6000000-0000-0000-0000-0000000000e2', 'f4000000-0000-0000-0000-0000000000ea', 'Eli', '+15555550196'),
    ('f6000000-0000-0000-0000-0000000000e3', 'f4000000-0000-0000-0000-0000000000ea', 'Fay', '+15555550197');
  -- (a) an earlier plain callback of the same key with a long note, then the emergency with the transfer's words
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550196', 'needs_human', 'high', 'Wants a quote.', null,
    'f6000000-0000-0000-0000-0000000000e2', null, null, 'staff', null);
  update public.callbacks set note = 'START ' || repeat('o', 970) || ' END-NEWEST' where customer_id = 'f6000000-0000-0000-0000-0000000000e2';
  insert into public.calls (business_id, direction, status, external_call_id, from_number)
  values ('f4000000-0000-0000-0000-0000000000ea', 'inbound', 'answered', 'zt-em-12', '+15555550198') returning id into v_call;
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550198', 'transfer_failed', 'urgent', 'The transfer did not connect.', null, null, v_call, null, 'system', null);
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550196', 'needs_human', 'urgent', 'EMERGENCY - Sparks from the panel', null,
    'f6000000-0000-0000-0000-0000000000e2', v_call, null, 'phone_assistant', null);
  perform pg_temp.zt_check('a full note: the transfer''s words are added, the oldest words go, the newest stay, within 1,000 characters',
    (select count(*) = 1 and bool_and(length(b.note) <= 1000 and b.note like '… %' and b.note not like '%START%' and position('END-NEWEST' in b.note) > 0
                                      and right(b.note, length('Also: The transfer did not connect.')) = 'Also: The transfer did not connect.'
                                      and b.summary like 'EMERGENCY - Sparks from the panel%')
       from public.callbacks b where b.customer_id = 'f6000000-0000-0000-0000-0000000000e2' and b.status not in ('completed', 'cancelled', 'needs_review')),
    (select coalesce(string_agg(length(b.note) || ' ' || left(b.note, 12) || ' ... ' || right(b.note, 60), ' | '), 'none') from public.callbacks b where b.customer_id = 'f6000000-0000-0000-0000-0000000000e2'));
  -- (b) an open emergency callback with a long note, then a plain request of the same key: the sentence is kept
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550197', 'needs_human', 'urgent', 'EMERGENCY - Smoke in the hallway', null,
    'f6000000-0000-0000-0000-0000000000e3', null, null, 'staff', null);
  update public.callbacks set note = '… ' || repeat('p', 975) || ' END-NEWEST' where customer_id = 'f6000000-0000-0000-0000-0000000000e3';
  perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000ea', '+15555550197', 'needs_human', 'high', 'Asked for a person.', null,
    'f6000000-0000-0000-0000-0000000000e3', null, null, 'staff', null);
  perform pg_temp.zt_check('a full emergency note: "The caller also asked for a person." is kept at its end, the marker once, within 1,000 characters',
    (select count(*) = 1 and bool_and(length(b.note) <= 1000 and b.note like '… %' and b.note not like '… … %' and position('END-NEWEST' in b.note) > 0
                                      and right(b.note, length('The caller also asked for a person.')) = 'The caller also asked for a person.'
                                      and b.summary like 'EMERGENCY - Smoke in the hallway%')
       from public.callbacks b where b.customer_id = 'f6000000-0000-0000-0000-0000000000e3' and b.status not in ('completed', 'cancelled', 'needs_review')),
    (select coalesce(string_agg(length(b.note) || ' ' || left(b.note, 12) || ' ... ' || right(b.note, 60), ' | '), 'none') from public.callbacks b where b.customer_id = 'f6000000-0000-0000-0000-0000000000e3'));

  -- 8. another business: B's emergency with a late failure gets its own one callback; nothing of A's changes (TEN-7)
  select string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status, ',' order by id) into before_b
    from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000ea';
  r := public.zella_ai_voice('zt-em-8', 'f4000000-0000-0000-0000-0000000000eb', 'emergency', '{"phone": "+15555550171", "caller_number": "+15555550171", "summary": "Flooded basement"}');
  update public.calls set transfer_status = 'failed' where external_call_id = 'zt-em-8';
  perform pg_temp.zt_emergency_kept('another business: its own emergency callback stays, urgent', 'zt-em-8', 'Flooded basement', 'transfer did not connect');
  perform pg_temp.zt_check('another business: A''s callbacks unchanged',
    before_b = (select string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status, ',' order by id)
                  from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000ea'), 'A changed');
  -- B's writer naming A's emergency call changes nothing of A's, and puts no callback under B either (TEN-7; CodeAnt
  -- on #292: checking A alone would pass a write accepted under B)
  select id into v_call from public.calls where external_call_id = 'zt-em-1';
  select coalesce(string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status, ',' order by id), 'none') into before_bb
    from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000eb';
  begin
    perform public.zella_create_callback('f4000000-0000-0000-0000-0000000000eb', '+15555550171', 'transfer_failed', 'urgent', 'EMERGENCY - Wrong business', null, null, v_call, null, 'system', null);
    v_err := 'accepted';
  -- refused by the tenant link check, and only by it: exactly TENANT_MISMATCH (23514), so another error can't pass
  exception when others then v_err := sqlstate || ' ' || sqlerrm;
  end;
  perform pg_temp.zt_check('another business: a writer naming A''s call is refused (TENANT_MISMATCH) and changes nothing of A''s',
    v_err like '23514 TENANT_MISMATCH: %'
    and before_b = (select string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status, ',' order by id)
                  from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000ea'), v_err || ' / ' || pg_temp.zt_seen('zt-em-1'));
  perform pg_temp.zt_check('another business: that writer adds or changes no callback of B''s either (TEN-7)',
    before_bb = (select coalesce(string_agg(id || reason || priority || coalesce(summary, '') || coalesce(note, '') || status, ',' order by id), 'none')
                   from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000eb'),
    (select coalesce(string_agg(reason || '/' || coalesce(summary, '-'), ' | '), 'none') from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000eb'));
end $$;

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else ': ' || detail end from zt_result order by n;
select (select count(*) filter (where ok)) || ' passed, ' || (select count(*) filter (where not ok)) || ' failed' from zt_result;
do $$ begin
  if exists (select 1 from zt_result where not ok) then raise exception 'emergency callback late failure: % case(s) failed', (select count(*) from zt_result where not ok); end if;
end $$;
rollback;
