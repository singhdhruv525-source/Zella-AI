-- Rollback of sql/zella_email_documents.sql: drops the trigger, the five functions, the two tables and the reference
-- sequence. Refuses (ROLLBACK_BLOCKED) once a document exists: documents are a record a business was sent a link to;
-- roll forward instead. Refuses (ROLLBACK_DRIFT) if a function that file made has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d boolean;
  owned constant jsonb := '{
    "public.zella_document_create(uuid,text,text,jsonb)": "1071761f16ca4a8c447a0509a6bc88de",
    "public.zella_document_email_trg()": "2eed35de4bc1e045acb86e38e8a4e1b5",
    "public.zella_document_link_new(uuid)": "b5c104da9a9995667d53bb8cb86cd18d",
    "public.zella_document_link_url(uuid,uuid)": "f4c3aac23891995b06ccca854f31f13e",
    "public.zella_document_open(uuid,text)": "79459c70c0c306bf5acb88ffa1f049de"
  }';
begin
  if to_regclass('public.business_documents') is not null then
    -- writers first, held until commit: no E11 or P7 intent (its trigger makes the document and its link) and no
    -- document or link can be added between this check and the drop
    lock table public.billing_email_intents in share row exclusive mode;
    lock table public.business_documents, public.business_document_links in access exclusive mode;
    execute 'select exists (select 1 from public.business_documents)' into d;
    if d then raise exception 'ROLLBACK_BLOCKED: documents exist; roll forward instead'; end if;
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_documents.sql made', s;
    end if;
  end loop;
  drop trigger if exists zella_document_email on public.billing_email_intents;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
  drop table if exists public.business_document_links;
  drop table if exists public.business_documents;
  drop sequence if exists public.business_document_ref_seq;
end $$;
commit;
