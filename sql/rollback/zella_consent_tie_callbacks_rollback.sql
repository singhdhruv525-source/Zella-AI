-- Rollback of sql/zella_consent_tie_callbacks.sql: exact. zella_claim_callbacks goes back to the definition that file
-- found (contact window's, from zella_function_archive). After it, a tie on a caller's number is again left to chance
-- when a callback is claimed. Roll this back before sql/zella_contact_window.sql's rollback.
-- zella_evidence_time (the shared safe reader of a merge time) is dropped only once no function uses it (another of
-- the files that create it still applied keeps it), so this is exact in every order.
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless the function and its archived original are exactly that file's
-- (applied) or the function is exactly what it found with no archive row (already rolled back). When
-- sql/zella_consent_tie_opt_out.sql made the edit (its own archive row), this changes nothing: that file's rollback
-- restores it. Checks the result.
-- Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  s constant text := 'public.zella_claim_callbacks(integer)';
  v_from constant text := 'a02b3cdd66649320c5037a3447eddec9';
  v_to constant text := '31f7d8005535f2fdec7291af6dd30fe1';
  cur text; a record;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', s; end if;
  cur := md5(pg_get_functiondef(s::regprocedure));
  select * into a from public.zella_function_archive where migration = 'zella_consent_tie_callbacks' and signature = s;
  if cur = v_from and a.definition is null then return; end if;   -- already rolled back
  -- the rule was put there by sql/zella_consent_tie_opt_out.sql, not this file: its rollback restores it, nothing here
  if a.definition is null and cur in (v_to, '994dac9122ca3eb7f73106a6595aeadd') and exists (select 1 from public.zella_function_archive t
       where t.migration = 'zella_consent_tie_opt_out' and t.signature = s and md5(t.definition) = t.definition_md5) then
    return;
  end if;
  if not (cur = v_to and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from) then
    raise exception 'ROLLBACK_DRIFT: % or its archived original is not what zella_consent_tie_callbacks.sql made or found. Nothing was changed.', s;
  end if;
  execute a.definition;
  delete from public.zella_function_archive where migration = 'zella_consent_tie_callbacks';
  if md5(pg_get_functiondef(s::regprocedure)) <> v_from then raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', s; end if;
end $$;
-- zella_merge_marker_time (the ledger check of a consent row's merge time; the tie files and #726's form file each
-- create the same one): dropped once no function uses it, before zella_evidence_time, which it uses
do $$ begin
  if to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is null then return; end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)'))) <> 'f4a0da9805b015bd84fa1830e4cd8f78' then
    raise exception 'ROLLBACK_DRIFT: zella_merge_marker_time is not the version these files made. Nothing was changed.';
  end if;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid <> 'public.zella_merge_marker_time(uuid,jsonb)'::regprocedure
                   and p.prosrc like '%zella_merge_marker_time(%') then
    drop function public.zella_merge_marker_time(uuid, jsonb);
  end if;
end $$;
-- zella_evidence_time, the shared safe reader of a time in evidence (sql/zella_consent_tie_opt_out.sql,
-- sql/zella_consent_tie_callbacks.sql and #726's sql/zella_form_lead_match.sql each create the same one): dropped once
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
