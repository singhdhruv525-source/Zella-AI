-- Zella Voice: a message template belongs to one business, or to one industry, or to everyone; never to a business and an
--   industry at once (TEN-3, docs/ARCHITECTURE.md §6.4; audit R4-2, 23 Dec 2026).
-- WHY: message_templates is a mixed table: business_id for a business's own words, industry_id for an industry's, neither for
--   everyone's. Nothing refused a row with both, which the pickers and the admin pages would each read differently.
-- WHAT: one check, message_templates_one_scope. The three functions that write templates (zella_save_template,
--   zella_admin_template_create, zella_admin_template_save) never write both.
-- VERSION GUARD (DB-3): TEMPLATE_SCOPE_EXISTS, nothing changed, when a row has both (someone says whose it is first; this file
--   never guesses); VERSION_MISMATCH when a check of that name says something else. Read committed, zella_schema_change lock, safe to
--   run twice (DB-2). No data changes. A short lock on message_templates (lock_timeout 3s).
-- TESTS: tests/template_scope/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_template_scope_rollback.sql.
-- DEPLOY: with the owner's approval (NN-4), at any point.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare v_def text := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.message_templates'::regclass and conname = 'message_templates_one_scope');
begin
  if v_def = 'CHECK (((business_id IS NULL) OR (industry_id IS NULL)))' then return; end if;
  if v_def is not null then raise exception 'VERSION_MISMATCH: a different message_templates_one_scope already exists: %', v_def; end if;
  lock table public.message_templates in share row exclusive mode;
  if exists (select 1 from public.message_templates where business_id is not null and industry_id is not null) then
    raise exception 'TEMPLATE_SCOPE_EXISTS: % template(s) name both a business and an industry',
      (select count(*) from public.message_templates where business_id is not null and industry_id is not null);
  end if;
  alter table public.message_templates add constraint message_templates_one_scope check (business_id is null or industry_id is null);
end $$;
commit;
