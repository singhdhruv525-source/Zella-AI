-- Undoes sql/zella_admin_documents.sql: drops its two functions, its index and the review_checks check, only if both
-- functions are exactly that file's version (otherwise ROLLBACK_DRIFT and nothing changes). The column review_checks is
-- dropped only while it holds nothing; once a decision has stored a checklist it is kept, with its values, and a notice
-- says so (DB-4: a rollback never deletes data). It locks the table first, so a decision can't commit between that
-- check and the drop. Documents, statuses, reasons and audit rows are never touched.
-- Safe to run twice. The Verification screen then reads through the edge actions documents_queue and document_review
-- again.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_documents_page(jsonb)": "f594edb6f48bd4812d7a54ec7bc6b95e",
  "public.zella_admin_document_decide(uuid,text,text,jsonb,text)": "996f7dd1e4adf81b19446003d5b67a3a"
}';
begin
  -- first, so no decision can store a checklist between the check below and the drop of its column
  lock table public.business_verification_documents in access exclusive mode;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_document_decide(uuid, text, text, jsonb, text);
  drop function if exists public.zella_admin_documents_page(jsonb);
  drop index if exists public.business_verification_documents_status_idx;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_verification_documents'
              and column_name = 'review_checks') then
    if exists (select 1 from public.business_verification_documents where review_checks is not null) then
      raise notice 'business_verification_documents.review_checks holds stored checklists, so it is kept';
    else
      alter table public.business_verification_documents drop constraint if exists business_verification_documents_review_checks_check;
      alter table public.business_verification_documents drop column review_checks;
    end if;
  end if;
end $$;
commit;
