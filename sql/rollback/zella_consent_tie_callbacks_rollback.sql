-- Rollback of sql/zella_consent_tie_callbacks.sql: exact. zella_claim_callbacks goes back to the definition that file
-- found (contact window's, from zella_function_archive). After it, a tie on a caller's number is again left to chance
-- when a callback is claimed. Roll this back before sql/zella_contact_window.sql's rollback.
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless the function and its archived original are exactly that file's
-- (applied) or the function is exactly what it found with no archive row (already rolled back). Checks the result.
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
  v_to constant text := 'ce689d0d569ab7b7a3f57bf45b56ac05';
  cur text; a record;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', s; end if;
  cur := md5(pg_get_functiondef(s::regprocedure));
  select * into a from public.zella_function_archive where migration = 'zella_consent_tie_callbacks' and signature = s;
  if cur = v_from and a.definition is null then return; end if;   -- already rolled back
  if not (cur = v_to and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from) then
    raise exception 'ROLLBACK_DRIFT: % or its archived original is not what zella_consent_tie_callbacks.sql made or found. Nothing was changed.', s;
  end if;
  execute a.definition;
  delete from public.zella_function_archive where migration = 'zella_consent_tie_callbacks';
  if md5(pg_get_functiondef(s::regprocedure)) <> v_from then raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', s; end if;
end $$;
commit;
