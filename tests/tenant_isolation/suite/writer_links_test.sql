-- applies: sql/zella_tenant_writer_links.sql
-- Server writer links, part 1 (tenant isolation group G3; TEN-5, TEN-13, TEN-15): F-02, F-04, F-09, F-15, F-16 and
-- knowledge_gaps.knowledge_item_id. Each mixed record case (Business A's row naming Business B's record) is refused with
-- TENANT_MISMATCH (errcode 23514) and writes nothing; next to it, the same business control works. Fake values only.
insert into public.spam_incidents (id, business_id, channel, sender, risk_score, risk_level, action, dedupe_key)
select ('7e000000-0000-4000-8000-0000000004c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'call', '+15555550199',
       90, 'high', 'blocked', 'zti-suite-incident-' || b
  from unnest(array['a', 'b', 'c']) b;
insert into public.calendar_connections (id, business_id)
select ('7e000000-0000-4000-8000-0000000006c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid from unnest(array['a', 'b', 'c']) b;
insert into public.knowledge_gaps (id, business_id, question, question_key)
select ('7e000000-0000-4000-8000-0000000007c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'Question of ' || b, 'question of ' || b
  from unnest(array['a', 'b', 'c']) b;
insert into public.knowledge_items (id, business_id, title, answer, status)
select ('7e000000-0000-4000-8000-0000000008c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'Item of ' || b, 'Answer of ' || b, 'draft'
  from unnest(array['a', 'b', 'c']) b;

-- runs p_sql and expects the stable refusal for p_col: TENANT_MISMATCH with errcode 23514 (check_violation)
create function pg_temp.expect_mismatch(p_sql text, p_col text, p_what text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Expected TENANT_MISMATCH: %', p_what;
exception when check_violation then
  -- (zella_create_callback refuses another business's appointment itself since #725, with its own words)
  if sqlerrm not like 'TENANT_MISMATCH: ' || p_col || ' is not % of this business'
     and not (p_col = 'appointment_id' and sqlerrm = 'TENANT_MISMATCH: the appointment is not one of this business''s') then raise; end if;
end $$;
grant execute on function pg_temp.expect_mismatch(text, text, text) to authenticated, service_role;

-- ---- server writers (the service credential)
set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
-- F-04: B's knowledge gap with A's call and A's customer (the audit's proof case), and each link alone
select pg_temp.expect_mismatch($q$select public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000b', 'zti question about parking',
  '7e000000-0000-4000-8000-0000000001ca', '7e000000-0000-4000-8000-0000000000ca')$q$, 'call_id', 'F-04 B''s gap with A''s call and customer');
select pg_temp.expect_mismatch($q$select public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000b', 'zti question about parking',
  '7e000000-0000-4000-8000-0000000001cb', '7e000000-0000-4000-8000-0000000000ca')$q$, 'customer_id', 'F-04 B''s gap with A''s customer');
select pg_temp.expect_mismatch($q$select public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000b', 'zti question about parking',
  '7e000000-0000-4000-8000-0000000001ff', null)$q$, 'call_id', 'F-04 B''s gap with a call that does not exist');
-- the open question already logged for B: asked again from A's call, the upsert branch refuses too
select public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000b', 'zti open question', '7e000000-0000-4000-8000-0000000001cb', null);
select pg_temp.expect_mismatch($q$select public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000b', 'zti open question',
  '7e000000-0000-4000-8000-0000000001ca', null)$q$, 'call_id', 'F-04 the upsert of B''s open gap with A''s call');
select pg_temp.expect_mismatch($q$update public.knowledge_gaps set knowledge_item_id = '7e000000-0000-4000-8000-0000000008ca'
  where id = '7e000000-0000-4000-8000-0000000007cb'$q$, 'knowledge_item_id', 'B''s gap answered by A''s knowledge item');
do $$ declare v uuid; begin
  assert not exists (select 1 from public.knowledge_gaps where business_id = '7e000000-0000-4000-8000-00000000000b'
                       and (call_id = '7e000000-0000-4000-8000-0000000001ca' or customer_id = '7e000000-0000-4000-8000-0000000000ca')), 'no B gap names A''s call or customer';
  -- control: B's own call and customer are kept
  v := public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000b', 'zti question about hours',
         '7e000000-0000-4000-8000-0000000001cb', '7e000000-0000-4000-8000-0000000000cb');
  assert (select (call_id, customer_id) = ('7e000000-0000-4000-8000-0000000001cb'::uuid, '7e000000-0000-4000-8000-0000000000cb'::uuid)
            from public.knowledge_gaps where id = v), 'B''s gap keeps B''s call and customer';
  update public.knowledge_gaps set knowledge_item_id = '7e000000-0000-4000-8000-0000000008cb' where id = '7e000000-0000-4000-8000-0000000007cb';
end $$;

-- F-02: B's callback with A's appointment (the audit's proof case), and a direct write
select pg_temp.expect_mismatch($q$select public.zella_create_callback('7e000000-0000-4000-8000-00000000000b', '+15555550103', 'appointment_request',
  'normal', 'zti', null, null, null, '7e000000-0000-4000-8000-0000000002ca', 'system', 'missed_call_follow_up')$q$, 'appointment_id', 'F-02 B''s callback with A''s appointment');
select pg_temp.expect_mismatch($q$insert into public.callbacks (business_id, appointment_id, reason, priority, status, contact_number)
  values ('7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000002ca', 'other', 'normal', 'scheduled', '+15555550113')$q$,
  'appointment_id', 'F-02 direct insert of B''s callback with A''s appointment');
do $$ declare v uuid; begin
  assert not exists (select 1 from public.callbacks where appointment_id = '7e000000-0000-4000-8000-0000000002ca'), 'no callback names A''s appointment';
  v := public.zella_create_callback('7e000000-0000-4000-8000-00000000000b', '+15555550103', 'appointment_request', 'normal', 'zti', null, null,
         null, '7e000000-0000-4000-8000-0000000002cb', 'system', 'missed_call_follow_up');
  assert (select appointment_id from public.callbacks where id = v) = '7e000000-0000-4000-8000-0000000002cb', 'B''s callback keeps B''s appointment';
  -- deleting B's appointment clears only the callback's link (on delete set null (appointment_id))
  delete from public.appointments where id = '7e000000-0000-4000-8000-0000000002cb';
  assert (select appointment_id is null from public.callbacks where id = v), 'the callback stays, its appointment link cleared';
end $$;

-- F-09 as the server: A's list entry and timeline row against B's incident
select pg_temp.expect_mismatch($q$insert into public.spam_list_entries (business_id, list, channel, value_type, value, source, incident_id)
  values ('7e000000-0000-4000-8000-00000000000a', 'block', 'call', 'phone', '15555550199', 'auto', '7e000000-0000-4000-8000-0000000004cb')$q$,
  'incident_id', 'F-09 A''s list entry with B''s incident');
select pg_temp.expect_mismatch($q$insert into public.spam_incident_events (incident_id, business_id, kind, detail)
  values ('7e000000-0000-4000-8000-0000000004cb', '7e000000-0000-4000-8000-00000000000a', 'notified', '{}')$q$,
  'incident_id', 'F-09 A''s timeline row on B''s incident');
-- a platform entry (no business) naming an incident is refused too: every incident belongs to a business, and no
-- writer saves one (the guard compares with the row's own business, null included)
select pg_temp.expect_mismatch($q$insert into public.spam_list_entries (business_id, list, channel, value_type, value, source, incident_id)
  values (null, 'block', 'call', 'phone', '15555550197', 'auto', '7e000000-0000-4000-8000-0000000004cb')$q$,
  'incident_id', 'a platform list entry naming B''s incident');
-- F-15 as the server: A's busy time with B's calendar connection
select pg_temp.expect_mismatch($q$insert into public.blocked_times (business_id, title, start_time, end_time, connection_id, source)
  values ('7e000000-0000-4000-8000-00000000000a', 'zti', now() + interval '3 days', now() + interval '3 days 1 hour',
          '7e000000-0000-4000-8000-0000000006cb', 'calendar')$q$, 'connection_id', 'F-15 server write of A''s block with B''s connection');
reset role;

-- ---- signed in members
set local role authenticated;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a3');   -- A's manager
-- F-09: the audit's proof case, A's manager names B's incident
select pg_temp.expect_mismatch($q$select public.zella_spam_list_add('7e000000-0000-4000-8000-00000000000a', 'block', 'call', '+15555550199', 'zti',
  null, '7e000000-0000-4000-8000-0000000004cb')$q$, 'incident_id', 'F-09 A''s manager lists against B''s incident');
-- F-15: the audit's proof case, and an update of A's own block to B's connection
select pg_temp.expect_mismatch($q$insert into public.blocked_times (business_id, title, start_time, end_time, connection_id)
  values ('7e000000-0000-4000-8000-00000000000a', 'zti', now() + interval '3 days', now() + interval '3 days 1 hour',
          '7e000000-0000-4000-8000-0000000006cb')$q$, 'connection_id', 'F-15 A''s block with B''s connection');
insert into public.blocked_times (id, business_id, title, start_time, end_time)
values ('7e000000-0000-4000-8000-0000000009ca', '7e000000-0000-4000-8000-00000000000a', 'zti own', now() + interval '4 days', now() + interval '4 days 1 hour');
select pg_temp.expect_mismatch($q$update public.blocked_times set connection_id = '7e000000-0000-4000-8000-0000000006cb'
  where id = '7e000000-0000-4000-8000-0000000009ca'$q$, 'connection_id', 'F-15 A''s block moved to B''s connection');
-- F-16: the audit's proof case, A's manager links a knowledge answer to B's question
select pg_temp.expect_mismatch($q$insert into public.knowledge_items (business_id, title, answer, status, gap_id)
  values ('7e000000-0000-4000-8000-00000000000a', 'zti', 'zti answer', 'draft', '7e000000-0000-4000-8000-0000000007cb')$q$,
  'gap_id', 'F-16 A''s knowledge item with B''s question');
do $$ declare v uuid; v_item uuid; begin
  -- controls, the same business: A's incident, A's connection, A's question
  v := public.zella_spam_list_add('7e000000-0000-4000-8000-00000000000a', 'block', 'call', '+15555550199', 'zti', null, '7e000000-0000-4000-8000-0000000004ca');
  assert (select incident_id from public.spam_list_entries where id = v) = '7e000000-0000-4000-8000-0000000004ca', 'A''s entry keeps A''s incident';
  update public.blocked_times set connection_id = '7e000000-0000-4000-8000-0000000006ca' where id = '7e000000-0000-4000-8000-0000000009ca';
  insert into public.knowledge_items (business_id, title, answer, status, gap_id)
  values ('7e000000-0000-4000-8000-00000000000a', 'zti', 'zti answer', 'draft', '7e000000-0000-4000-8000-0000000007ca') returning id into v;
  -- the answer function still links its new item to the question it answers
  v_item := public.zella_answer_knowledge_gap('7e000000-0000-4000-8000-0000000007ca', 'zti answer', 'faq', 'zti title');
end $$;
reset role;
do $$ begin
  -- B's question was not touched by any refused write
  assert (select (status, knowledge_item_id) = ('open', '7e000000-0000-4000-8000-0000000008cb'::uuid) from public.knowledge_gaps where id = '7e000000-0000-4000-8000-0000000007cb'),
         'B''s question is as B left it';
  assert not exists (select 1 from public.spam_list_entries where business_id = '7e000000-0000-4000-8000-00000000000a' and incident_id = '7e000000-0000-4000-8000-0000000004cb'), 'no A entry on B''s incident';
  assert not exists (select 1 from public.spam_incident_events where business_id = '7e000000-0000-4000-8000-00000000000a' and incident_id = '7e000000-0000-4000-8000-0000000004cb'), 'no A timeline row on B''s incident';
  assert (select connection_id from public.blocked_times where id = '7e000000-0000-4000-8000-0000000009ca') = '7e000000-0000-4000-8000-0000000006ca', 'A''s block on A''s connection';
  assert not exists (select 1 from public.knowledge_items where business_id = '7e000000-0000-4000-8000-00000000000a' and gap_id = '7e000000-0000-4000-8000-0000000007cb'), 'no A item on B''s question';
  assert (select count(*) from public.knowledge_items where business_id = '7e000000-0000-4000-8000-00000000000a' and gap_id = '7e000000-0000-4000-8000-0000000007ca') = 2,
         'A''s own question linked from the member''s insert and from the answer function';
end $$;

-- ---- Business C working at the same time is untouched and keeps its own links
set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$ declare v uuid; begin
  v := public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000c', 'zti question of c', '7e000000-0000-4000-8000-0000000001cc', '7e000000-0000-4000-8000-0000000000cc');
  assert (select call_id from public.knowledge_gaps where id = v) = '7e000000-0000-4000-8000-0000000001cc', 'C keeps its own call';
  insert into public.spam_incident_events (incident_id, business_id, kind, detail) values ('7e000000-0000-4000-8000-0000000004cc', '7e000000-0000-4000-8000-00000000000c', 'notified', '{}');
end $$;
select pg_temp.expect_mismatch($q$select public.zella_log_knowledge_gap('7e000000-0000-4000-8000-00000000000c', 'zti other question of c',
  '7e000000-0000-4000-8000-0000000001ca', null)$q$, 'call_id', 'C''s gap with A''s call');
reset role;

-- ---- the schema is the boundary even without the trigger: each composite key refuses a mixed row (23503)
do $$
declare r record;
begin
  for r in select * from (values
      ('knowledge_gaps', 'call_id', '7e000000-0000-4000-8000-0000000007cb', '7e000000-0000-4000-8000-0000000001ca'),
      ('knowledge_gaps', 'customer_id', '7e000000-0000-4000-8000-0000000007cb', '7e000000-0000-4000-8000-0000000000ca'),
      ('knowledge_gaps', 'knowledge_item_id', '7e000000-0000-4000-8000-0000000007cb', '7e000000-0000-4000-8000-0000000008ca'),
      ('knowledge_items', 'gap_id', '7e000000-0000-4000-8000-0000000008cb', '7e000000-0000-4000-8000-0000000007ca'),
      ('blocked_times', 'connection_id', '7e000000-0000-4000-8000-0000000009ca', '7e000000-0000-4000-8000-0000000006cb')) t(tbl, col, row_id, other) loop
    execute format('alter table public.%I disable trigger zz_tenant_links', r.tbl);
    begin
      execute format('update public.%I set %I = %L where id = %L', r.tbl, r.col, r.other, r.row_id);
      raise exception 'Expected a foreign key refusal: %.%', r.tbl, r.col;
    exception when foreign_key_violation then null;
    end;
    execute format('alter table public.%I enable trigger zz_tenant_links', r.tbl);
  end loop;
  alter table public.spam_list_entries disable trigger zz_tenant_links;
  alter table public.spam_incident_events disable trigger zz_tenant_links;
  alter table public.callbacks disable trigger zz_tenant_links;
  begin
    insert into public.spam_list_entries (business_id, list, channel, value_type, value, source, incident_id)
    values ('7e000000-0000-4000-8000-00000000000a', 'block', 'sms', 'phone', '15555550198', 'auto', '7e000000-0000-4000-8000-0000000004cb');
    raise exception 'Expected a foreign key refusal: spam_list_entries.incident_id';
  exception when foreign_key_violation then null; end;
  begin
    insert into public.spam_incident_events (incident_id, business_id, kind, detail)
    values ('7e000000-0000-4000-8000-0000000004cb', '7e000000-0000-4000-8000-00000000000a', 'notified', '{}');
    raise exception 'Expected a foreign key refusal: spam_incident_events.incident_id';
  exception when foreign_key_violation then null; end;
  begin
    insert into public.callbacks (business_id, appointment_id, reason, priority, status, contact_number)
    values ('7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000002ca', 'other', 'normal', 'scheduled', '+15555550114');
    raise exception 'Expected a foreign key refusal: callbacks.appointment_id';
  exception when foreign_key_violation then null; end;
  alter table public.spam_list_entries enable trigger zz_tenant_links;
  alter table public.spam_incident_events enable trigger zz_tenant_links;
  alter table public.callbacks enable trigger zz_tenant_links;
end $$;

-- ---- deleting a record clears only the link: an old incident removed by retention leaves A's block list entry
do $$ declare v_entry uuid; begin
  select id into v_entry from public.spam_list_entries where incident_id = '7e000000-0000-4000-8000-0000000004ca';
  delete from public.spam_incidents where id = '7e000000-0000-4000-8000-0000000004ca';
  assert (select incident_id is null and removed_at is null from public.spam_list_entries where id = v_entry), 'A''s block list entry stays, unlinked';
  assert not exists (select 1 from public.spam_incident_events where incident_id = '7e000000-0000-4000-8000-0000000004ca'), 'its timeline goes with it, as before';
end $$;

-- ---- a trigger set up with a kind the guard does not know fails closed
create temp table zt_kind_probe (business_id uuid, thing_id uuid);
create trigger zz_tenant_links before insert on zt_kind_probe for each row execute function public.zella_tenant_link_guard('thing_id:thing');
do $$ begin
  insert into zt_kind_probe values ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000001ca');
  raise exception 'Expected UNKNOWN_LINK_KIND';
exception when others then if sqlerrm not like 'UNKNOWN_LINK_KIND: thing for thing_id' then raise; end if; end $$;

select 'PASS G3 writer links part 1: F-02, F-04 (and knowledge_item_id), F-09, F-15, F-16 mixed records refused as server and as A''s manager, '
    || 'nothing written; same business controls kept; C untouched; each composite key refuses without the trigger; deletes clear only the link; unknown kinds fail closed';
