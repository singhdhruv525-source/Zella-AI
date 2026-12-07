-- Rollback of sql/zella_form_lead_match.sql: exact. zella_capture_web_lead and zella_meta_capture_lead go back to the
-- definitions that file found (from zella_function_archive); the trigger zella_form_consent_confirm and the functions
-- zella_form_lead_review, zella_form_consent_confirm_trg, zella_form_detail_blocked, zella_form_recent_submission,
-- zella_form_submission_lock, zella_form_lead_release_keys and zella_form_not_called_note (the staff sentence for a
-- skipped callback, D-255) are dropped. Leads, duplicate reviews, tasks and consents
-- made meanwhile stay: they are the business's records (a lead's pending form consent stays as evidence on it).
-- The key helper zella_contact_key (sql/zella_contact_key.sql, D-249) is not this file's: it stays; roll it back after
-- this, with its own rollback.
-- After it, a form with a phone or email on file writes onto that customer again (the gap that file closed).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless every object it restores or drops is exactly that file's version
-- (applied) or exactly what it found (already rolled back): the two capture functions and their archived originals,
-- the seven new functions (definition, and no grant beyond their owner) and the trigger (definition, enabled). A missing,
-- drifted or mixed state is drift.
-- The leads' three indexes on customers (key, phone key, email key) are not dropped here: dropping one inside this
-- transaction would hold up every read of customers, the voice path's caller lookup included (REL-1, AI-12). This
-- rollback runs first, takes no lock on customers, and waits at most 1 second for any lock it needs (lock_timeout),
-- then stops, changing nothing. It leaves the indexes marked as this change's (comment 'zella_form_lead_match') in
-- place: the live zella_form_lead_review uses the key index (ON CONFLICT) until this rollback removes it, so dropping
-- them first would make every matched form lead fail (AUT-4). It ends with a notice naming the marked indexes. Then,
-- as a separate owner step (docs/admin/DEPLOY_ORDER.md), drop each one it named with DROP INDEX CONCURRENTLY, one
-- statement at a time, outside a transaction (only those; this lists the marked ones again):
--   select indexrelid::regclass from pg_index where indexrelid::regclass::text like 'customers_form_lead_%' and obj_description(indexrelid, 'pg_class') = 'zella_form_lead_match';
--   drop index concurrently if exists public.customers_form_lead_key_idx;
--   drop index concurrently if exists public.customers_form_lead_phone_key_idx;
--   drop index concurrently if exists public.customers_form_lead_email_key_idx;
-- After that step the structure is exactly what the file found. One with the same definition and no mark is not this
-- change's and stays.
-- After restoring it checks the result is exactly what the file found. Read committed only (ISOLATION_REQUIRED), under
-- the zella_schema_change lock. Safe to run twice. Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '1s';

do $$
declare
  trg constant text := 'CREATE TRIGGER zella_form_consent_confirm AFTER UPDATE OF status ON public.duplicate_reviews FOR EACH ROW EXECUTE FUNCTION zella_form_consent_confirm_trg()';
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)', '9135680d4ed9bf46b4651320caf7b106', '70e55944c6fed3f9544065ec4048b11c'),
    jsonb_build_array('public.zella_meta_capture_lead(uuid,jsonb,text)', 'aaa1ee963b439f35899042b924081109', '82fa32924455dc28216ebdf70ecf6f08'));
  news constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_form_lead_review(uuid,text,text,text,text,text,text,jsonb,jsonb,boolean)', '138f1cd0b7959482e4ed23a4b6d128e1'),
    jsonb_build_array('public.zella_form_consent_confirm_trg()', '92a9adc51fd73c37bf12e5e6b8d01826'),
    jsonb_build_array('public.zella_form_detail_blocked(uuid,text,text,text,text)', '584913f9e7f552831a50c72cb81581af'),
    jsonb_build_array('public.zella_form_recent_submission(uuid,text,text,text)', '062091b2df00128b15c4dc644da0cac1'),
    jsonb_build_array('public.zella_form_lead_release_keys(uuid,uuid,text[])', 'd849b769a2e97d516e24c389f8dfd012'),
    jsonb_build_array('public.zella_form_submission_lock(uuid,text,text)', 'bc0ce0919ec19a03bbf49518c430bee8'),
    jsonb_build_array('public.zella_form_not_called_note(text)', 'e04d1dd87f5ad4f53736ee0bc6cf6531'));
  f jsonb; cur text; a record; st text[] := '{}'; v_marked text;
begin
  -- every object this rollback restores or drops must be either that file's version ('applied') or what it found
  -- ('original'); all applied: roll back; all original: already rolled back, nothing to do; drifted, missing or a mix:
  -- ROLLBACK_DRIFT and nothing changes (the class CodeAnt found on #725)
  for f in select * from jsonb_array_elements(fns) loop
    if to_regprocedure(f ->> 0) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', f ->> 0; end if;
    cur := md5(pg_get_functiondef((f ->> 0)::regprocedure));
    select * into a from public.zella_function_archive where migration = 'zella_form_lead_match' and signature = f ->> 0;
    st := st || case when cur = f ->> 2 and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = f ->> 1 then 'applied:' || (f ->> 0)
                     when cur = f ->> 1 and a.definition is null then 'original:' || (f ->> 0)
                     else 'drift:' || (f ->> 0) end;
  end loop;
  -- the new functions: this file's definition, and no grant to anyone but their owner
  for f in select * from jsonb_array_elements(news) loop
    st := st || case when to_regprocedure(f ->> 0) is null then 'original:' || (f ->> 0)
                     when md5(pg_get_functiondef(to_regprocedure(f ->> 0))) = f ->> 1
                      and (select coalesce(string_agg(pg_get_userbyid(x.grantee) || ':' || x.privilege_type, ','), '')
                             from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                            where p.oid = to_regprocedure(f ->> 0) and x.grantee <> p.proowner) = '' then 'applied:' || (f ->> 0)
                     else 'drift:' || (f ->> 0) end;
  end loop;
  st := st || case when not exists (select 1 from pg_trigger where tgrelid = 'public.duplicate_reviews'::regclass and tgname = 'zella_form_consent_confirm') then 'original:trigger'
                   when (select pg_get_triggerdef(oid) = trg and tgenabled = 'O' from pg_trigger where tgrelid = 'public.duplicate_reviews'::regclass and tgname = 'zella_form_consent_confirm') then 'applied:trigger'
                   else 'drift:trigger' end;
  if exists (select 1 from unnest(st) x where x like 'drift:%')
     or (exists (select 1 from unnest(st) x where x like 'applied:%') and exists (select 1 from unnest(st) x where x like 'original:%')) then
    raise exception 'ROLLBACK_DRIFT: the schema is neither what zella_form_lead_match.sql made nor what it found (%). Nothing was changed.', array_to_string(st, ', ');
  end if;
  -- this change's indexes (marked 'zella_form_lead_match') stay: the live zella_form_lead_review needs the key index
  -- (its ON CONFLICT) until this rollback has removed it, so the owner drops them concurrently after this rollback.
  -- They are allowed to remain here, in either state; the next step is named at the end (and when nothing is left to
  -- roll back)
  select string_agg(c.relname, ', ' order by c.relname) into v_marked from pg_class c
   where c.relname in ('customers_form_lead_key_idx', 'customers_form_lead_phone_key_idx', 'customers_form_lead_email_key_idx')
     and c.relnamespace = 'public'::regnamespace and obj_description(c.oid, 'pg_class') = 'zella_form_lead_match';
  if not exists (select 1 from unnest(st) x where x like 'applied:%') then   -- already rolled back
    if v_marked is not null then
      raise notice 'NEXT_STEP: drop these indexes with DROP INDEX CONCURRENTLY, one at a time (this file''s header): %', v_marked;
    end if;
    return;
  end if;
  for f in select * from jsonb_array_elements(fns) loop
    select * into a from public.zella_function_archive where migration = 'zella_form_lead_match' and signature = f ->> 0;
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_form_lead_match';
  execute 'drop trigger zella_form_consent_confirm on public.duplicate_reviews';
  execute 'drop function public.zella_form_consent_confirm_trg()';
  execute 'drop function public.zella_form_lead_review(uuid, text, text, text, text, text, text, jsonb, jsonb, boolean)';
  execute 'drop function public.zella_form_detail_blocked(uuid, text, text, text, text)';
  execute 'drop function public.zella_form_recent_submission(uuid, text, text, text)';
  execute 'drop function public.zella_form_submission_lock(uuid, text, text)';
  execute 'drop function public.zella_form_lead_release_keys(uuid, uuid, text[])';
  execute 'drop function public.zella_form_not_called_note(text)';
  -- the result must be exactly what the file found; anything else undoes this whole rollback
  for f in select * from jsonb_array_elements(fns) loop
    if md5(pg_get_functiondef((f ->> 0)::regprocedure)) <> f ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', f ->> 0;
    end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(news) n where to_regprocedure(n ->> 0) is not null)
     or exists (select 1 from pg_trigger where tgrelid = 'public.duplicate_reviews'::regclass and tgname = 'zella_form_consent_confirm') then
    raise exception 'ROLLBACK_DRIFT: the result is not the structure the file found';
  end if;
  if v_marked is not null then
    raise notice 'NEXT_STEP: drop these indexes with DROP INDEX CONCURRENTLY, one at a time (this file''s header): %', v_marked;
  end if;
end $$;
-- zella_evidence_time, the shared safe reader of a time in evidence (this file and #728's
-- sql/zella_consent_tie_opt_out.sql and sql/zella_consent_tie_callbacks.sql each create the same one): dropped once
-- no function uses it any more, so the rollback is exact in every order (another file still applied keeps it)
do $$ begin
  if to_regprocedure('public.zella_evidence_time(jsonb,text)') is null then return; end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_time(jsonb,text)'))) <> '4be8b3fa9720cedf95afbadd48ab86ee' then
    raise exception 'ROLLBACK_DRIFT: zella_evidence_time is not the version these files made. Nothing was changed.';
  end if;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid <> 'public.zella_evidence_time(jsonb,text)'::regprocedure
                   and p.prosrc like '%zella_evidence_time(%') then
    drop function public.zella_evidence_time(jsonb, text);
  end if;
end $$;
commit;
