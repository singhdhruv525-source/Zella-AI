-- Zella Voice: the two links made after sql/zella_tenant_server_links.sql get a key with the business in it (tenant isolation audit F-10; TEN-5,
--   REQ-DB-ISO-03). Found by tests/tenant_isolation and tests/same_business_links on production now, 23 Dec 2026.
-- WHY: every link between two of a business's records has a key on (business_id, column), so a row can never name another business's record.
--   Two came later without one. business_addons.checkout_addon_id (sql/zella_signup_addons_recorded.sql) has a key on the id alone; Stripe
--   is told what to bill from it. staff_invitation_admin_reasons.invitation_id (sql/zella_admin_staff_invite.sql) has none at all. Only
--   the server writes them, from the right record, but nothing in the database proved it.
-- WHAT: the keys business_addons_checkout_addon_id_fkey_same_biz and staff_invitation_admin_reasons_invitation_id_fkey_same_biz, an index for the
--   first (the second has one already), and the unique index on (business_id, id) each parent needs. The older key on the add-on's id alone
--   stays, and so does its rule: deleting a line an add-on names is refused. An invitation with a reason can't be deleted alone either: nothing
--   does that, invitations are canceled and kept. Deleting the business removes all of them.
-- NOT CHANGED: staff_invitation_admin_reasons.audit_log_id can't have such a key: audit_logs is split by month, so its only unique key includes
--   created_at (named with that reason in tests/tenant_isolation/proof_test.sql, as concurrent_call_limit_reasons.audit_log_id is).
-- VERSION GUARD (DB-3): each key and index is absent or this file's, otherwise VERSION_MISMATCH. REVIEW_NEEDED, nothing changed, when a
--   row names another business's record, or one that is gone (DB-5). Read committed, zella_schema_change lock, safe to run twice (DB-2).
-- NEEDS: sql/zella_signup_addons_recorded.sql and sql/zella_admin_staff_invite.sql (both applied). LOCKS: writes to the four tables wait for a moment, reads don't.
-- TESTS: tests/tenant_late_links/run.sh, tests/tenant_isolation/run.sh (F-10), tests/same_business_links/run.sh. Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_tenant_late_links_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
set local search_path = public, pg_catalog;   -- the definitions below are compared as Postgres prints them with this path
do $do$
declare e record; v text;
begin
  if to_regclass('public.business_addons') is null or to_regclass('public.billing_checkout_plan_addons') is null
     or not exists (select 1 from pg_constraint where conrelid = 'public.business_addons'::regclass and conname = 'business_addons_checkout_addon_id_fkey'
                      and pg_get_constraintdef(oid) = 'FOREIGN KEY (checkout_addon_id) REFERENCES billing_checkout_plan_addons(id)') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_signup_addons_recorded.sql first';
  end if;
  if not exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'staff_invitation_admin_reasons_invitation_idx' and indexdef = 'CREATE INDEX staff_invitation_admin_reasons_invitation_idx ON public.staff_invitation_admin_reasons USING btree (business_id, invitation_id, created_at DESC)') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_admin_staff_invite.sql first';
  end if;
  for e in select * from (values
      ('business_addons_checkout_addon_id_fkey_same_biz', 'FOREIGN KEY (business_id, checkout_addon_id) REFERENCES billing_checkout_plan_addons(business_id, id)'),
      ('billing_checkout_plan_addons_biz_id_key', 'CREATE UNIQUE INDEX billing_checkout_plan_addons_biz_id_key ON public.billing_checkout_plan_addons USING btree (business_id, id)'),
      ('business_addons_checkout_addon_id_same_biz_idx', 'CREATE INDEX business_addons_checkout_addon_id_same_biz_idx ON public.business_addons USING btree (business_id, checkout_addon_id) WHERE (checkout_addon_id IS NOT NULL)'),
      ('staff_invitation_admin_reasons_invitation_id_fkey_same_biz', 'FOREIGN KEY (business_id, invitation_id) REFERENCES business_invitations(business_id, id)'),
      ('business_invitations_biz_id_key', 'CREATE UNIQUE INDEX business_invitations_biz_id_key ON public.business_invitations USING btree (business_id, id)')) x(name, want) loop
    v := (select pg_get_constraintdef(c.oid) || case when c.convalidated then '' else ' NOT VALID' end from pg_constraint c where c.conname = e.name and c.conrelid in ('public.business_addons'::regclass, 'public.staff_invitation_admin_reasons'::regclass)
                 union all select i.indexdef from pg_indexes i where i.schemaname = 'public' and i.indexname = e.name);
    if v is not null and v <> e.want then raise exception 'VERSION_MISMATCH: a different % exists', e.name; end if;
  end loop;
end $do$;
lock table public.billing_checkout_plan_addons, public.business_addons, public.business_invitations, public.staff_invitation_admin_reasons in share row exclusive mode;
do $do$
declare n bigint;
begin
  select count(*) into n from public.business_addons a
   where a.checkout_addon_id is not null and not exists (select 1 from public.billing_checkout_plan_addons p where p.id = a.checkout_addon_id and p.business_id = a.business_id);
  if n > 0 then raise exception 'REVIEW_NEEDED: % add-ons name a checkout line of another business. Nothing was changed; the owner reviews them first (DB-5).', n; end if;
  select count(*) into n from public.staff_invitation_admin_reasons r
   where not exists (select 1 from public.business_invitations p where p.id = r.invitation_id and p.business_id = r.business_id);
  if n > 0 then raise exception 'REVIEW_NEEDED: % invitation reasons name an invitation of another business, or one that is gone. Nothing was changed; the owner reviews them first (DB-5).', n; end if;
end $do$;
create unique index if not exists billing_checkout_plan_addons_biz_id_key on public.billing_checkout_plan_addons (business_id, id);
create unique index if not exists business_invitations_biz_id_key on public.business_invitations (business_id, id);
create index if not exists business_addons_checkout_addon_id_same_biz_idx on public.business_addons (business_id, checkout_addon_id) where checkout_addon_id is not null;
do $do$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_addons'::regclass and conname = 'business_addons_checkout_addon_id_fkey_same_biz') then
    alter table public.business_addons add constraint business_addons_checkout_addon_id_fkey_same_biz
      foreign key (business_id, checkout_addon_id) references public.billing_checkout_plan_addons (business_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.staff_invitation_admin_reasons'::regclass and conname = 'staff_invitation_admin_reasons_invitation_id_fkey_same_biz') then
    alter table public.staff_invitation_admin_reasons add constraint staff_invitation_admin_reasons_invitation_id_fkey_same_biz
      foreign key (business_id, invitation_id) references public.business_invitations (business_id, id);
  end if;
end $do$;
commit;
