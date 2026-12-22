-- Zella Voice: undo sql/zella_webhook_secret_missing.sql exactly (audit R2): both functions come back from
-- zella_function_archive as they were. Email webhooks stay refused without their signing secret (that is
-- sql/zella_n8n_webhook_auth.sql); only the alert stops. Alerts already raised are kept (DB-4). Refuses, changing nothing:
--   ROLLBACK_DRIFT   a replaced function is neither this file's version nor the one it replaced
--   ROLLBACK_ARCHIVE an archived definition is missing or did not come back exactly
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/webhook_secret_missing/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare f record; a record; v_n int; v_fn regprocedure;
  replaced constant jsonb := '{
    "public.zella_n8n_resend_auth(text,text,text,text,text,text)": ["ff71ffe29db786bf48bf03e6a7d98e4f", "d0af0363e60e7155c437ec9136d553bb"],
    "public.zella_resend_signature_ok(text,text,text,text)": ["d1016038216087d144d5bf22bbf6c429", "e62e277241fade38c77e7fede783704a"]
  }';
begin
  select count(*) into v_n from public.zella_function_archive where migration = 'zella_webhook_secret_missing';
  for f in select key, value from jsonb_each(replaced) loop
    v_fn := to_regprocedure(f.key);
    if v_fn is not null and not (f.value ? md5(pg_get_functiondef(v_fn))) then
      raise exception 'ROLLBACK_DRIFT: % is neither this file''s version nor the one it replaced (md5 %)', f.key, md5(pg_get_functiondef(v_fn));
    end if;
    -- already back, and nothing left to restore from: a second run
    continue when v_n = 0 and v_fn is not null and md5(pg_get_functiondef(v_fn)) = f.value ->> 0;
    select * into a from public.zella_function_archive z
     where z.migration = 'zella_webhook_secret_missing' and z.signature = f.key and z.definition_md5 = f.value ->> 0;
    if not found then raise exception 'ROLLBACK_ARCHIVE: the archived definition of % is missing', f.key; end if;
    execute a.definition;
    if md5(pg_get_functiondef(f.key::regprocedure)) <> f.value ->> 0 then
      raise exception 'ROLLBACK_ARCHIVE: % did not come back as archived', f.key;
    end if;
  end loop;
end $$;
revoke all on function public.zella_n8n_resend_auth(text,text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.zella_n8n_resend_auth(text,text,text,text,text,text) to service_role;
revoke all on function public.zella_resend_signature_ok(text,text,text,text) from public, anon, authenticated;
grant execute on function public.zella_resend_signature_ok(text,text,text,text) to service_role;
delete from public.zella_function_archive where migration = 'zella_webhook_secret_missing';
commit;
