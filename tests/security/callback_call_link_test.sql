-- A callback links only to a call of its own business (TEN-5, TEN-15; tenant isolation finding F-01).
-- Run on an isolated database with sql/zella_callback_call_tenant_fk.sql applied (tests/security/run.sh).
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('cf000000-0000-0000-0000-00000000000a', 'Call links A', 'UTC', true, 'active'),
  ('cf000000-0000-0000-0000-00000000000b', 'Call links B', 'UTC', true, 'active');
insert into public.calls (id, business_id, direction, status, from_number) values
  ('cf000000-0000-0000-0000-0000000000a1', 'cf000000-0000-0000-0000-00000000000a', 'inbound', 'completed', '+15555550101'),
  ('cf000000-0000-0000-0000-0000000000a2', 'cf000000-0000-0000-0000-00000000000a', 'inbound', 'completed', '+15555550102'),
  ('cf000000-0000-0000-0000-0000000000b1', 'cf000000-0000-0000-0000-00000000000b', 'inbound', 'completed', '+15555550103');

-- runs p_sql and expects the stable refusal: TENANT_MISMATCH with errcode 23514 (check_violation)
create function pg_temp.expect_mismatch(p_sql text, p_what text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Expected TENANT_MISMATCH: %', p_what;
exception when check_violation then
  -- the constraint's message, or the same refusal (23514) made earlier by the writer itself (sql/zella_emergency_callback_late_failure.sql)
  if left(sqlerrm, length('TENANT_MISMATCH: call_id ')) <> 'TENANT_MISMATCH: call_id ' and sqlerrm <> 'TENANT_MISMATCH: the call is not one of this business''s' then raise; end if;
end $$;

-- the writer, the failure report and direct table writes, as the server role that may call them
set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);

select pg_temp.expect_mismatch($q$select public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550111', 'requested',
  'normal', 'B with A''s call', null, null, 'cf000000-0000-0000-0000-0000000000a1', null, 'system', null)$q$, 'create_callback for B with A''s call');
select pg_temp.expect_mismatch($q$select public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550111', 'requested',
  'normal', 'B with no such call', null, null, 'cf000000-0000-0000-0000-0000000000ff', null, 'system', null)$q$, 'create_callback with a call that does not exist');
-- the failure report for B naming A's call: its call update matches no row, which clears the number it was given, so it
-- writes no callback at all (and leaves A's call untouched); it never links B's callback to A's call
do $$ begin
  assert public.zella_report_call_failure('cf000000-0000-0000-0000-00000000000b', 'cf000000-0000-0000-0000-0000000000a1',
    'provider error', '{}'::jsonb, '+15555550112') is null, 'the failure report for B with A''s call creates no callback';
  assert not exists (select 1 from public.callbacks where call_id = 'cf000000-0000-0000-0000-0000000000a1'), 'no callback links A''s call';
  assert (select failure_reason is null from public.calls where id = 'cf000000-0000-0000-0000-0000000000a1'), 'A''s call is untouched';
end $$;
select pg_temp.expect_mismatch($q$insert into public.callbacks (business_id, call_id, reason, priority, status, contact_number)
  values ('cf000000-0000-0000-0000-00000000000b', 'cf000000-0000-0000-0000-0000000000a1', 'other', 'normal', 'scheduled', '+15555550113')$q$,
  'direct insert for B with A''s call');

do $$
declare v_a uuid; v_b uuid; v_none uuid; v_again uuid;
begin
  -- the same business works, and the call is stored
  v_a := public.zella_create_callback('cf000000-0000-0000-0000-00000000000a', '+15555550101', 'requested', 'normal', 'A with its own call',
    null, null, 'cf000000-0000-0000-0000-0000000000a1', null, 'system', null);
  assert (select call_id from public.callbacks where id = v_a) = 'cf000000-0000-0000-0000-0000000000a1', 'A''s callback keeps A''s call';
  -- a callback with no call still works
  -- from staff, so a later request for this number reaches its live callback (since #725 a request with no call that
  -- staff didn't enter stays a callback of its own)
  v_none := public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550121', 'requested', 'normal', 'B with no call',
    null, null, null, null, 'staff', null);
  assert (select call_id is null from public.callbacks where id = v_none), 'a callback with no call is created';
  -- B's own call on B's callback works
  v_b := public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550103', 'requested', 'normal', 'B with its own call',
    null, null, 'cf000000-0000-0000-0000-0000000000b1', null, 'system', null);
  assert (select call_id from public.callbacks where id = v_b) = 'cf000000-0000-0000-0000-0000000000b1', 'B''s callback keeps B''s call';
  -- the upsert branch: a second request for B's open callback with no call reuses it and keeps B's call. It comes from
  -- staff: since #725 (sql/zella_callback_customer.sql, applied 7 Dec 2026, owner's answers of 6 Dec 2026) a request
  -- with no call that staff didn't enter stays a callback of its own, while a number staff typed in still merges, so this
  -- reaches the upsert branch before and after #725
  v_again := public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550103', 'requested', 'normal', null,
    null, null, null, null, 'staff', null);
  assert v_again = v_b and (select call_id from public.callbacks where id = v_b) = 'cf000000-0000-0000-0000-0000000000b1',
    'the reused open callback keeps its call';
end $$;

-- the upsert of B's existing open callback (no call yet) with A's call id is refused, and the row is unchanged. Both
-- requests come from staff, so this request's key is that callback's: the same request with no call merges into it
-- (checked, then undone). With A's call the guard's BEFORE INSERT check refuses the proposed row before PostgreSQL looks
-- for the conflict, so the ON CONFLICT DO UPDATE branch is never reached here; that branch is checked below with the
-- guard switched off, where the foreign key refuses it (CodeAnt on #737)
do $$
declare v_live uuid := (select id from public.callbacks where business_id = 'cf000000-0000-0000-0000-00000000000b' and contact_number = '+15555550121');
  v uuid;
begin
  begin
    v := public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550121', 'requested', 'normal', 'probe', null, null, null, null, 'staff', null);
    assert v = v_live, 'the staff request for +15555550121 reaches B''s live callback (the ON CONFLICT path)';
    raise exception using errcode = 'P0001', message = 'ZELLA_PROBE_UNDO';
  exception when raise_exception then
    if sqlerrm <> 'ZELLA_PROBE_UNDO' then raise; end if;
  end;
end $$;
select pg_temp.expect_mismatch($q$select public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550121', 'requested',
  'normal', 'upsert with A''s call', null, null, 'cf000000-0000-0000-0000-0000000000a1', null, 'staff', null)$q$,
  'create_callback upsert of B''s open callback with A''s call');
do $$ begin
  assert (select call_id is null and summary = 'B with no call' from public.callbacks
           where business_id = 'cf000000-0000-0000-0000-00000000000b' and contact_number = '+15555550121'), 'B''s open callback is unchanged';
end $$;
-- direct updates: moving a call link or a business across the boundary
select pg_temp.expect_mismatch($q$update public.callbacks set call_id = 'cf000000-0000-0000-0000-0000000000a1'
  where business_id = 'cf000000-0000-0000-0000-00000000000b' and contact_number = '+15555550121'$q$, 'direct update of B''s call link to A''s call');
select pg_temp.expect_mismatch($q$update public.callbacks set business_id = 'cf000000-0000-0000-0000-00000000000b'
  where business_id = 'cf000000-0000-0000-0000-00000000000a' and call_id = 'cf000000-0000-0000-0000-0000000000a1'$q$,
  'direct update moving A''s callback (with A''s call) to B');
reset role;

-- the foreign key is the boundary even with the guard trigger switched off (inside this rolled back transaction)
alter table public.callbacks disable trigger zz_tenant_call_link;
do $$
begin
  begin
    insert into public.callbacks (business_id, call_id, reason, priority, status, contact_number)
    values ('cf000000-0000-0000-0000-00000000000b', 'cf000000-0000-0000-0000-0000000000a2', 'other', 'normal', 'scheduled', '+15555550131');
    raise exception 'Expected the foreign key to refuse B''s callback with A''s call';
  exception when foreign_key_violation then if sqlerrm not like '%"callbacks_business_call_fkey"%' then raise; end if;
  end;
  -- the ON CONFLICT DO UPDATE branch itself: with no BEFORE INSERT check in the way, B's upsert with A's call reaches
  -- the update of B's open callback (call_id from the proposed row) and the foreign key refuses it
  begin
    perform public.zella_create_callback('cf000000-0000-0000-0000-00000000000b', '+15555550121', 'requested', 'normal',
      'upsert with A''s call, guard off', null, null, 'cf000000-0000-0000-0000-0000000000a2', null, 'staff', null);
    raise exception 'Expected the foreign key to refuse the upsert of B''s callback with A''s call';
  exception when foreign_key_violation then if sqlerrm not like '%"callbacks_business_call_fkey"%' then raise; end if;
    -- or the writer's own check refuses it first (23514, sql/zella_emergency_callback_late_failure.sql): refused either way
    when check_violation then if sqlerrm <> 'TENANT_MISMATCH: the call is not one of this business''s' then raise; end if;
  end;
  -- so the update branch is also reached without the writer: an upsert written directly, conflicting with B's open
  -- callback (its own id), sets A's call on it; only the foreign key can refuse it here
  begin
    insert into public.callbacks (id, business_id, call_id, reason, priority, status, contact_number)
    select c.id, c.business_id, 'cf000000-0000-0000-0000-0000000000a2', c.reason, c.priority, c.status, c.contact_number
      from public.callbacks c
     where c.business_id = 'cf000000-0000-0000-0000-00000000000b' and c.contact_number = '+15555550121'
    on conflict (id) do update set call_id = excluded.call_id;
    if not found then raise exception 'B''s open callback for +15555550121 is missing, so the update branch was not reached'; end if;
    raise exception 'Expected the foreign key to refuse the update branch of B''s upsert with A''s call';
  exception when foreign_key_violation then if sqlerrm not like '%"callbacks_business_call_fkey"%' then raise; end if;
  end;
end $$;
alter table public.callbacks enable trigger zz_tenant_call_link;

do $$
declare v_cb uuid;
begin
  assert (select summary from public.callbacks where business_id = 'cf000000-0000-0000-0000-00000000000b' and contact_number = '+15555550121') = 'B with no call'
     and (select call_id is null from public.callbacks where business_id = 'cf000000-0000-0000-0000-00000000000b' and contact_number = '+15555550121'),
    'the refused upsert changed nothing';
  assert not exists (select 1 from public.callbacks cb join public.calls c on c.id = cb.call_id where cb.business_id <> c.business_id),
    'no callback links a call of another business';
  assert not exists (select 1 from public.callbacks cb where cb.call_id is not null and not exists (select 1 from public.calls c where c.id = cb.call_id)),
    'no callback links a call that does not exist';
  -- the structure: validated composite foreign key, the calls key it needs, and its index (DB-15)
  assert exists (select 1 from pg_constraint where conname = 'callbacks_business_call_fkey' and conrelid = 'public.callbacks'::regclass
                   and convalidated and pg_get_constraintdef(oid) = 'FOREIGN KEY (business_id, call_id) REFERENCES calls(business_id, id) ON DELETE SET NULL (call_id)'),
    'validated composite foreign key callbacks (business_id, call_id) -> calls (business_id, id)';
  assert exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'calls_business_id_id_key'
                   and indexdef = 'CREATE UNIQUE INDEX calls_business_id_id_key ON public.calls USING btree (business_id, id)'),
    'calls has the unique index (business_id, id) the foreign key uses';
  assert exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'callbacks_business_call_idx'), 'the foreign key has its index';
  -- deleting a call keeps the callback and only clears its call, as before (no foreign key used to leave it)
  select id into v_cb from public.callbacks where call_id = 'cf000000-0000-0000-0000-0000000000a1';
  delete from public.calls where id = 'cf000000-0000-0000-0000-0000000000a1';
  assert (select call_id is null and business_id = 'cf000000-0000-0000-0000-00000000000a' from public.callbacks where id = v_cb),
    'deleting a call clears only the callback''s call_id';
  -- nobody signed in or signed out can call the writer or the guard (SEC-6, SEC-7)
  assert not has_function_privilege('anon', 'public.zella_create_callback(uuid,text,text,text,text,timestamptz,uuid,uuid,uuid,text,text)', 'execute')
     and not has_function_privilege('authenticated', 'public.zella_create_callback(uuid,text,text,text,text,timestamptz,uuid,uuid,uuid,text,text)', 'execute'),
    'anon and authenticated cannot call zella_create_callback';
  assert not has_function_privilege('anon', 'public.zella_callback_call_guard()', 'execute')
     and not has_function_privilege('authenticated', 'public.zella_callback_call_guard()', 'execute'),
    'anon and authenticated cannot call the guard';
end $$;
rollback;
select 'PASS a callback links only to a call of its own business: B''s callback with A''s call is refused (TENANT_MISMATCH) by the writer, its upsert and direct writes, and the failure report writes none; the foreign key holds without the trigger, the upsert''s update branch included; the same business and no call still work';
