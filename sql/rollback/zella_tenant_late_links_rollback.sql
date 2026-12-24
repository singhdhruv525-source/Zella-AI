-- Exact rollback of sql/zella_tenant_late_links.sql: its two keys and three indexes dropped. No row changes. ROLLBACK_DRIFT, nothing changed, when one
-- of them differs. Read committed only, under the zella_schema_change lock. Safe to run twice.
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
  for e in select * from (values
      ('business_addons_checkout_addon_id_fkey_same_biz', 'FOREIGN KEY (business_id, checkout_addon_id) REFERENCES billing_checkout_plan_addons(business_id, id)'),
      ('billing_checkout_plan_addons_biz_id_key', 'CREATE UNIQUE INDEX billing_checkout_plan_addons_biz_id_key ON public.billing_checkout_plan_addons USING btree (business_id, id)'),
      ('business_addons_checkout_addon_id_same_biz_idx', 'CREATE INDEX business_addons_checkout_addon_id_same_biz_idx ON public.business_addons USING btree (business_id, checkout_addon_id) WHERE (checkout_addon_id IS NOT NULL)'),
      ('staff_invitation_admin_reasons_invitation_id_fkey_same_biz', 'FOREIGN KEY (business_id, invitation_id) REFERENCES business_invitations(business_id, id)'),
      ('business_invitations_biz_id_key', 'CREATE UNIQUE INDEX business_invitations_biz_id_key ON public.business_invitations USING btree (business_id, id)')) x(name, want) loop
    v := (select pg_get_constraintdef(c.oid) || case when c.convalidated then '' else ' NOT VALID' end from pg_constraint c where c.conname = e.name and c.conrelid in ('public.business_addons'::regclass, 'public.staff_invitation_admin_reasons'::regclass)
                 union all select i.indexdef from pg_indexes i where i.schemaname = 'public' and i.indexname = e.name);
    if v is not null and v <> e.want then raise exception 'ROLLBACK_DRIFT: % is not that file''s', e.name; end if;
  end loop;
end $do$;
alter table public.business_addons drop constraint if exists business_addons_checkout_addon_id_fkey_same_biz;
alter table public.staff_invitation_admin_reasons drop constraint if exists staff_invitation_admin_reasons_invitation_id_fkey_same_biz;
drop index if exists public.business_addons_checkout_addon_id_same_biz_idx;
drop index if exists public.billing_checkout_plan_addons_biz_id_key;
drop index if exists public.business_invitations_biz_id_key;
commit;
