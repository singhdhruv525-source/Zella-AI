-- Exact rollback of sql/zella_tenant_writer_links.sql (DB-4, NN-10): restores production's zella_tenant_link_guard
-- (the customer, staff and member kinds only) and production's zz_tenant_links triggers on blocked_times and callbacks;
-- drops the zz_tenant_links triggers on knowledge_gaps, knowledge_items, spam_list_entries and spam_incident_events,
-- the eight composite foreign keys and their indexes, and each <table>_business_id_id_key the file added that no other
-- foreign key uses now (one another tenant isolation file shares, such as calls_business_id_id_key, stays while its
-- key needs it). No rows are changed. After it, the F-02, F-04, F-09, F-15 and F-16 gaps are back.
-- Refuses (ROLLBACK_DRIFT) and changes nothing when one of them differs from what the file adds, or when a trigger
-- added later uses a link kind only the file's guard knows. Safe to run twice. Run with sql/rollback/run.sh, with the
-- owner's approval (NN-4).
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

create temp table zt_writer_links (child text, col text, parent text, fk text, on_delete text) on commit drop;
insert into zt_writer_links values
  ('knowledge_gaps', 'call_id', 'calls', 'knowledge_gaps_business_call_fkey', 'SET NULL (call_id)'),
  ('knowledge_gaps', 'customer_id', 'customers', 'knowledge_gaps_business_customer_fkey', 'SET NULL (customer_id)'),
  ('knowledge_gaps', 'knowledge_item_id', 'knowledge_items', 'knowledge_gaps_business_item_fkey', 'SET NULL (knowledge_item_id)'),
  ('knowledge_items', 'gap_id', 'knowledge_gaps', 'knowledge_items_business_gap_fkey', 'SET NULL (gap_id)'),
  ('spam_list_entries', 'incident_id', 'spam_incidents', 'spam_list_entries_business_incident_fkey', 'SET NULL (incident_id)'),
  ('spam_incident_events', 'incident_id', 'spam_incidents', 'spam_incident_events_business_incident_fkey', 'CASCADE'),
  ('blocked_times', 'connection_id', 'calendar_connections', 'blocked_times_business_connection_fkey', 'SET NULL (connection_id)'),
  ('callbacks', 'appointment_id', 'appointments', 'callbacks_business_appointment_fkey', 'SET NULL (appointment_id)');
create temp table zt_writer_triggers (child text, args text) on commit drop;
insert into zt_writer_triggers values
  ('knowledge_gaps', '''call_id:call'', ''customer_id:customer'', ''knowledge_item_id:knowledge_item'''),
  ('knowledge_items', '''gap_id:knowledge_gap'''),
  ('spam_list_entries', '''incident_id:spam_incident'''),
  ('spam_incident_events', '''incident_id:spam_incident'''),
  ('blocked_times', '''staff_id:staff'', ''connection_id:calendar_connection'''),
  ('callbacks', '''customer_id:customer'', ''assigned_to:member'', ''appointment_id:appointment''');

do $$
declare r record; h text;
begin
  h := md5(pg_get_functiondef(to_regprocedure('public.zella_tenant_link_guard()')));
  if h is null or h not in ('cfa36997455dacb14dd7381b0a36bee5', 'e192ecafa46d8ce2f96e9a77571e92ba') then
    raise exception 'ROLLBACK_DRIFT: zella_tenant_link_guard has changed since sql/zella_tenant_writer_links.sql was applied (%)', h;
  end if;
  for r in select * from zt_writer_triggers loop
    if exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = to_regclass('public.' || r.child)
                 and pg_get_triggerdef(oid) <> format('CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.%s FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(%s)', r.child, r.args)
                 and not (r.child = 'blocked_times' and pg_get_triggerdef(oid) = 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.blocked_times FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''staff_id:staff'')')
                 and not (r.child = 'callbacks' and pg_get_triggerdef(oid) = 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''assigned_to:member'')')) then
      raise exception 'ROLLBACK_DRIFT: zz_tenant_links on % has changed since sql/zella_tenant_writer_links.sql was applied', r.child;
    end if;
  end loop;
  for r in select * from zt_writer_links loop
    if exists (select 1 from pg_constraint where conname = r.parent || '_business_id_id_key' and conrelid = to_regclass('public.' || r.parent)
                 and pg_get_constraintdef(oid) <> 'UNIQUE (business_id, id)')
       or exists (select 1 from pg_constraint where conname = r.fk and conrelid = to_regclass('public.' || r.child)
                 and pg_get_constraintdef(oid) <> format('FOREIGN KEY (business_id, %s) REFERENCES %s(business_id, id) ON DELETE %s', r.col, r.parent, r.on_delete))
       or exists (select 1 from pg_indexes where schemaname = 'public' and indexname = replace(r.fk, '_fkey', '_idx')
                 and indexdef <> format('CREATE INDEX %s ON public.%s USING btree (business_id, %s) WHERE (%s IS NOT NULL)', replace(r.fk, '_fkey', '_idx'), r.child, r.col, r.col)) then
      raise exception 'ROLLBACK_DRIFT: %_business_id_id_key, % or its index has changed since sql/zella_tenant_writer_links.sql was applied', r.parent, r.fk;
    end if;
  end loop;
  -- a trigger on any other table that needs a kind only the file's guard knows would fail closed after the rollback
  if exists (select 1 from pg_trigger t, unnest(string_to_array(encode(t.tgargs, 'escape'), E'\\000')) a
              where t.tgfoid = to_regprocedure('public.zella_tenant_link_guard()') and a <> ''
                and split_part(a, ':', 2) not in ('customer', 'staff', 'member')
                and t.tgrelid not in (select to_regclass('public.' || child) from zt_writer_triggers)) then
    raise exception 'ROLLBACK_DRIFT: another table''s zz_tenant_links uses a link kind added by sql/zella_tenant_writer_links.sql; roll that change back first';
  end if;
end $$;

do $$
declare r record;
begin
  for r in select * from zt_writer_links loop
    execute format('alter table public.%I drop constraint if exists %I', r.child, r.fk);
    execute format('drop index if exists public.%I', replace(r.fk, '_fkey', '_idx'));
  end loop;
  -- a parent key goes only when no foreign key uses it now (another file's may)
  for r in select distinct parent from zt_writer_links loop
    if exists (select 1 from pg_constraint where conname = r.parent || '_business_id_id_key' and conrelid = to_regclass('public.' || r.parent))
       and not exists (select 1 from pg_constraint f join pg_constraint u on u.conindid = f.conindid
                        where u.conname = r.parent || '_business_id_id_key' and u.conrelid = to_regclass('public.' || r.parent) and f.contype = 'f') then
      execute format('alter table public.%I drop constraint %I', r.parent, r.parent || '_business_id_id_key');
    end if;
  end loop;
  for r in select * from zt_writer_triggers where child not in ('blocked_times', 'callbacks') loop
    execute format('drop trigger if exists zz_tenant_links on public.%I', r.child);
  end loop;
  if not exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = 'public.blocked_times'::regclass
                   and pg_get_triggerdef(oid) = 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.blocked_times FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''staff_id:staff'')') then
    drop trigger if exists zz_tenant_links on public.blocked_times;
    create trigger zz_tenant_links before insert or update on public.blocked_times
      for each row execute function public.zella_tenant_link_guard('staff_id:staff');
  end if;
  if not exists (select 1 from pg_trigger where tgname = 'zz_tenant_links' and tgrelid = 'public.callbacks'::regclass
                   and pg_get_triggerdef(oid) = 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''assigned_to:member'')') then
    drop trigger if exists zz_tenant_links on public.callbacks;
    create trigger zz_tenant_links before insert or update on public.callbacks
      for each row execute function public.zella_tenant_link_guard('customer_id:customer', 'assigned_to:member');
  end if;
end $$;

-- production's guard, exactly (sql/zella_tenant_links.sql)
create or replace function public.zella_tenant_link_guard() returns trigger
language plpgsql security definer set search_path = public as $function$
declare
  n jsonb := to_jsonb(new);
  o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end;
  v_business uuid := (n ->> 'business_id')::uuid;
  spec text; col text; kind text; v uuid;
begin
  foreach spec in array tg_argv loop
    col := split_part(spec, ':', 1);
    kind := split_part(spec, ':', 2);
    v := nullif(n ->> col, '')::uuid;
    continue when v is null;
    continue when o is not null and (o ->> col) is not distinct from (n ->> col) and (o ->> 'business_id') is not distinct from (n ->> 'business_id');
    if kind = 'customer' and not exists (select 1 from public.customers c where c.id = v and c.business_id = v_business) then
      raise exception 'TENANT_MISMATCH: % is not a customer of this business', col using errcode = '23514';
    elsif kind = 'staff' and not exists (select 1 from public.staff_members s where s.id = v and s.business_id = v_business) then
      raise exception 'TENANT_MISMATCH: % is not a staff member of this business', col using errcode = '23514';
    elsif kind = 'member' and not exists (select 1 from public.business_members m where m.user_id = v and m.business_id = v_business) then
      raise exception 'TENANT_MISMATCH: % is not a member of this business', col using errcode = '23514';
    end if;
  end loop;
  return new;
end $function$;
revoke all on function public.zella_tenant_link_guard() from public, anon, authenticated;

commit;
