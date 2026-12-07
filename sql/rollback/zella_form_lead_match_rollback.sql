-- Rollback of sql/zella_form_lead_match.sql: exact. zella_capture_web_lead and zella_meta_capture_lead go back to the
-- definitions that file found (from zella_function_archive); the trigger zella_form_consent_confirm and the functions
-- zella_form_lead_review, zella_form_consent_confirm_trg, zella_form_detail_blocked, zella_form_recent_submission,
-- zella_form_submission_lock and zella_form_lead_release_keys are dropped. Leads, duplicate reviews, tasks and consents
-- made meanwhile stay: they are the business's records (a lead's pending form consent stays as evidence on it).
-- The key helper zella_contact_key (sql/zella_contact_key.sql, D-249) is not this file's: it stays; roll it back after
-- this, with its own rollback.
-- After it, a form with a phone or email on file writes onto that customer again (the gap that file closed).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless every object it restores or drops is exactly that file's version
-- (applied) or exactly what it found (already rolled back): the two capture functions and their archived originals,
-- the six new functions (definition, and no grant beyond their owner), the trigger (definition, enabled) and the leads'
-- three indexes (key, phone key, email key). An index is dropped only when it is this change's: exactly its definition,
-- valid, and marked by that file or the DEPLOY_ORDER prebuild step (comment 'zella_form_lead_match'); one with the same
-- definition and no mark is someone else's and stays. A missing, drifted or mixed state is drift. Dropping an index
-- takes a brief exclusive lock on customers: it waits at most 5 seconds for it (lock_timeout), then stops, changing
-- nothing. After restoring it checks the result is exactly what the file found. Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to
-- run twice. Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '5s';

do $$
declare
  trg constant text := 'CREATE TRIGGER zella_form_consent_confirm AFTER UPDATE OF status ON public.duplicate_reviews FOR EACH ROW EXECUTE FUNCTION zella_form_consent_confirm_trg()';
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)', '9135680d4ed9bf46b4651320caf7b106', '20787b3ca4924e8291cee900b6430721'),
    jsonb_build_array('public.zella_meta_capture_lead(uuid,jsonb,text)', 'aaa1ee963b439f35899042b924081109', '599d64103b98e6e32e82ec7d07a07e75'));
  news constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_form_lead_review(uuid,text,text,text,text,text,text,jsonb,jsonb)', '1e51da9fcb4cb03e47714d5b5602cefa'),
    jsonb_build_array('public.zella_form_consent_confirm_trg()', 'e5f9c24ebaaf2fed5ef088a09fcdde21'),
    jsonb_build_array('public.zella_form_detail_blocked(uuid,text,text,text,text)', '8d02ffb2b32dcfb6abd1ecb35bbaaa86'),
    jsonb_build_array('public.zella_form_recent_submission(uuid,text,text,text)', '062091b2df00128b15c4dc644da0cac1'),
    jsonb_build_array('public.zella_form_lead_release_keys(uuid,uuid,text[])', 'd849b769a2e97d516e24c389f8dfd012'),
    jsonb_build_array('public.zella_form_submission_lock(uuid,text,text)', 'bc0ce0919ec19a03bbf49518c430bee8'));
  idx constant jsonb := jsonb_build_array(
    jsonb_build_array('customers_form_lead_key_idx', 'CREATE UNIQUE INDEX customers_form_lead_key_idx ON public.customers USING btree (business_id, (((metadata -> ''form_lead''::text) ->> ''key''::text))) WHERE ((metadata -> ''form_lead''::text) ? ''key''::text)'),
    jsonb_build_array('customers_form_lead_phone_key_idx', 'CREATE INDEX customers_form_lead_phone_key_idx ON public.customers USING btree (business_id, (((metadata -> ''form_lead''::text) ->> ''phone_key''::text))) WHERE ((metadata -> ''form_lead''::text) ? ''phone_key''::text)'),
    jsonb_build_array('customers_form_lead_email_key_idx', 'CREATE INDEX customers_form_lead_email_key_idx ON public.customers USING btree (business_id, (((metadata -> ''form_lead''::text) ->> ''email_key''::text))) WHERE ((metadata -> ''form_lead''::text) ? ''email_key''::text)'));
  f jsonb; cur text; a record; st text[] := '{}'; v_ours text[] := '{}'; v_reg regclass;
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
  -- each index: absent ('original'), this change's (exact, valid, marked: 'applied', dropped below), the same
  -- definition with no mark (someone else's: neither, it stays), or anything else (drift)
  for f in select * from jsonb_array_elements(idx) loop
    v_reg := to_regclass('public.' || (f ->> 0));
    if v_reg is null then st := st || ('original:' || (f ->> 0));
    elsif pg_get_indexdef(v_reg) = f ->> 1 and (select i.indisvalid and i.indisready from pg_index i where i.indexrelid = v_reg) then
      if obj_description(v_reg, 'pg_class') is not distinct from 'zella_form_lead_match' then
        st := st || ('applied:' || (f ->> 0)); v_ours := v_ours || (f ->> 0);
      end if;
    else st := st || ('drift:' || (f ->> 0));
    end if;
  end loop;
  if exists (select 1 from unnest(st) x where x like 'drift:%')
     or (exists (select 1 from unnest(st) x where x like 'applied:%') and exists (select 1 from unnest(st) x where x like 'original:%')) then
    raise exception 'ROLLBACK_DRIFT: the schema is neither what zella_form_lead_match.sql made nor what it found (%). Nothing was changed.', array_to_string(st, ', ');
  end if;
  if not exists (select 1 from unnest(st) x where x like 'applied:%') then return; end if;   -- already rolled back
  for f in select * from jsonb_array_elements(fns) loop
    select * into a from public.zella_function_archive where migration = 'zella_form_lead_match' and signature = f ->> 0;
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_form_lead_match';
  execute 'drop trigger zella_form_consent_confirm on public.duplicate_reviews';
  execute 'drop function public.zella_form_consent_confirm_trg()';
  execute 'drop function public.zella_form_lead_review(uuid, text, text, text, text, text, text, jsonb, jsonb)';
  execute 'drop function public.zella_form_detail_blocked(uuid, text, text, text, text)';
  execute 'drop function public.zella_form_recent_submission(uuid, text, text, text)';
  execute 'drop function public.zella_form_submission_lock(uuid, text, text)';
  execute 'drop function public.zella_form_lead_release_keys(uuid, uuid, text[])';
  -- the leads keep their keys in metadata; only this change's indexes go
  for f in select * from jsonb_array_elements(to_jsonb(v_ours)) loop
    execute format('drop index public.%I', f #>> '{}');
  end loop;
  -- the result must be exactly what the file found; anything else undoes this whole rollback
  for f in select * from jsonb_array_elements(fns) loop
    if md5(pg_get_functiondef((f ->> 0)::regprocedure)) <> f ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', f ->> 0;
    end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(news) n where to_regprocedure(n ->> 0) is not null)
     or exists (select 1 from pg_trigger where tgrelid = 'public.duplicate_reviews'::regclass and tgname = 'zella_form_consent_confirm')
     or exists (select 1 from unnest(v_ours) n where to_regclass('public.' || n) is not null) then
    raise exception 'ROLLBACK_DRIFT: the result is not the structure the file found';
  end if;
end $$;
commit;
