-- Rollback of sql/zella_consent_tie_opt_out.sql: exact. zella_can_contact, zella_unsubscribe_email and
-- zella_admin_contact_lookup go back to the definitions that file found (from zella_function_archive), and so does
-- zella_claim_callbacks when that file edited it (production's or contact window's version), and
-- zella_consent_latest is dropped (sql/rollback/zella_merge_keeps_opt_out_rollback.sql first: the merge uses it). After it, a tie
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
    {"sig": "public.zella_can_contact(uuid,uuid,text,text)", "from": "db66f83dd854c97d30c5ee08b6b310db", "to": "afa07dc5f588757d45e9e7dfccae6f4b"},
    {"sig": "public.zella_unsubscribe_email(text)", "from": "90e424307e1e33acfe9b83c478531325", "to": "17c458b5ef803eddad2e3a86ef1beef6"},
    {"sig": "public.zella_admin_contact_lookup(uuid,text,text)", "from": "35ca7417017d5cc8cd74761ebe7ad328", "to": "8972e436bb17d21d00b1b42de0b5a810"}]';
  r jsonb; s text; cur text; a record; n_applied integer := 0; n_original integer := 0; ca record;
  cs constant text := 'public.zella_claim_callbacks(integer)';
  cpairs constant jsonb := '[["f461b104451734eb97ab673d9dcce9e0", "22353ecd47ae56d72c264a0293f10a54"], ["a02b3cdd66649320c5037a3447eddec9", "6a24490f5b1f2b7368b6ba2ff66889d6"]]';
  h constant text := 'public.zella_consent_latest(uuid,uuid,text,text,text,text)';
  v_helper constant text := '18951f9b41df320f5759dfa24921cb6b';
begin
  -- the customer merge's edit uses zella_consent_latest: roll that back first
  if to_regprocedure('public.zella_merge_customers(uuid,uuid,uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_merge_customers(uuid,uuid,uuid)'))) = 'cb697a21a71e25f1c168a9783bc45278' then
    raise exception 'ROLLBACK_DRIFT: roll back sql/zella_merge_keeps_opt_out.sql first (it uses zella_consent_latest). Nothing was changed.';
  end if;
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
  -- zella_claim_callbacks: when this file edited it (its archive row), it must still be what this file made from it
  select * into ca from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature = cs;
  if ca.definition is not null and not (md5(ca.definition) = ca.definition_md5 and exists (select 1 from jsonb_array_elements(cpairs) p
       where p ->> 0 = ca.definition_md5 and p ->> 1 = md5(pg_get_functiondef(to_regprocedure(cs))))) then
    raise exception 'ROLLBACK_DRIFT: zella_claim_callbacks or its archived original is not what zella_consent_tie_opt_out.sql made or found. Nothing was changed.';
  end if;
  if n_original = 3 and to_regprocedure(h) is null and ca.definition is null then return; end if;   -- already rolled back
  if n_applied <> 3 or to_regprocedure(h) is null or md5(pg_get_functiondef(to_regprocedure(h))) <> v_helper then raise exception 'ROLLBACK_DRIFT: only some of the functions are this file''s version. Nothing was changed.'; end if;
  for r in select * from jsonb_array_elements(v) loop
    execute (select definition from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature = r ->> 'sig');
  end loop;
  if ca.definition is not null then execute ca.definition; end if;
  delete from public.zella_function_archive where migration = 'zella_consent_tie_opt_out';
  if ca.definition is not null and md5(pg_get_functiondef(to_regprocedure(cs))) <> ca.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: zella_claim_callbacks was not restored to the version the file found';
  end if;
  execute 'drop function ' || h;
  if to_regprocedure(h) is not null then raise exception 'ROLLBACK_DRIFT: zella_consent_latest was not dropped'; end if;
  for r in select * from jsonb_array_elements(v) loop
    if md5(pg_get_functiondef((r ->> 'sig')::regprocedure)) <> r ->> 'from' then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', r ->> 'sig';
    end if;
  end loop;
end $$;
commit;
