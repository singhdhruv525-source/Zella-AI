-- Rollback of sql/zella_consent_tie_opt_out.sql: exact. zella_can_contact, zella_unsubscribe_email and
-- zella_admin_contact_lookup go back to the definitions that file found (from zella_function_archive), and so does
-- zella_claim_callbacks when that file edited it (production's or contact window's version), and zella_update_outbound_sms
-- when it did (sql/zella_sms_stop_words.sql's version), and
-- zella_consent_latest is dropped (sql/rollback/zella_merge_keeps_opt_out_rollback.sql first: the merge uses it; refused,
-- ROLLBACK_DRIFT naming them, while any function's source mentions it, whatever its version, or anything depends on it).
-- The source is matched as it is, comments and strings included, case-insensitively as a whole word
-- (\mzella_consent_latest\M): a space before the bracket, a quoted identifier, upper case, a name in a string literal
-- (format() or execute text) and a mention in a comment all count (fail safe; no comment stripping, so no comment
-- marker inside a string can hide a call: both specialists on #728, NN-8). The one exception is an allow-list of
-- functions known to mention it in comments only, each pinned by signature and source md5: today #726's
-- zella_form_consent_confirm_trg as released (so this rollback runs without #726's, NN-10); any other version of it is
-- refused. Dependants the catalog records (a BEGIN ATOMIC function, a view) are refused by name from pg_depend, never
-- left to a raw error; so are those of zella_evidence_uuid, before any change. Known limit: a call built at run time from fragments of the name (dynamic SQL such as
-- 'zella_consent' || '_latest') is not found. After it, a tie
-- between an opt-in and an opt-out is again left to chance in those lookups (the gap that file closed).
-- zella_evidence_time, zella_merge_marker_time and the merge ledger belong to sql/zella_merge_ledger.sql (shared with
-- #726) and stay; its own rollback, run after this one, removes them.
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
    {"sig": "public.zella_unsubscribe_email(text)", "from": "90e424307e1e33acfe9b83c478531325", "to": "5a0f48f280928d329ca5434419f06c5d"},
    {"sig": "public.zella_admin_contact_lookup(uuid,text,text)", "from": "35ca7417017d5cc8cd74761ebe7ad328", "to": "038e18d1c603a35e5b8baa8bf54bfa60"}]';
  r jsonb; s text; cur text; a record; n_applied integer := 0; n_original integer := 0; ca record; ua record;
  us constant text := 'public.zella_update_outbound_sms(uuid,text,text,text)';   -- edited only when sql/zella_sms_stop_words.sql was there
  cs constant text := 'public.zella_claim_callbacks(integer)';
  cpairs constant jsonb := '[["a02b3cdd66649320c5037a3447eddec9", "31f7d8005535f2fdec7291af6dd30fe1"]]';   -- contact window's only (ruling on #728)
  h constant text := 'public.zella_consent_latest(uuid,uuid,text,text,text,text)';
  v_helper constant text := '5791cc918f23bada18dd2f38f277cd4d';
  v_callers text;
  -- functions known to mention zella_consent_latest in comments only, never to call it, each pinned by its signature
  -- and the md5 of its source (prosrc): #726's confirm trigger as released on main (sql/zella_form_lead_match.sql).
  -- Any other version of it, and any other function that mentions the name, is refused below
  v_allow constant jsonb := '[{"sig": "public.zella_form_consent_confirm_trg()", "src_md5": "4c8d64611f13d5965c9b3ecfd8a6bc47"}]';
begin
  -- zella_consent_latest is dropped below: never while any other function still calls it, whatever that function's
  -- version (CodeAnt on #728): read from every function's source text, not from known hashes. The four this rollback
  -- restores are left out here (they are checked again, with everything else, right before the drop)
  select string_agg(c, ', ' order by c) into v_callers from (
    select p.oid::regprocedure::text c
      from pg_catalog.pg_proc p
     where p.prosrc ~* '\mzella_consent_latest\M' and not exists (select 1 from jsonb_array_elements(v_allow) al where to_regprocedure(al ->> 'sig') = p.oid and md5(p.prosrc) = al ->> 'src_md5')
       and p.oid <> coalesce(to_regprocedure(h), 0)
       and p.oid not in (select to_regprocedure(x ->> 'sig') from jsonb_array_elements(v) x where to_regprocedure(x ->> 'sig') is not null)
       and p.oid <> coalesce(to_regprocedure(cs), 0)
    union
    select pg_catalog.pg_describe_object(d.classid, d.objid, d.objsubid)
      from pg_catalog.pg_depend d
     where d.refclassid = 'pg_catalog.pg_proc'::regclass and d.refobjid = coalesce(to_regprocedure(h), 0) and d.deptype in ('n', 'a')) x;
  if v_callers is not null then
    raise exception 'ROLLBACK_DRIFT: these still mention or depend on zella_consent_latest: %. Roll them back first (sql/zella_merge_keeps_opt_out.sql''s rollback for the merge; roll back sql/zella_merge_keeps_opt_out.sql first). Nothing was changed.', v_callers;
  end if;
  -- zella_evidence_uuid is dropped in the next block: anything the catalog records as depending on it (a view, through
  -- its pg_rewrite rule, or a BEGIN ATOMIC function, neither of which names it in pg_proc.prosrc) would make that drop
  -- fail, so it is refused here, by name, before any change (CodeAnt on #728, thread 4841320238)
  select string_agg(c, ', ' order by c) into v_callers from (
    select coalesce((select pg_catalog.pg_describe_object('pg_catalog.pg_class'::regclass, rw.ev_class, 0) from pg_catalog.pg_rewrite rw
                      where d.classid = 'pg_catalog.pg_rewrite'::regclass and rw.oid = d.objid),
                    pg_catalog.pg_describe_object(d.classid, d.objid, d.objsubid)) c
      from pg_catalog.pg_depend d
     where d.refclassid = 'pg_catalog.pg_proc'::regclass and d.refobjid = to_regprocedure('public.zella_evidence_uuid(jsonb,text)')
       and d.deptype in ('n', 'a')) x;
  if v_callers is not null then
    raise exception 'ROLLBACK_DRIFT: these depend on zella_evidence_uuid: %. Remove them first. Nothing was changed.', v_callers;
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
  -- zella_update_outbound_sms, the same way
  select * into ua from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature = us;
  if ua.definition is not null and not (md5(ua.definition) = ua.definition_md5 and ua.definition_md5 = '64f9c7230632fd1f46b9f5dab4e0eb2b'
       and md5(pg_get_functiondef(to_regprocedure(us))) = '450d8f8b4e89b19f12a9ef0e33649627') then
    raise exception 'ROLLBACK_DRIFT: zella_update_outbound_sms or its archived original is not what zella_consent_tie_opt_out.sql made or found. Nothing was changed.';
  end if;
  if n_original = 3 and to_regprocedure(h) is null and ca.definition is null and ua.definition is null then return; end if;   -- already rolled back
  if n_applied <> 3 or to_regprocedure(h) is null or md5(pg_get_functiondef(to_regprocedure(h))) <> v_helper then raise exception 'ROLLBACK_DRIFT: only some of the functions are this file''s version. Nothing was changed.'; end if;
  for r in select * from jsonb_array_elements(v) loop
    execute (select definition from public.zella_function_archive where migration = 'zella_consent_tie_opt_out' and signature = r ->> 'sig');
  end loop;
  if ca.definition is not null then execute ca.definition; end if;
  if ua.definition is not null then execute ua.definition; end if;
  delete from public.zella_function_archive where migration = 'zella_consent_tie_opt_out';
  if ca.definition is not null and md5(pg_get_functiondef(to_regprocedure(cs))) <> ca.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: zella_claim_callbacks was not restored to the version the file found';
  end if;
  if ua.definition is not null and md5(pg_get_functiondef(to_regprocedure(us))) <> ua.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: zella_update_outbound_sms was not restored to the version the file found';
  end if;
  select string_agg(c, ', ' order by c) into v_callers from (
    select p.oid::regprocedure::text c from pg_catalog.pg_proc p where p.prosrc ~* '\mzella_consent_latest\M' and not exists (select 1 from jsonb_array_elements(v_allow) al where to_regprocedure(al ->> 'sig') = p.oid and md5(p.prosrc) = al ->> 'src_md5') and p.oid <> to_regprocedure(h)
    union
    select pg_catalog.pg_describe_object(d.classid, d.objid, d.objsubid) from pg_catalog.pg_depend d
     where d.refclassid = 'pg_catalog.pg_proc'::regclass and d.refobjid = to_regprocedure(h) and d.deptype in ('n', 'a')) x;
  if v_callers is not null then
    raise exception 'ROLLBACK_DRIFT: these still mention or depend on zella_consent_latest after the restore: %. Nothing was changed.', v_callers;
  end if;
  execute 'drop function ' || h;
  if to_regprocedure(h) is not null then raise exception 'ROLLBACK_DRIFT: zella_consent_latest was not dropped'; end if;
  for r in select * from jsonb_array_elements(v) loop
    if md5(pg_get_functiondef((r ->> 'sig')::regprocedure)) <> r ->> 'from' then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', r ->> 'sig';
    end if;
  end loop;
end $$;
-- zella_evidence_uuid (the safe reader of customers.metadata's merged_into; only that file creates it): dropped once no
-- function uses it (sql/zella_merge_keeps_opt_out.sql's rollback comes first). A dependant the catalog records (a view,
-- a BEGIN ATOMIC function) was refused in the block above, before any change; checked again right before the drop
do $$ begin
  if to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is null then return; end if;
  if exists (select 1 from pg_catalog.pg_depend d where d.refclassid = 'pg_catalog.pg_proc'::regclass
               and d.refobjid = 'public.zella_evidence_uuid(jsonb,text)'::regprocedure and d.deptype in ('n', 'a')) then
    raise exception 'ROLLBACK_DRIFT: something depends on zella_evidence_uuid. Nothing was changed.';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_uuid(jsonb,text)'))) <> '89a958a990a398060903a33883097f1d' then
    raise exception 'ROLLBACK_DRIFT: zella_evidence_uuid is not the version that file made. Nothing was changed.';
  end if;
  if not exists (select 1 from pg_catalog.pg_proc p where p.oid <> 'public.zella_evidence_uuid(jsonb,text)'::regprocedure
                   and p.prosrc ~* '\mzella_evidence_uuid\M') then   -- any case, any spacing (CodeAnt on #728)
    drop function public.zella_evidence_uuid(jsonb, text);
  end if;
end $$;
commit;
