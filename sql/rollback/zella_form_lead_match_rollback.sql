-- Rollback of sql/zella_form_lead_match.sql: exact. zella_capture_web_lead and zella_meta_capture_lead go back to the
-- definitions that file found (from zella_function_archive); the trigger zella_form_consent_confirm and the functions
-- zella_form_lead_review and zella_form_consent_confirm_trg are dropped. Leads, duplicate reviews, tasks and consents
-- made meanwhile stay: they are the business's records (a lead's pending form consent stays as evidence on it).
-- After it, a form with a phone or email on file writes onto that customer again (the gap that file closed).
-- Refuses (ROLLBACK_DRIFT) if a function or the trigger is neither that file's version nor one it found, or an archived
-- copy isn't what that file found. Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to
-- run twice. Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare r record; cur text; a record;
begin
  for r in select * from (values
      ('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)',
       array['9135680d4ed9bf46b4651320caf7b106'], array['753d43344da217e0002518fc2746604d']),
      ('public.zella_meta_capture_lead(uuid,jsonb,text)',
       array['aaa1ee963b439f35899042b924081109'], array['40363b85ade7156dd69517d96dd77887'])
  ) x(sig, froms, tos)
  loop
    cur := md5(pg_get_functiondef(r.sig::regprocedure));
    if cur = any (r.froms) then continue; end if;
    if not cur = any (r.tos) then raise exception 'ROLLBACK_DRIFT: % is not the version zella_form_lead_match.sql made', r.sig; end if;
    select * into a from public.zella_function_archive where migration = 'zella_form_lead_match' and signature = r.sig;
    if a.definition is null or md5(a.definition) <> a.definition_md5 or a.definition_md5 <> r.froms[array_position(r.tos, cur)] then
      raise exception 'ROLLBACK_DRIFT: the archived % is not the definition zella_form_lead_match.sql found', r.sig;
    end if;
  end loop;
  if (to_regprocedure('public.zella_form_lead_review(uuid,text,text,text,text,text,text,jsonb,jsonb)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_form_lead_review(uuid,text,text,text,text,text,text,jsonb,jsonb)'))) <> 'bd3471b0be56cd044c5b31de17fb0b1d')
     or (to_regprocedure('public.zella_form_consent_confirm_trg()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_form_consent_confirm_trg()'))) <> '45e5feb7f48772f4d18d5494c764b6ac')
     or exists (select 1 from pg_trigger where tgrelid = 'public.duplicate_reviews'::regclass and tgname = 'zella_form_consent_confirm'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_form_consent_confirm AFTER UPDATE OF status ON public.duplicate_reviews FOR EACH ROW EXECUTE FUNCTION zella_form_consent_confirm_trg()') then
    raise exception 'ROLLBACK_DRIFT: zella_form_lead_review or zella_form_consent_confirm is not the version zella_form_lead_match.sql made';
  end if;
  for r in select * from (values
      ('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)'),
      ('public.zella_meta_capture_lead(uuid,jsonb,text)')) x(sig)
  loop
    select * into a from public.zella_function_archive where migration = 'zella_form_lead_match' and signature = r.sig;
    if a.definition is not null and md5(pg_get_functiondef(r.sig::regprocedure)) <> a.definition_md5 then execute a.definition; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_form_lead_match';
end $$;
drop trigger if exists zella_form_consent_confirm on public.duplicate_reviews;
drop function if exists public.zella_form_consent_confirm_trg();
drop function if exists public.zella_form_lead_review(uuid, text, text, text, text, text, text, jsonb, jsonb);
commit;
