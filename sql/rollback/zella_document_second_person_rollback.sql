-- Rollback of sql/zella_document_second_person.sql: puts zella_admin_document_decide back exactly as archived
-- (sql/zella_admin_documents.sql's version), removes the review guard trigger and its function, and removes the
-- first approval columns. A first approval still held is cleared first: the writers this puts back don't clear one on a
-- rejection, so a kept approval could count toward verifying after the file is applied again (B3: two fresh approvals).
-- Each cleared approval is written to audit_logs first (business.document_first_approval_cleared, with who approved and
-- when), so no record of who approved is lost; the earlier audit rows stay too. Documents and their status are not
-- changed. Refuses (ROLLBACK_DRIFT) if zella_admin_document_decide is
-- neither this file's version nor that file's. Deletes no customer data. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local client_min_messages = warning;

do $$
declare s constant text := 'public.zella_admin_document_decide(uuid,text,text,jsonb,text)'; d text; v_n integer;
begin
  if to_regprocedure(s) is not null then
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) <> '996f7dd1e4adf81b19446003d5b67a3a' then
      if md5(d) <> 'a91572606518f0365ddf377b2c4fd9e8' then
        raise exception 'ROLLBACK_DRIFT: % is not the version zella_document_second_person.sql made', s;
      end if;
      select definition into d from public.zella_function_archive
       where migration = 'zella_document_second_person' and signature = s and definition_md5 = '996f7dd1e4adf81b19446003d5b67a3a';
      if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
      execute d;
    end if;
  end if;
  delete from public.zella_function_archive where migration = 'zella_document_second_person';

  drop trigger if exists zella_document_review_guard_trg on public.business_verification_documents;
  drop function if exists public.zella_document_review_guard();
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_verification_documents' and column_name = 'first_verified_by') then
    -- the guard trigger is gone, so this update is not refused; the audit row is written before the value is cleared
    execute $q$
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      select business_id, null, 'business.document_first_approval_cleared', 'verification_document', id,
             jsonb_build_object('status', status, 'first_verified_by', first_verified_by, 'first_verified_at', first_verified_at),
             jsonb_build_object('status', status, 'reason', 'rollback')
        from public.business_verification_documents where first_verified_by is not null or first_verified_at is not null$q$;
    get diagnostics v_n = row_count;
    if v_n > 0 then raise notice 'first approvals cleared (audited): %', v_n; end if;
    alter table public.business_verification_documents drop column first_verified_by, drop column first_verified_at;
  end if;
end $$;

commit;
