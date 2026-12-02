-- Rollback of sql/zella_document_second_person.sql: puts zella_admin_document_decide back exactly as archived
-- (sql/zella_admin_documents.sql's version), removes the review guard trigger and its function, and removes the
-- first approval columns while no document holds a first approval (kept otherwise, with a NOTICE, so no record of who
-- approved is lost; the audit rows stay either way). Refuses (ROLLBACK_DRIFT) if zella_admin_document_decide is
-- neither this file's version nor that file's. Deletes no customer data. Safe to run twice.
begin;
set local client_min_messages = warning;

do $$
declare s constant text := 'public.zella_admin_document_decide(uuid,text,text,jsonb,text)'; d text; v_used boolean;
begin
  if to_regprocedure(s) is not null then
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) <> '996f7dd1e4adf81b19446003d5b67a3a' then
      if md5(d) <> 'c39ef70b4fc229468d2c6fc5eb0b4726' then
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
    execute 'select exists (select 1 from public.business_verification_documents where first_verified_by is not null)' into v_used;
    if v_used then
      raise notice 'first_verified_by and first_verified_at kept: documents hold first approvals';
    else
      alter table public.business_verification_documents drop column first_verified_by, drop column first_verified_at;
    end if;
  end if;
end $$;

commit;
