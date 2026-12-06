-- Undoes sql/zella_message_caller_match.sql exactly: zella_ai_voice and zella_resolve_duplicate come back from
-- zella_function_archive (the versions the migration replaced) and zella_message_customer is dropped. This reopens the finding: a message is again
-- linked to whichever customer has the number the caller gave. Leads and duplicate reviews it created stay (they are
-- the business's records; staff resolve them). Refuses (ROLLBACK_DRIFT, nothing changes) when zella_ai_voice is not
-- one of the migration's edits, the archived definition isn't the one it replaced, or the new function changed.
-- Safe to run twice. Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  s constant text := 'public.zella_ai_voice(text,uuid,text,jsonb)';
  h regprocedure := to_regprocedure('public.zella_message_customer(uuid,text,text,text)');
  -- this file's edit of each accepted version, and the version it came from
  v_from constant jsonb := '{"b483c5de058694ea02ed2e16500b3793": "923639e65151324cdeb431e26367fea1",
                             "490086aa29484bef35c2455d21a1b57e": "d1b0fa83bce646e586692ad4d95a442b",
                             "20c2411d9d391b821fa8c43af599ff04": "1e2176ba3a7f0d4f1b6fcadeba49e341"}';
  r constant text := 'public.zella_resolve_duplicate(uuid,text)';
  d text; a record; b record;
begin
  -- zella_resolve_duplicate first: back to the archived version when it is still exactly this file's edit
  if to_regclass('public.zella_function_archive') is not null then
    select * into b from public.zella_function_archive where migration = 'zella_message_caller_match' and signature = r;
    if found then
      if md5(pg_get_functiondef(r::regprocedure)) <> '6be500f675510f1e0e6138dd12a614da' or md5(b.definition) <> b.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: % is not the migration''s edit of the archived version', r;
      end if;
    end if;
  end if;
  if h is not null and md5(pg_get_functiondef(h)) <> '448ddd78c5c5a351e389d27a82aa455f' then
    raise exception 'ROLLBACK_DRIFT: zella_message_customer is not the migration''s version';
  end if;
  d := pg_get_functiondef(s::regprocedure);
  if to_regclass('public.zella_function_archive') is null then
    if h is null then return; end if;   -- nothing of the migration is left
    raise exception 'ROLLBACK_DRIFT: zella_function_archive is missing';
  end if;
  select * into a from public.zella_function_archive where migration = 'zella_message_caller_match' and signature = s;
  if not found then
    if h is null and not (v_from ? md5(d)) then return; end if;   -- already rolled back
    raise exception 'ROLLBACK_DRIFT: the archived definition of % is missing', s;
  end if;
  if (v_from ->> md5(d)) is distinct from a.definition_md5 or md5(a.definition) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: % is not the migration''s edit of the archived version', s;
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(s::regprocedure)) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: % did not come back exactly', s;
  end if;
  if b.definition is not null then
    execute b.definition;
    if md5(pg_get_functiondef(r::regprocedure)) <> b.definition_md5 then
      raise exception 'ROLLBACK_DRIFT: % did not come back exactly', r;
    end if;
    delete from public.zella_function_archive where migration = 'zella_message_caller_match' and signature = r;
  end if;
  delete from public.zella_function_archive where migration = 'zella_message_caller_match' and signature = s;
  drop function if exists public.zella_message_customer(uuid, text, text, text);
end $$;
commit;
