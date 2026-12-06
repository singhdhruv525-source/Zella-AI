-- Rollback of sql/zella_consent_tie_opt_out.sql: exact. zella_can_contact, zella_unsubscribe_email and
-- zella_admin_contact_lookup go back to the definitions that file found (from zella_function_archive). After it, a tie
-- between an opt-in and an opt-out is again left to chance in those lookups (the gap that file closed).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless every function and its archived original are exactly that file's
-- (applied), or every function is exactly what it found with no archive row (already rolled back). Checks the result.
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
  v constant jsonb := '[
    {"sig": "public.zella_can_contact(uuid,uuid,text,text)", "from": "db66f83dd854c97d30c5ee08b6b310db", "to": "2ed90b212ea053bbec9776f2c007df7f"},
    {"sig": "public.zella_unsubscribe_email(text)", "from": "90e424307e1e33acfe9b83c478531325", "to": "2c85c0694e159bd68235a7a902b721d6"},
    {"sig": "public.zella_admin_contact_lookup(uuid,text,text)", "from": "35ca7417017d5cc8cd74761ebe7ad328", "to": "da9871d630419b90c817b0e32d3550cc"}]';
  r jsonb; s text; cur text; a record; n_applied integer := 0; n_original integer := 0;
begin
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig';
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', s; end if;
    cur := md5(pg_get_functiondef(s::regprocedure));
    select * into a from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature = s;
    if cur = r ->> 'from' and a.definition is null then n_original := n_original + 1;
    elsif cur = r ->> 'to' and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = r ->> 'from' then n_applied := n_applied + 1;
    else raise exception 'ROLLBACK_DRIFT: % or its archived original is not what zella_consent_tie_opt_out.sql made or found. Nothing was changed.', s;
    end if;
  end loop;
  if n_original = 3 then return; end if;   -- already rolled back
  if n_applied <> 3 then raise exception 'ROLLBACK_DRIFT: only some of the functions are this file''s version. Nothing was changed.'; end if;
  for r in select * from jsonb_array_elements(v) loop
    execute (select definition from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature = r ->> 'sig');
  end loop;
  delete from public.zella_function_archive where migration = 'zella_consent_tie_opt_out';
  for r in select * from jsonb_array_elements(v) loop
    if md5(pg_get_functiondef((r ->> 'sig')::regprocedure)) <> r ->> 'from' then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', r ->> 'sig';
    end if;
  end loop;
end $$;
commit;
