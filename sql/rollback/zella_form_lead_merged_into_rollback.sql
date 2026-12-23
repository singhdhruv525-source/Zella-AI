-- Rollback of sql/zella_form_lead_merged_into.sql: exact. The two lead form functions go back to the definitions that
-- file found (zella_function_archive), so a bad stored merge link can again make a lead form fail.
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless both functions and their originals are exactly that file's, or both
-- are what it found with no archive row (already rolled back, or never applied). Safe to run twice.
-- Read committed only, under the zella_schema_change lock. Run with sql/rollback/run.sh, with the owner's approval.
begin;
set local lock_timeout = '3s';
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  v constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_form_consent_confirm_trg()', 'from', 'f548c944a80e63333b5d63f5079f0b8d', 'to', 'cceed4bb35a2eaf480837ae47790f869'),
    jsonb_build_object('sig', 'public.zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)', 'from', 'c3b1e1507b49b7a25c7a68caab77aee7', 'to', 'e5bf0e9942696a39435b65e6a1363859'));
  e jsonb; s text; cur text; a record; n int := 0;
begin
  for e in select * from jsonb_array_elements(v) loop
    s := e ->> 'sig';
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', s; end if;
    cur := md5(pg_get_functiondef(s::regprocedure));
    select * into a from public.zella_function_archive where migration = 'zella_form_lead_merged_into' and signature = s;
    if cur = e ->> 'from' and a.definition is null then continue; end if;
    if not (cur = e ->> 'to' and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = e ->> 'from') then
      raise exception 'ROLLBACK_DRIFT: % or its archived original is not what zella_form_lead_merged_into.sql made or found. Nothing was changed.', s;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(s::regprocedure)) <> e ->> 'from' then raise exception 'ROLLBACK_DRIFT: % was not restored', s; end if;
    n := n + 1;
  end loop;
  if n not in (0, 2) then raise exception 'ROLLBACK_DRIFT: only one of the two functions was this file''s. Nothing was changed.'; end if;
  delete from public.zella_function_archive where migration = 'zella_form_lead_merged_into';
end $$;
commit;
