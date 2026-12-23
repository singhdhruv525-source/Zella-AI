-- Exact rollback of sql/zella_tenant_link_arrays.sql: the five zz_tenant_links triggers back to production's, the array guard, its triggers, the nine
-- keys and renewal_checkouts_biz_id_key dropped. No row changes. ROLLBACK_DRIFT, nothing changed, when one of them differs.
-- Safe to run twice.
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
do $do$
declare r record; d text;
begin
  for r in select * from zt_trg loop
    if to_regclass('public.' || r.tbl) is null then raise exception 'ROLLBACK_DRIFT: % is missing', r.tbl; end if;
    select pg_get_triggerdef(oid) into d from pg_trigger where tgname = r.tg and tgrelid = to_regclass('public.' || r.tbl);
    if coalesce(d, '') not in (r.was, r.want) then raise exception 'ROLLBACK_DRIFT: % on % is not a version this file was written for', r.tg, r.tbl; end if;
  end loop;
  for r in select * from zt_fk loop
    if to_regclass('public.' || r.child) is null or to_regclass('public.' || r.parent) is null then raise exception 'ROLLBACK_DRIFT: % or % is missing', r.child, r.parent; end if;
    if exists (select 1 from pg_constraint where conname = r.fk and conrelid = to_regclass('public.' || r.child)
                 and pg_get_constraintdef(oid) <> format('FOREIGN KEY (business_id, %s) REFERENCES %s(business_id, id)', r.col, r.parent)) then
      raise exception 'ROLLBACK_DRIFT: a different % exists', r.fk;
    end if;
  end loop;
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'renewal_checkouts_biz_id_key'
               and indexdef <> 'CREATE UNIQUE INDEX renewal_checkouts_biz_id_key ON public.renewal_checkouts USING btree (business_id, id)') then
    raise exception 'ROLLBACK_DRIFT: a different renewal_checkouts_biz_id_key exists';
  end if;
end $do$;
do $do$
declare r record;
begin
  for r in select * from zt_trg t where exists (select 1 from pg_trigger where tgname = t.tg and tgrelid = to_regclass('public.' || t.tbl) and pg_get_triggerdef(oid) = t.want) loop
    execute format('drop trigger %I on public.%I', r.tg, r.tbl);
    if r.was <> '' then execute r.was; end if;
  end loop;
  for r in select * from zt_fk loop execute format('alter table public.%I drop constraint if exists %I', r.child, r.fk); end loop;
end $do$;
drop index if exists public.renewal_checkouts_biz_id_key;
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_tenant_array_guard()', '376746a61c86c2f5b38d3ef462c3652d')) v(sig, want) loop
    continue when to_regprocedure(e.sig) is null;
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since', e.sig; end if;
    execute format('drop function %s', e.sig);
  end loop;
end $do$;
commit;
