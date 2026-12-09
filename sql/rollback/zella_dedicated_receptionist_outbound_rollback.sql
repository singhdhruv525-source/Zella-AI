-- Zella Voice: rollback of sql/zella_dedicated_receptionist_outbound.sql. Puts back production's
-- zella_claim_callback_calls (6389cceb) and zella_claim_followup_calls (b5cfa7ee) from zella_function_archive, each only
-- when it is this file's version now and its archived text is exactly the original (ROLLBACK_DRIFT,
-- ROLLBACK_ARCHIVE_MISSING otherwise), and removes zella_call_config(uuid, text) (only when it is this file's version:
-- VERSION_MISMATCH). Every check comes before any restore. Held items keep their later due time and are claimed as
-- before. Turning dedicated_receptionist_live off is the instant way back (every claim is then exactly today's).
-- Read committed only, under the zella_schema_change lock; 3 second lock wait. Safe to run twice.
-- Verify: tests/dedicated_receptionist_outbound/run.sh.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record; d text; a record;
begin
  if to_regprocedure('public.zella_call_config(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_call_config(uuid,text)'))) <> '2806c6fde4873f16c2ce85f1042c22f8' then
    raise exception 'VERSION_MISMATCH: public.zella_call_config(uuid,text) is not sql/zella_dedicated_receptionist_outbound.sql''s version; nothing was rolled back';
  end if;
  for f in select * from (values
      ('public.zella_claim_callback_calls(integer)', '6389cceb9df0407cb59462280ec42762', 'd419da9af81ef16164afbc430f625d48'),
      ('public.zella_claim_followup_calls(integer,text[])', 'b5cfa7ee6972b2509adf7ea56565327d', '9b8bb557461beb30ee463b50401ec3eb')) v(sig, base, mine) loop
    d := md5(pg_get_functiondef(f.sig::regprocedure));
    if d = f.mine then
      select * into a from public.zella_function_archive z where z.migration = 'zella_dedicated_receptionist_outbound' and z.signature = f.sig;
      if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived original; nothing was rolled back', f.sig; end if;
      if a.definition_md5 <> f.base or md5(a.definition) <> f.base then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the original; nothing was rolled back', f.sig;
      end if;
    elsif d <> f.base then
      raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_claim_callback_calls(integer)', 'd419da9af81ef16164afbc430f625d48'),
      ('public.zella_claim_followup_calls(integer,text[])', '9b8bb557461beb30ee463b50401ec3eb')) v(sig, mine) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) = f.mine then
      execute (select z.definition from public.zella_function_archive z where z.migration = 'zella_dedicated_receptionist_outbound' and z.signature = f.sig);
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_dedicated_receptionist_outbound';
end $$;
drop function if exists public.zella_call_config(uuid, text);
commit;
