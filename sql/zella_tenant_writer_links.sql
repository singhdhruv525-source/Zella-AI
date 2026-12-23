-- Zella Voice: server writers link only to records of their own business, part 1 (TEN-5, TEN-13, REQ-DB-ISO-03;
-- first built 5 Dec 2026 on claude/tenant-g3-writer-links, rebuilt on production's state of 22 Dec 2026;
-- tenant isolation audit, docs/archive/TENANT_ISOLATION_AUDIT.md: findings F-02, F-04, F-09, F-15, F-16, group G3; the owner
-- ordered every finding fixed, 5 Dec 2026).
--
-- WHY: these link columns had no foreign key (or one on the id alone) and no same business check, so a writer could
-- save Business A's row pointing at Business B's record:
--   F-04  knowledge_gaps.call_id, customer_id (zella_log_knowledge_gap, server only); also knowledge_item_id
--   F-16  knowledge_items.gap_id (a member's direct insert)
--   F-09  spam_list_entries.incident_id, spam_incident_events.incident_id (zella_spam_list_add, managers)
--   F-15  blocked_times.connection_id (a member's direct insert or update; a calendar refresh or disconnect of the
--         other business then deleted the row)
--   F-02  callbacks.appointment_id (zella_create_callback, server only)
-- WHAT:
--   1. One guard for every link (ARC-7): zella_tenant_link_guard(), the zz_tenant_links trigger function on 28 tables
--      (sql/zella_tenant_links.sql), learns the link kinds call, appointment, conversation, record, restaurant_table,
--      spam_incident, calendar_connection, knowledge_gap and knowledge_item (the later part of this group uses the
--      ones this file does not). Same refusal as today, 'TENANT_MISMATCH: <column> is not a <kind> of this business'
--      (errcode 23514), and the words for customer, staff and member are unchanged. A kind it does not know now fails
--      closed with UNKNOWN_LINK_KIND (SEC-9); every trigger in production uses known kinds.
--   2. zz_tenant_links on knowledge_gaps, knowledge_items, spam_list_entries and spam_incident_events (new), and on
--      blocked_times and callbacks (re-created with the new column added to the columns it already checks). The
--      trigger checks every writer: the functions above, the direct writes members may make, and any later writer.
--   3. Composite foreign keys (business_id, column) -> parent (business_id, id), the schema boundary (DB-8):
--        knowledge_gaps_business_call_fkey          knowledge_gaps (business_id, call_id) -> calls, on delete set null (call_id)
--        knowledge_gaps_business_customer_fkey      knowledge_gaps (business_id, customer_id) -> customers, set null (customer_id)
--        knowledge_gaps_business_item_fkey          knowledge_gaps (business_id, knowledge_item_id) -> knowledge_items, set null
--        knowledge_items_business_gap_fkey          knowledge_items (business_id, gap_id) -> knowledge_gaps, set null (gap_id)
--        spam_list_entries_business_incident_fkey   spam_list_entries (business_id, incident_id) -> spam_incidents, set null
--                                                   (zella_spam_hourly deletes old incidents; the block list entry stays)
--        (spam_incident_events.incident_id already has one: spam_incident_events_incident_id_fkey_same_biz,
--         sql/zella_same_business_links.sql; it gets the guard, so its refusal names the link as the others do)
--        blocked_times_business_connection_fkey     blocked_times (business_id, connection_id) -> calendar_connections, set null
--        callbacks_business_appointment_fkey        callbacks (business_id, appointment_id) -> appointments, set null
--      "set null (column)" clears only the link when its record is deleted; nothing is deleted that was not before.
--      Each is added NOT VALID and validated in this same file, only after the pre-apply check finds no mismatched
--      row. One index per key, <key name without _fkey>_idx (DB-15). Existing keys on the id alone stay (DB-6; the
--      composite foreign key program, group G7, removes them later).
--   4. A parent with no unique index on (business_id, id) gets one, <table>_business_id_id_key (an index, not a
--      constraint, so reads are never blocked): knowledge_gaps and calendar_connections. The other five parents have
--      one today and keep it.
--   F-16: the audit proposed clearing gap_id on a member's insert. zella_answer_knowledge_gap inserts the item with
--   the signed in user's id set, so the knowledge guard cannot tell it from a member's own insert and would clear its
--   gap_id too. The same business check closes the finding instead (tenant isolation specialist, 5 Dec 2026).
--   A refused write is not yet recorded anywhere (the error rolls back the transaction): tenant isolation group REC,
--   which records on the caller's side.
-- PRE-APPLY CHECK (DB-5): counts, per link, rows naming a record of another business and rows naming a record that
-- does not exist. If any exist, this file stops with REVIEW_NEEDED and changes nothing; it never rewrites customer
-- data. The same query, read only, is in docs/admin/deploy-steps/202612221620-tenant-writer-links.md.
-- LOCKS: the six child tables and their parents (calls, customers, appointments, knowledge tables, spam incidents,
-- calendar connections) are locked against writes (share row exclusive, never reads) for this transaction, taken
-- together with NOWAIT; if they stay busy for 10 seconds the file stops with LOCK_BUSY and changes nothing.
-- VERSION GUARD (DB-3): zella_tenant_link_guard is production's or this file's; the two triggers re-created are
-- production's or this file's; every object this file adds is absent or exactly this file's.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; a write naming another business's record is refused.
-- VERIFY: select count(*) from pg_constraint where convalidated and conname in ('knowledge_gaps_business_call_fkey', 'knowledge_gaps_business_customer_fkey',
--             'knowledge_gaps_business_item_fkey', 'knowledge_items_business_gap_fkey', 'spam_list_entries_business_incident_fkey',
--             'blocked_times_business_connection_fkey',
--             'callbacks_business_appointment_fkey');   -- 7
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/suite/writer_links_test.sql, tests/tenant_isolation/run.sh.
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_tenant_writer_links_rollback.sql restores production's guard and
-- triggers exactly and drops what this file adds.
-- DEPLOY: database only, with the owner's approval (NN-4). Rules: TEN-3, TEN-5, TEN-7, TEN-13, TEN-15, DB-1 to DB-5,
-- DB-8, DB-12, DB-15, SEC-5, SEC-9, ARC-7.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the definitions below are compared as Postgres prints them with this search path
set local search_path = public, pg_catalog;

-- the links this file guards: child table, column, parent table, key name, on delete
create temp table zt_writer_links (child text, col text, parent text, fk text, on_delete text) on commit drop;
insert into zt_writer_links values
  ('knowledge_gaps', 'call_id', 'calls', 'knowledge_gaps_business_call_fkey', 'SET NULL (call_id)'),
  ('knowledge_gaps', 'customer_id', 'customers', 'knowledge_gaps_business_customer_fkey', 'SET NULL (customer_id)'),
  ('knowledge_gaps', 'knowledge_item_id', 'knowledge_items', 'knowledge_gaps_business_item_fkey', 'SET NULL (knowledge_item_id)'),
  ('knowledge_items', 'gap_id', 'knowledge_gaps', 'knowledge_items_business_gap_fkey', 'SET NULL (gap_id)'),
  ('spam_list_entries', 'incident_id', 'spam_incidents', 'spam_list_entries_business_incident_fkey', 'SET NULL (incident_id)'),
  ('blocked_times', 'connection_id', 'calendar_connections', 'blocked_times_business_connection_fkey', 'SET NULL (connection_id)'),
  ('callbacks', 'appointment_id', 'appointments', 'callbacks_business_appointment_fkey', 'SET NULL (appointment_id)');
-- the zz_tenant_links trigger each child table gets
create temp table zt_writer_triggers (child text, args text) on commit drop;
insert into zt_writer_triggers values
  ('knowledge_gaps', '''call_id:call'', ''customer_id:customer'', ''knowledge_item_id:knowledge_item'''),
  ('knowledge_items', '''gap_id:knowledge_gap'''),
  ('spam_list_entries', '''incident_id:spam_incident'''),
  ('spam_incident_events', '''incident_id:spam_incident'''),
  ('blocked_times', '''staff_id:staff'', ''connection_id:calendar_connection'''),
  ('callbacks', '''customer_id:customer'', ''assigned_to:member'', ''appointment_id:appointment''');

do $$
declare
  h text; r record;
begin
  if to_regprocedure('public.zella_tenant_link_guard()') is null then
    raise exception 'VERSION_MISMATCH: zella_tenant_link_guard is missing';
  end if;
  h := md5(pg_get_functiondef(to_regprocedure('public.zella_tenant_link_guard()')));
  -- production's (sql/zella_tenant_links.sql); this file's
  if h not in ('e192ecafa46d8ce2f96e9a77571e92ba', 'cfa36997455dacb14dd7381b0a36bee5') then
    raise exception 'VERSION_MISMATCH: zella_tenant_link_guard is not a version this file was written for (%)', h;
  end if;
  -- the two triggers re-created: production's or this file's
  if exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = 'public.blocked_times'::regclass
               and pg_get_triggerdef(oid) not in (
                 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.blocked_times FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''staff_id:staff'')',
                 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.blocked_times FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''staff_id:staff'', ''connection_id:calendar_connection'')'))
     or exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = 'public.callbacks'::regclass
               and pg_get_triggerdef(oid) not in (
                 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''assigned_to:member'')',
                 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''assigned_to:member'', ''appointment_id:appointment'')')) then
    raise exception 'VERSION_MISMATCH: zz_tenant_links on blocked_times or callbacks is not a version this file was written for';
  end if;
  for r in select * from zt_writer_triggers where child not in ('blocked_times', 'callbacks') loop
    if exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = to_regclass('public.' || r.child)
                 and pg_get_triggerdef(oid) <> format('CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.%s FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(%s)', r.child, r.args)) then
      raise exception 'VERSION_MISMATCH: a different zz_tenant_links trigger already exists on %', r.child;
    end if;
  end loop;
  for r in select * from zt_writer_links loop
    if to_regclass('public.' || r.child) is null or to_regclass('public.' || r.parent) is null then
      raise exception 'VERSION_MISMATCH: % or % is missing', r.child, r.parent;
    end if;
    if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = r.parent || '_business_id_id_key'
                 and indexdef <> format('CREATE UNIQUE INDEX %s_business_id_id_key ON public.%s USING btree (business_id, id)', r.parent, r.parent))
       or exists (select 1 from pg_constraint where conname = r.fk and conrelid = to_regclass('public.' || r.child)
                 and pg_get_constraintdef(oid) <> format('FOREIGN KEY (business_id, %s) REFERENCES %s(business_id, id) ON DELETE %s', r.col, r.parent, r.on_delete))
       or exists (select 1 from pg_indexes where schemaname = 'public' and indexname = replace(r.fk, '_fkey', '_idx')
                 and indexdef <> format('CREATE INDEX %s ON public.%s USING btree (business_id, %s) WHERE (%s IS NOT NULL)', replace(r.fk, '_fkey', '_idx'), r.child, r.col, r.col)) then
      raise exception 'VERSION_MISMATCH: a different %_business_id_id_key, % or its index already exists', r.parent, r.fk;
    end if;
  end loop;
end $$;

-- the six tables and their parents locked against writes until this transaction ends, so no row slips in after the
-- check; taken together without waiting while holding any of them (NOWAIT in a subtransaction, which lets go of a
-- partial lock), as sql/zella_callback_call_tenant_fk.sql does. Reads are never blocked.
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.knowledge_gaps, public.knowledge_items, public.spam_list_entries, public.spam_incident_events,
        public.blocked_times, public.callbacks, public.calls, public.customers, public.appointments,
        public.spam_incidents, public.calendar_connections in share row exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: a table this file changes stayed busy for 10 seconds. Nothing was changed; run this file again, outside busy hours.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;
do $$
declare r record; v_other bigint; v_missing bigint; v_found text := '';
begin
  for r in select * from zt_writer_links loop
    continue when exists (select 1 from pg_constraint where conname = r.fk and conrelid = to_regclass('public.' || r.child) and convalidated);
    execute format('select count(*) filter (where p.id is not null and p.business_id is distinct from c.business_id),
                           count(*) filter (where p.id is null)
                      from public.%I c left join public.%I p on p.id = c.%I where c.%I is not null', r.child, r.parent, r.col, r.col)
      into v_other, v_missing;
    if v_other > 0 or v_missing > 0 then
      v_found := v_found || format(' %s.%s: %s of another business, %s missing;', r.child, r.col, v_other, v_missing);
    end if;
  end loop;
  if v_found <> '' then
    raise exception 'REVIEW_NEEDED:% Nothing was changed. The owner reviews these rows before this file is applied; they are never rewritten by it (DB-5). List them read only with the queries in docs/admin/deploy-steps/202612221620-tenant-writer-links.md.', v_found;
  end if;
end $$;

-- one guard for every link: the kinds it knows, each checked against the row's own business
create or replace function public.zella_tenant_link_guard() returns trigger
language plpgsql security definer set search_path = public as $function$
declare
  n jsonb := to_jsonb(new);
  o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end;
  v_business uuid := (n ->> 'business_id')::uuid;
  spec text; col text; kind text; v uuid; v_ok boolean;
begin
  -- zella_tenant_writer_links: TEN-5; the kinds after member were added for the tenant isolation audit (group G3)
  foreach spec in array tg_argv loop
    col := split_part(spec, ':', 1);
    kind := split_part(spec, ':', 2);
    v := nullif(n ->> col, '')::uuid;
    continue when v is null;
    -- Unchanged links on an update are not re-checked (a member who later leaves keeps their old assignments).
    continue when o is not null and (o ->> col) is not distinct from (n ->> col) and (o ->> 'business_id') is not distinct from (n ->> 'business_id');
    -- one branch per kind: each query is prepared only when its kind is used
    if kind = 'customer' then v_ok := exists (select 1 from public.customers x where x.id = v and x.business_id = v_business);
    elsif kind = 'staff' then v_ok := exists (select 1 from public.staff_members x where x.id = v and x.business_id = v_business);
    elsif kind = 'member' then v_ok := exists (select 1 from public.business_members x where x.user_id = v and x.business_id = v_business);
    elsif kind = 'call' then v_ok := exists (select 1 from public.calls x where x.id = v and x.business_id = v_business);
    elsif kind = 'appointment' then v_ok := exists (select 1 from public.appointments x where x.id = v and x.business_id = v_business);
    elsif kind = 'conversation' then v_ok := exists (select 1 from public.conversations x where x.id = v and x.business_id = v_business);
    elsif kind = 'record' then v_ok := exists (select 1 from public.crm_records x where x.id = v and x.business_id = v_business);
    elsif kind = 'restaurant_table' then v_ok := exists (select 1 from public.restaurant_tables x where x.id = v and x.business_id = v_business);
    elsif kind = 'spam_incident' then v_ok := exists (select 1 from public.spam_incidents x where x.id = v and x.business_id = v_business);
    elsif kind = 'calendar_connection' then v_ok := exists (select 1 from public.calendar_connections x where x.id = v and x.business_id = v_business);
    elsif kind = 'knowledge_gap' then v_ok := exists (select 1 from public.knowledge_gaps x where x.id = v and x.business_id = v_business);
    elsif kind = 'knowledge_item' then v_ok := exists (select 1 from public.knowledge_items x where x.id = v and x.business_id = v_business);
    else v_ok := null;
    end if;
    if v_ok is null then
      raise exception 'UNKNOWN_LINK_KIND: % for %', kind, col;   -- a trigger set up wrong fails closed (SEC-9)
    elsif not v_ok then
      raise exception 'TENANT_MISMATCH: % is not % of this business', col,
        case kind when 'staff' then 'a staff member' when 'appointment' then 'an appointment' when 'restaurant_table' then 'a table'
                  when 'spam_incident' then 'a spam incident' when 'calendar_connection' then 'a calendar connection'
                  when 'knowledge_gap' then 'a knowledge question' when 'knowledge_item' then 'a knowledge item' else 'a ' || kind end
        using errcode = '23514';
    end if;
  end loop;
  return new;
end $function$;
revoke all on function public.zella_tenant_link_guard() from public, anon, authenticated;

do $$
declare r record; v_def text;
begin
  for r in select * from zt_writer_triggers loop
    v_def := format('CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.%s FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(%s)', r.child, r.args);
    if exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = to_regclass('public.' || r.child) and pg_get_triggerdef(oid) <> v_def) then
      execute format('drop trigger zz_tenant_links on public.%I', r.child);   -- production's, checked above
    end if;
    if not exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = to_regclass('public.' || r.child)) then
      execute v_def;
    end if;
  end loop;
  -- a unique index, not a unique constraint: adding a constraint would take an access exclusive lock and block reads
  -- on the live call and booking paths; a foreign key can reference the index
  for r in select distinct parent from zt_writer_links l
            where not exists (select 1 from pg_index i where i.indrelid = to_regclass('public.' || l.parent) and i.indisunique and i.indisvalid
                                and i.indpred is null and pg_get_indexdef(i.indexrelid) like '%USING btree (business_id, id)') loop
    execute format('create unique index %I on public.%I (business_id, id)', r.parent || '_business_id_id_key', r.parent);
  end loop;
  for r in select * from zt_writer_links loop
    if not exists (select 1 from pg_constraint where conname = r.fk and conrelid = to_regclass('public.' || r.child)) then
      execute format('alter table public.%I add constraint %I foreign key (business_id, %I) references public.%I (business_id, id) on delete %s not valid',
                     r.child, r.fk, r.col, r.parent, r.on_delete);
    end if;
    execute format('create index if not exists %I on public.%I (business_id, %I) where %I is not null', replace(r.fk, '_fkey', '_idx'), r.child, r.col, r.col);
    execute format('alter table public.%I validate constraint %I', r.child, r.fk);
  end loop;
end $$;

commit;
