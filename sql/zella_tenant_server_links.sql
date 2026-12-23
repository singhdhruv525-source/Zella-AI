-- Zella Voice: the last links between two of a business's records that had no key with the business in it (tenant isolation
-- audit F-10; TEN-5, REQ-DB-ISO-03).
-- WHY: 31 link columns, nearly all written only by the server, proved nothing about whose record they named: 27 had no key at all
--   (6 of them only the guard of sql/zella_tenant_link_arrays.sql), and 4 sign-up links a key on the id alone.
-- WHAT IT ADDS, for each, named as sql/zella_same_business_links.sql names them: a key <table>_<column>_fkey_same_biz on (business_id,
--   column) and an index for it; and the parent's unique index on (business_id, id) where it had none (8 tables).
--   When the record named is deleted: a link that may be empty is emptied (only the link; the row stays), the three that can't
--   be empty go with it (industry_automation_runs and on_call_reminders_sent: markers that a step was done for that record), and
--   the four sign-up links keep the rule of the key they already have.
-- A ROW WITH NO BUSINESS YET skips such a key. signup_checkouts and signup_provision_jobs always have one. An application may not:
--   signup_applications_hold_has_business (new check) refuses a card hold on one without a business, and its checkout is checked
--   by the key when the business is set. support_chats.application_id gets no key, because a chat keeps its business while its
--   person's next application has none yet; the trigger zz_support_chat_link (new) refuses another person's application, or
--   one of another business, whether or not the chat has a business.
-- NOT CHANGED: columns that can never have such a key; each is named with its reason in tests/tenant_isolation/proof_test.sql (F-10),
--   which fails for any other. The 141 older keys on the id alone beside a key like these may be dropped one day (DB-6); nothing
--   needs it.
-- PRODUCTION, read only, 22 Dec 2026: 0 rows would be refused.
-- VERSION GUARD (DB-3): every key and index is absent or this file's. REVIEW_NEEDED, nothing changed, when a row names another
--   business's record or one that is gone (DB-5). Read committed, zella_schema_change lock, safe to run twice (DB-2).
-- NEEDS, applied first: sql/zella_tenant_link_arrays.sql.
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/run.sh (F-10). Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_tenant_server_links_rollback.sql (exact; links emptied meanwhile stay empty). DEPLOY: with the owner's approval (NN-4),
--   outside busy hours: it locks its tables against writes, never reads, for a moment.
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
do $do$ begin
  if to_regprocedure('public.zella_tenant_array_guard()') is null then raise exception 'VERSION_MISMATCH: apply sql/zella_tenant_link_arrays.sql first'; end if;
end $do$;
-- the new functions: absent, or exactly this file's
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_support_chat_link_guard()', '112287d28794b25db5c7c26e1e7216de')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', e.sig;
    end if;
  end loop;
end $do$;
do $do$
declare r record;
begin
  for r in select * from zt_links loop
    if to_regclass(r.child) is null or to_regclass(r.parent) is null then raise exception 'VERSION_MISMATCH: % or % is missing', r.child, r.parent; end if;
    if exists (select 1 from pg_constraint where conname = r.child || '_' || r.col || '_fkey_same_biz' and conrelid = to_regclass(r.child)
                 and pg_get_constraintdef(oid) <> format('FOREIGN KEY (business_id, %s) REFERENCES %s(business_id, id)%s', r.col, r.parent, r.del))
       or exists (select 1 from pg_indexes where schemaname = 'public' and indexname = r.child || '_' || r.col || '_same_biz_idx'
                 and indexdef <> format('CREATE INDEX %s ON %spublic.%s USING btree (business_id, %s) WHERE (%s IS NOT NULL)', r.child || '_' || r.col || '_same_biz_idx',
                                        case when (select relkind from pg_class where oid = to_regclass(r.child)) = 'p' then 'ONLY ' else '' end, r.child, r.col, r.col)) then
      raise exception 'VERSION_MISMATCH: a different key or index for %.% exists', r.child, r.col;
    end if;
  end loop;
  for r in select unnest(array['blocked_times', 'email_messages', 'lead_submissions', 'on_call_shifts', 'retention_purge_runs', 'signup_applications', 'staff_notifications', 'website_forms']) as t loop
    if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = r.t || '_biz_id_key'
                 and indexdef <> format('CREATE UNIQUE INDEX %s_biz_id_key ON public.%s USING btree (business_id, id)', r.t, r.t)) then
      raise exception 'VERSION_MISMATCH: a different %_biz_id_key exists', r.t;
    end if;
  end loop;
end $do$;
do $do$ begin
  if exists (select 1 from pg_trigger where tgrelid = 'public.support_chats'::regclass and tgname = 'zz_support_chat_link' and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zz_support_chat_link BEFORE INSERT OR UPDATE OF application_id, business_id, user_id ON public.support_chats FOR EACH ROW EXECUTE FUNCTION zella_support_chat_link_guard()')
     or exists (select 1 from pg_constraint where conrelid = 'public.signup_applications'::regclass and conname = 'signup_applications_hold_has_business' and pg_get_constraintdef(oid) <> 'CHECK (((hold_checkout_id IS NULL) OR (business_id IS NOT NULL)))') then
    raise exception 'VERSION_MISMATCH: a different zz_support_chat_link or signup_applications_hold_has_business exists';
  end if;
end $do$;
lock table public.agent_config_versions, public.appointment_reminders, public.appointments, public.automation_runs, public.automation_runs_pre_partition, public.automations, public.billing_checkouts, public.billing_events, public.billing_periods, public.blocked_times, public.book_anyway_uses, public.business_assistants, public.business_deletion_requests, public.business_plans, public.callbacks, public.calls, public.crm_records, public.customer_requests, public.customers, public.email_events, public.email_messages, public.followup_tasks, public.google_lead_events, public.industry_automation_runs, public.lead_submissions, public.on_call_reminders_sent, public.on_call_shifts, public.price_change_notices, public.renewal_change_invoices, public.restaurant_tables, public.retention_purge_runs, public.signup_applications, public.signup_checkouts, public.signup_provision_jobs, public.staff_members, public.staff_notifications, public.subscriptions, public.support_chats, public.table_events, public.table_states, public.time_off_requests, public.usage_threshold_events, public.waitlist_entries, public.website_forms in share row exclusive mode;
do $do$
declare r record; n bigint; bad text := '';
begin
  for r in select * from zt_links loop
    execute format('select count(*) from public.%I c where c.%I is not null and c.business_id is not null and not exists (select 1 from public.%I p where p.id = c.%I and p.business_id = c.business_id)',
                   r.child, r.col, r.parent, r.col) into n;
    if n > 0 then bad := bad || format(' %s.%s (%s rows)', r.child, r.col, n); end if;
  end loop;
  if bad <> '' then raise exception 'REVIEW_NEEDED: rows name a record of another business, or one that is gone:%. Nothing was changed; the owner reviews them first (DB-5).', bad; end if;
end $do$;
create unique index if not exists blocked_times_biz_id_key on public.blocked_times (business_id, id);
create unique index if not exists email_messages_biz_id_key on public.email_messages (business_id, id);
create unique index if not exists lead_submissions_biz_id_key on public.lead_submissions (business_id, id);
create unique index if not exists on_call_shifts_biz_id_key on public.on_call_shifts (business_id, id);
create unique index if not exists retention_purge_runs_biz_id_key on public.retention_purge_runs (business_id, id);
create unique index if not exists signup_applications_biz_id_key on public.signup_applications (business_id, id);
create unique index if not exists staff_notifications_biz_id_key on public.staff_notifications (business_id, id);
create unique index if not exists website_forms_biz_id_key on public.website_forms (business_id, id);
do $do$
declare r record; v_parted boolean;
begin
  for r in select * from zt_links l where not exists (select 1 from pg_constraint where conname = l.child || '_' || l.col || '_fkey_same_biz' and conrelid = to_regclass(l.child)) loop
    v_parted := (select relkind = 'p' from pg_class where oid = to_regclass(r.child));   -- a partitioned table takes no NOT VALID key
    execute format('alter table public.%I add constraint %I foreign key (business_id, %I) references public.%I (business_id, id)%s%s', r.child,
                   r.child || '_' || r.col || '_fkey_same_biz', r.col, r.parent, r.del, case when v_parted then '' else ' not valid' end);
    if not v_parted then execute format('alter table public.%I validate constraint %I', r.child, r.child || '_' || r.col || '_fkey_same_biz'); end if;
  end loop;
  for r in select * from zt_links loop
    execute format('create index if not exists %I on public.%I (business_id, %I) where %I is not null', r.child || '_' || r.col || '_same_biz_idx', r.child, r.col, r.col);
  end loop;
end $do$;
create or replace function public.zella_support_chat_link_guard() returns trigger
language plpgsql security definer set search_path to 'public' as $function$
declare a public.signup_applications;
begin
  -- a Help chat follows its person: its application is that same person's, and never one of a business other than the chat's.
  -- Not a key: a chat keeps its business while its person's next application has none yet (zella_support_chat_bind)
  if new.application_id is null then return new; end if;
  select * into a from public.signup_applications where id = new.application_id;
  if a.id is not null and (a.user_id is distinct from new.user_id or (a.business_id is not null and new.business_id is not null and a.business_id <> new.business_id)) then
    raise exception 'TENANT_MISMATCH: application_id is not an application of this chat''s person and business' using errcode = '23514';
  end if;
  return new;
end $function$;
revoke all on function public.zella_support_chat_link_guard() from public, anon, authenticated, service_role;
do $do$ begin
  if exists (select 1 from public.support_chats c join public.signup_applications a on a.id = c.application_id where a.user_id is distinct from c.user_id or a.business_id <> c.business_id)
     or exists (select 1 from public.signup_applications where hold_checkout_id is not null and business_id is null) then
    raise exception 'REVIEW_NEEDED: a Help chat names another person''s or business''s application, or a card hold has no business. Nothing was changed.';
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.support_chats'::regclass and tgname = 'zz_support_chat_link') then
    execute 'CREATE TRIGGER zz_support_chat_link BEFORE INSERT OR UPDATE OF application_id, business_id, user_id ON public.support_chats FOR EACH ROW EXECUTE FUNCTION zella_support_chat_link_guard()';
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.signup_applications'::regclass and conname = 'signup_applications_hold_has_business') then
    alter table public.signup_applications add constraint signup_applications_hold_has_business check (hold_checkout_id is null or business_id is not null);
  end if;
end $do$;
commit;
