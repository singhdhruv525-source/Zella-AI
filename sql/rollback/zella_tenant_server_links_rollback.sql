-- Exact rollback of sql/zella_tenant_server_links.sql: its keys, indexes, check, trigger and function dropped. ROLLBACK_DRIFT, nothing changed, when one of them differs. No row
-- changes. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local search_path = public, pg_catalog;   -- the definitions below are compared as Postgres prints them with this path
create temp table zt_links (child text, col text, parent text, del text) on commit drop;
insert into zt_links values
  ('appointment_reminders', 'customer_id', 'customers', ' ON DELETE SET NULL (customer_id)'),
  ('automation_runs', 'customer_id', 'customers', ' ON DELETE SET NULL (customer_id)'),
  ('automation_runs_pre_partition', 'customer_id', 'customers', ' ON DELETE SET NULL (customer_id)'),
  ('billing_events', 'subscription_id', 'subscriptions', ' ON DELETE SET NULL (subscription_id)'),
  ('book_anyway_uses', 'staff_id', 'staff_members', ' ON DELETE SET NULL (staff_id)'),
  ('business_assistants', 'in_flight_version_id', 'agent_config_versions', ' ON DELETE SET NULL (in_flight_version_id)'),
  ('customer_requests', 'call_id', 'calls', ' ON DELETE SET NULL (call_id)'),
  ('email_events', 'email_message_id', 'email_messages', ' ON DELETE SET NULL (email_message_id)'),
  ('followup_tasks', 'call_id', 'calls', ' ON DELETE SET NULL (call_id)'),
  ('google_lead_events', 'submission_id', 'lead_submissions', ' ON DELETE SET NULL (submission_id)'),
  ('industry_automation_runs', 'automation_id', 'automations', ' ON DELETE CASCADE'),
  ('industry_automation_runs', 'record_id', 'crm_records', ' ON DELETE CASCADE'),
  ('lead_submissions', 'callback_id', 'callbacks', ' ON DELETE SET NULL (callback_id)'),
  ('lead_submissions', 'customer_id', 'customers', ' ON DELETE SET NULL (customer_id)'),
  ('lead_submissions', 'form_id', 'website_forms', ' ON DELETE SET NULL (form_id)'),
  ('on_call_reminders_sent', 'shift_id', 'on_call_shifts', ' ON DELETE CASCADE'),
  ('price_change_notices', 'plan_id', 'business_plans', ' ON DELETE SET NULL (plan_id)'),
  ('renewal_change_invoices', 'period_id', 'billing_periods', ' ON DELETE SET NULL (period_id)'),
  ('table_events', 'appointment_id', 'appointments', ' ON DELETE SET NULL (appointment_id)'),
  ('table_events', 'table_id', 'restaurant_tables', ' ON DELETE SET NULL (table_id)'),
  ('table_states', 'appointment_id', 'appointments', ' ON DELETE SET NULL (appointment_id)'),
  ('time_off_requests', 'blocked_time_id', 'blocked_times', ' ON DELETE SET NULL (blocked_time_id)'),
  ('usage_threshold_events', 'notification_id', 'staff_notifications', ' ON DELETE SET NULL (notification_id)'),
  ('waitlist_entries', 'appointment_id', 'appointments', ' ON DELETE SET NULL (appointment_id)'),
  ('waitlist_entries', 'offered_staff_id', 'staff_members', ' ON DELETE SET NULL (offered_staff_id)'),
  ('waitlist_entries', 'staff_id', 'staff_members', ' ON DELETE SET NULL (staff_id)'),
  ('business_deletion_requests', 'run_id', 'retention_purge_runs', ' ON DELETE SET NULL (run_id)'),
  ('signup_applications', 'hold_checkout_id', 'billing_checkouts', ''),
  ('signup_checkouts', 'application_id', 'signup_applications', ''),
  ('signup_checkouts', 'checkout_id', 'billing_checkouts', ''),
  ('signup_provision_jobs', 'application_id', 'signup_applications', '');
do $do$
declare r record;
begin
  for r in select * from zt_links loop
    if to_regclass(r.child) is null or to_regclass(r.parent) is null then raise exception 'ROLLBACK_DRIFT: % or % is missing', r.child, r.parent; end if;
    if exists (select 1 from pg_constraint where conname = r.child || '_' || r.col || '_fkey_same_biz' and conrelid = to_regclass(r.child)
                 and pg_get_constraintdef(oid) <> format('FOREIGN KEY (business_id, %s) REFERENCES %s(business_id, id)%s', r.col, r.parent, r.del))
       or exists (select 1 from pg_indexes where schemaname = 'public' and indexname = r.child || '_' || r.col || '_same_biz_idx'
                 and indexdef <> format('CREATE INDEX %s ON %spublic.%s USING btree (business_id, %s) WHERE (%s IS NOT NULL)', r.child || '_' || r.col || '_same_biz_idx',
                                        case when (select relkind from pg_class where oid = to_regclass(r.child)) = 'p' then 'ONLY ' else '' end, r.child, r.col, r.col)) then
      raise exception 'ROLLBACK_DRIFT: a different key or index for %.% exists', r.child, r.col;
    end if;
  end loop;
  for r in select unnest(array['blocked_times', 'email_messages', 'lead_submissions', 'on_call_shifts', 'retention_purge_runs', 'signup_applications', 'staff_notifications', 'website_forms']) as t loop
    if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = r.t || '_biz_id_key'
                 and indexdef <> format('CREATE UNIQUE INDEX %s_biz_id_key ON public.%s USING btree (business_id, id)', r.t, r.t)) then
      raise exception 'ROLLBACK_DRIFT: a different %_biz_id_key exists', r.t;
    end if;
  end loop;
end $do$;
do $do$ begin
  if exists (select 1 from pg_trigger where tgrelid = 'public.support_chats'::regclass and tgname = 'zz_support_chat_link' and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zz_support_chat_link BEFORE INSERT OR UPDATE OF application_id, business_id, user_id ON public.support_chats FOR EACH ROW EXECUTE FUNCTION zella_support_chat_link_guard()')
     or exists (select 1 from pg_constraint where conrelid = 'public.signup_applications'::regclass and conname = 'signup_applications_hold_has_business' and pg_get_constraintdef(oid) <> 'CHECK (((hold_checkout_id IS NULL) OR (business_id IS NOT NULL)))') then
    raise exception 'ROLLBACK_DRIFT: a different zz_support_chat_link or signup_applications_hold_has_business exists';
  end if;
end $do$;
do $do$
declare r record;
begin
  for r in select * from zt_links loop
    execute format('alter table public.%I drop constraint if exists %I', r.child, r.child || '_' || r.col || '_fkey_same_biz');
    execute format('drop index if exists public.%I', r.child || '_' || r.col || '_same_biz_idx');
  end loop;
end $do$;
drop index if exists public.blocked_times_biz_id_key;
drop index if exists public.email_messages_biz_id_key;
drop index if exists public.lead_submissions_biz_id_key;
drop index if exists public.on_call_shifts_biz_id_key;
drop index if exists public.retention_purge_runs_biz_id_key;
drop index if exists public.signup_applications_biz_id_key;
drop index if exists public.staff_notifications_biz_id_key;
drop index if exists public.website_forms_biz_id_key;
drop trigger if exists zz_support_chat_link on public.support_chats;
alter table public.signup_applications drop constraint if exists signup_applications_hold_has_business;
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_support_chat_link_guard()', '112287d28794b25db5c7c26e1e7216de')) v(sig, want) loop
    continue when to_regprocedure(e.sig) is null;
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since', e.sig; end if;
    execute format('drop function %s', e.sig);
  end loop;
end $do$;
commit;
