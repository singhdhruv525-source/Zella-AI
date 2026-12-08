-- Rollback of sql/zella_consent_tie_callbacks.sql: exact. zella_claim_callbacks goes back to the definition that file
-- found (contact window's, from zella_function_archive). After it, a tie on a caller's number is again left to chance
-- when a callback is claimed. Roll this back before sql/zella_contact_window.sql's rollback.
-- zella_evidence_time, zella_merge_marker_time and the merge ledger belong to sql/zella_merge_ledger.sql (shared with
-- #726) and stay; its own rollback, run after this one, removes them.
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless the function and its archived original are exactly that file's
-- (applied) or the function is exactly what it found with no archive row (already rolled back), or production's version
-- (f461b104) with no archive row of this file or of sql/zella_consent_tie_opt_out.sql (never applied, or both rolled
-- back in the documented order: run again, it changes nothing). When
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
  -- production's version with no archive row of this file or of sql/zella_consent_tie_opt_out.sql: never applied here,
  -- or both already rolled back in the documented order (this one, then the tie file's). Run again, nothing to do (DB-2)
  if a.definition is null and cur = 'f461b104451734eb97ab673d9dcce9e0' and not exists (select 1 from public.zella_function_archive t
       where t.migration = 'zella_consent_tie_opt_out' and t.signature = s) then
    return;
  end if;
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
commit;
