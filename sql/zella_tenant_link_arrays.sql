-- Zella Voice: lists of ids, and links added since the last sweep, stay inside one business (tenant isolation audit F-10,
-- the part that was still open to a mixed row; TEN-5, REQ-DB-ISO-03).
-- WHERE F-10 STANDS: sql/zella_same_business_links.sql (applied) gave 132 links a second key that includes business_id.
--   Still open were three lists of ids (a list can't have a foreign key), links made by files applied after it, and link
--   columns with no key at all.
-- WHAT THIS ADDS:
--   1. zella_tenant_array_guard(), the trigger zz_tenant_arrays on appointments.table_ids, table_combinations.table_ids and
--      recurring_plans.resource_ids: every id in the list must be this business's, else TENANT_MISMATCH (23514).
--   2. The one link guard (zz_tenant_links, ARC-7) on five tables' links that have no key: customer_requests.call_id,
--      followup_tasks.call_id, waitlist_entries.appointment_id and offered_staff_id, table_states.appointment_id,
--      table_events.appointment_id and table_id. A guard, not a key: these keep a link to a row deleted later, as today.
--      An unchanged link is not checked again.
--   3. The second key (business_id, column), named <table>_<column>_fkey_same_biz as the others, for nine links made since.
--      It is NO ACTION: the existing key keeps deciding deletes.
-- LEFT FOR LATER, no mixed row possible through them: dropping the 141 older single keys (the contract step, DB-6). Links with
--   no key and no guard that only the server writes are listed in docs/archive/TENANT_ISOLATION_AUDIT.md, F-10.
-- VERSION GUARD (DB-3): every trigger, key and function is production's or this file's. REVIEW_NEEDED, nothing changed, when a
--   row already links two businesses (DB-5). Read committed, zella_schema_change lock, safe to run twice (DB-2).
-- NEEDS, applied first: sql/zella_tenant_writer_links.sql (the guard's link kinds).
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/run.sh. Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_tenant_link_arrays_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4), outside busy hours.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local search_path = public, pg_catalog;   -- the definitions below are compared as Postgres prints them with this path
create temp table zt_trg (tbl text, tg text, was text, want text) on commit drop;
insert into zt_trg values
  ('customer_requests', 'zz_tenant_links', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.customer_requests FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''assigned_to:member'')', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.customer_requests FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''assigned_to:member'', ''call_id:call'')'),
  ('followup_tasks', 'zz_tenant_links', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.followup_tasks FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'')', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.followup_tasks FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''call_id:call'')'),
  ('waitlist_entries', 'zz_tenant_links', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.waitlist_entries FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''staff_id:staff'')', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.waitlist_entries FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''customer_id:customer'', ''staff_id:staff'', ''appointment_id:appointment'', ''offered_staff_id:staff'')'),
  ('table_states', 'zz_tenant_links', '', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.table_states FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''appointment_id:appointment'')'),
  ('table_events', 'zz_tenant_links', '', 'CREATE TRIGGER zz_tenant_links BEFORE INSERT OR UPDATE ON public.table_events FOR EACH ROW EXECUTE FUNCTION zella_tenant_link_guard(''appointment_id:appointment'', ''table_id:restaurant_table'')'),
  ('appointments', 'zz_tenant_arrays', '', 'CREATE TRIGGER zz_tenant_arrays BEFORE INSERT OR UPDATE OF table_ids, business_id ON public.appointments FOR EACH ROW EXECUTE FUNCTION zella_tenant_array_guard(''table_ids:restaurant_table'')'),
  ('table_combinations', 'zz_tenant_arrays', '', 'CREATE TRIGGER zz_tenant_arrays BEFORE INSERT OR UPDATE OF table_ids, business_id ON public.table_combinations FOR EACH ROW EXECUTE FUNCTION zella_tenant_array_guard(''table_ids:restaurant_table'')'),
  ('recurring_plans', 'zz_tenant_arrays', '', 'CREATE TRIGGER zz_tenant_arrays BEFORE INSERT OR UPDATE OF resource_ids, business_id ON public.recurring_plans FOR EACH ROW EXECUTE FUNCTION zella_tenant_array_guard(''resource_ids:resource'')');
create temp table zt_fk (child text, col text, parent text, fk text) on commit drop;
insert into zt_fk values
  ('call_costs', 'call_id', 'calls', 'call_costs_call_id_fkey_same_biz'),
  ('billing_plan_changes', 'restore_plan_id', 'business_plans', 'billing_plan_changes_restore_plan_id_fkey_same_biz'),
  ('business_assistants', 'desired_version_id', 'agent_config_versions', 'business_assistants_desired_version_id_fkey_same_biz'),
  ('business_assistants', 'synced_version_id', 'agent_config_versions', 'business_assistants_synced_version_id_fkey_same_biz'),
  ('renewal_checkouts', 'subscription_id', 'subscriptions', 'renewal_checkouts_subscription_id_fkey_same_biz'),
  ('renewal_checkouts', 'business_plan_id', 'business_plans', 'renewal_checkouts_business_plan_id_fkey_same_biz'),
  ('renewal_checkouts', 'to_plan_id', 'business_plans', 'renewal_checkouts_to_plan_id_fkey_same_biz'),
  ('billing_checkout_plan_addons', 'checkout_id', 'billing_checkouts', 'billing_checkout_plan_addons_checkout_id_fkey_same_biz'),
  ('renewal_change_invoices', 'checkout_id', 'renewal_checkouts', 'renewal_change_invoices_checkout_id_fkey_same_biz');
do $do$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_tenant_link_guard()'))) is distinct from 'cfa36997455dacb14dd7381b0a36bee5' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_tenant_writer_links.sql first';
  end if;
end $do$;
-- the new functions: absent, or exactly this file's
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_tenant_array_guard()', '376746a61c86c2f5b38d3ef462c3652d')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', e.sig;
    end if;
  end loop;
end $do$;
do $do$
declare r record; d text;
begin
  for r in select * from zt_trg loop
    if to_regclass('public.' || r.tbl) is null then raise exception 'VERSION_MISMATCH: % is missing', r.tbl; end if;
    select pg_get_triggerdef(oid) into d from pg_trigger where tgname = r.tg and tgrelid = to_regclass('public.' || r.tbl);
    if coalesce(d, '') not in (r.was, r.want) then raise exception 'VERSION_MISMATCH: % on % is not a version this file was written for', r.tg, r.tbl; end if;
  end loop;
  for r in select * from zt_fk loop
    if to_regclass('public.' || r.child) is null or to_regclass('public.' || r.parent) is null then raise exception 'VERSION_MISMATCH: % or % is missing', r.child, r.parent; end if;
    if exists (select 1 from pg_constraint where conname = r.fk and conrelid = to_regclass('public.' || r.child)
                 and pg_get_constraintdef(oid) <> format('FOREIGN KEY (business_id, %s) REFERENCES %s(business_id, id)', r.col, r.parent)) then
      raise exception 'VERSION_MISMATCH: a different % exists', r.fk;
    end if;
  end loop;
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'renewal_checkouts_biz_id_key'
               and indexdef <> 'CREATE UNIQUE INDEX renewal_checkouts_biz_id_key ON public.renewal_checkouts USING btree (business_id, id)') then
    raise exception 'VERSION_MISMATCH: a different renewal_checkouts_biz_id_key exists';
  end if;
end $do$;
lock table public.agent_config_versions, public.appointments, public.billing_checkout_plan_addons, public.billing_checkouts, public.billing_plan_changes, public.business_assistants, public.business_plans, public.call_costs, public.calls, public.customer_requests, public.followup_tasks, public.recurring_plans, public.renewal_change_invoices, public.renewal_checkouts, public.subscriptions, public.table_combinations, public.table_events, public.table_states, public.waitlist_entries in share row exclusive mode;
do $do$
declare r record; n bigint; bad text := '';
begin
  for r in select * from zt_fk loop
    execute format('select count(*) from public.%I c join public.%I p on p.id = c.%I where c.business_id is distinct from p.business_id', r.child, r.parent, r.col) into n;
    if n > 0 then bad := bad || format(' %s.%s (%s rows)', r.child, r.col, n); end if;
  end loop;
  if bad <> '' then raise exception 'REVIEW_NEEDED: rows already link two businesses:%. Nothing was changed; the owner reviews them first (DB-5).', bad; end if;
end $do$;
create or replace function public.zella_tenant_array_guard() returns trigger
language plpgsql security definer set search_path to 'public' as $function$
declare
  n jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end;
  v_business uuid := (n ->> 'business_id')::uuid; spec text; col text; kind text; v_ids uuid[]; v_ok boolean;
begin
  -- a list of ids can't have a foreign key: every id in it must be a row of this business (TEN-5)
  foreach spec in array tg_argv loop
    col := split_part(spec, ':', 1); kind := split_part(spec, ':', 2);
    continue when jsonb_typeof(n -> col) is distinct from 'array';
    continue when o is not null and (o -> col) is not distinct from (n -> col) and (o ->> 'business_id') is not distinct from (n ->> 'business_id');
    select array_agg(distinct x::uuid) into v_ids from jsonb_array_elements_text(n -> col) x where x is not null;
    continue when v_ids is null;
    if kind = 'restaurant_table' then v_ok := (select count(*) from public.restaurant_tables t where t.id = any (v_ids) and t.business_id = v_business) = cardinality(v_ids);
    elsif kind = 'resource' then v_ok := (select count(*) from public.resources t where t.id = any (v_ids) and t.business_id = v_business) = cardinality(v_ids);
    else raise exception 'UNKNOWN_LINK_KIND: % for %', kind, col;   -- a trigger set up wrong fails closed (SEC-9)
    end if;
    if not v_ok then
      raise exception 'TENANT_MISMATCH: % has a % of another business', col, case kind when 'resource' then 'resource' else 'table' end using errcode = '23514';
    end if;
  end loop;
  return new;
end $function$;
revoke all on function public.zella_tenant_array_guard() from public, anon, authenticated, service_role;
create unique index if not exists renewal_checkouts_biz_id_key on public.renewal_checkouts (business_id, id);
do $do$
declare r record;
begin
  for r in select * from zt_trg t where not exists (select 1 from pg_trigger where tgname = t.tg and tgrelid = to_regclass('public.' || t.tbl) and pg_get_triggerdef(oid) = t.want) loop
    execute format('drop trigger if exists %I on public.%I', r.tg, r.tbl);   -- production's, checked above
    execute r.want;
  end loop;
  for r in select * from zt_fk f where not exists (select 1 from pg_constraint where conname = f.fk and conrelid = to_regclass('public.' || f.child)) loop
    execute format('alter table public.%I add constraint %I foreign key (business_id, %I) references public.%I (business_id, id) not valid', r.child, r.fk, r.col, r.parent);
    execute format('alter table public.%I validate constraint %I', r.child, r.fk);
  end loop;
end $do$;
commit;
