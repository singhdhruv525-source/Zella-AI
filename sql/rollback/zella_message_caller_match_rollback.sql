-- Undoes sql/zella_message_caller_match.sql exactly: zella_ai_voice comes back from zella_function_archive (the
-- version the migration replaced) and zella_message_customer is dropped. This reopens the finding: a message is again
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
  v_from constant jsonb := '{"bcddacf1889975780264237bab39b70b": "923639e65151324cdeb431e26367fea1",
                             "45de27c32c97345278605dbf07e92d16": "d1b0fa83bce646e586692ad4d95a442b",
                             "703db07e1c4d1382be2560a00199dd77": "1e2176ba3a7f0d4f1b6fcadeba49e341"}';
  d text; a record;
begin
  if h is not null and md5(pg_get_functiondef(h)) <> 'aab31acfdb13f07f83ac3ada314f8ea3' then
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
  delete from public.zella_function_archive where migration = 'zella_message_caller_match' and signature = s;
  drop function if exists public.zella_message_customer(uuid, text, text, text);
end $$;
commit;
