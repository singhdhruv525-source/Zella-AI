-- Undoes sql/zella_emergency_alert_email.sql exactly: zella_ai_voice and zella_claim_notification_emails come back from
-- zella_function_archive (the versions this file replaced, same signatures and grants), and zella_call_alert_email and
-- zella_emergency_email_facts go. Both functions must be exactly this file's versions first, otherwise ROLLBACK_DRIFT
-- and nothing changes. Notifications that already name their call keep it; emails already in the outbox stay there
-- (records, DB-4). Roll this back before sql/zella_tool_policy_shared.sql's rollback. Safe to run twice.
begin;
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
  for f in select * from (values ('public.zella_ai_voice(text,uuid,text,jsonb)', array['7d94ac58257ed4805e64d5e278faaeff']),
                                 ('public.zella_claim_notification_emails(integer)', array['664bb90d45239496daa337f69442cb4e', '63175688b3275ae6aeb5fa321e2915f4'])) t(sig, mine) loop
    if to_regprocedure(f.sig) is null or not md5(pg_get_functiondef(to_regprocedure(f.sig))) = any (f.mine) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  for a in select definition from public.zella_function_archive where migration = 'zella_emergency_alert_email' loop
    execute a.definition;
  end loop;
  drop function if exists public.zella_call_alert_email(uuid);
  drop function if exists public.zella_emergency_email_facts(uuid, uuid, timestamptz, uuid, uuid);
  delete from public.zella_function_archive where migration = 'zella_emergency_alert_email';
end $$;
commit;
