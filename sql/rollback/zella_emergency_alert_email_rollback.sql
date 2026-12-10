-- Undoes sql/zella_emergency_alert_email.sql exactly: zella_ai_voice and zella_claim_notification_emails come back from
-- zella_function_archive (the versions this file replaced, same signatures and grants; exact pairs, owner decision D-258), and zella_call_alert_email and
-- zella_emergency_email_facts go. Both functions must be exactly this file's versions first, otherwise ROLLBACK_DRIFT
-- and nothing changes. Notifications that already name their call keep it; emails already in the outbox stay there
-- (records, DB-4). Roll this back before sql/zella_tool_policy_shared.sql's rollback. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare a record; f record;
begin
  if to_regclass('public.zella_function_archive') is null
     or not exists (select 1 from public.zella_function_archive where migration = 'zella_emergency_alert_email') then
    return;   -- not applied, or already rolled back
  end if;
  if (select count(*) from public.zella_function_archive where migration = 'zella_emergency_alert_email') <> 2 then
    raise exception 'ROLLBACK_DRIFT: an archived original is missing';
  end if;
  -- exact pairs [found, this file's result]: the archived copy must be the version the current one was made from
  -- (owner decision D-258: #235's with #678 and #725 too)
  for f in select * from (values ('public.zella_ai_voice(text,uuid,text,jsonb)', array['d1b0fa83bce646e586692ad4d95a442b', '45d405b31af1e3115ab2bbabd7ca8296'],
                                  array['1e2176ba3a7f0d4f1b6fcadeba49e341', '84dc18a8196ec588cd2b9141eda69f60']),
                                 ('public.zella_claim_notification_emails(integer)', array['3c9d72b6d43cb3e4fb44cc90d6c7714f', '6be0e9f364b62a9f1057c588d0cdd566'],
                                  array['664bb90d45239496daa337f69442cb4e', '63175688b3275ae6aeb5fa321e2915f4'])) t(sig, found, mine) loop
    if to_regprocedure(f.sig) is null or array_position(f.mine, md5(pg_get_functiondef(to_regprocedure(f.sig)))) is null
       or not exists (select 1 from public.zella_function_archive x where x.migration = 'zella_emergency_alert_email' and x.signature = f.sig
                        and x.definition_md5 = f.found[array_position(f.mine, md5(pg_get_functiondef(to_regprocedure(f.sig))))] and md5(x.definition) = x.definition_md5) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  for a in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_emergency_alert_email' loop
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(a.signature))) <> a.definition_md5 then
      raise exception 'ROLLBACK_DRIFT: % was not restored exactly', a.signature;
    end if;
  end loop;
  drop function if exists public.zella_call_alert_email(uuid);
  drop function if exists public.zella_emergency_email_facts(uuid, uuid, timestamptz, uuid, uuid);
  delete from public.zella_function_archive where migration = 'zella_emergency_alert_email';
end $$;
commit;
