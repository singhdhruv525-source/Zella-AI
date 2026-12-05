-- Undoes sql/zella_shared_number_stop.sql exactly: drops zella_route_inbound_sms_event, zella_shared_number_stop,
-- zella_shared_sms_number, zella_sms_e164 and zella_sms_stop_keyword, and the inbound_sms_routes table when it holds
-- no rows. Roll back the n8n Event Router first (it calls zella_route_inbound_sms_event; docs/admin/DEPLOY_ORDER.md).
-- Refuses:
--   IN_USE: zella_receive_inbound_sms (sql/zella_texting_inbound.sql) still calls the rule; roll that file back first.
--   ROLLBACK_DRIFT: a function is not exactly this file's version.
-- Opt-outs it recorded stay recorded (an opt-out is never undone by a rollback, NN-8); its alerts stay in
-- platform_alerts. When inbound_sms_routes holds rows (events already routed), the table and its rows are kept, so a
-- later apply still runs each event once (AUT-3); nothing else depends on it. Read committed only, schema change lock.
-- Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
begin
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname not in ('zella_route_inbound_sms_event', 'zella_shared_number_stop',
                 'zella_shared_sms_number', 'zella_sms_e164', 'zella_sms_stop_keyword')
               and p.prosrc ~ '(zella_shared_number_stop|zella_sms_stop_keyword|zella_sms_e164|zella_shared_sms_number)\s*\(') then
    raise exception 'IN_USE: another function still calls the shared number STOP rule; roll back sql/zella_texting_inbound.sql first';
  end if;
  for f in select * from (values
      ('public.zella_sms_stop_keyword(text)', '0276cafa78919152e37bccd086becb50'),
      ('public.zella_sms_e164(text)', 'fef9a91ba4db8e2acfdefb966ac3dbba'),
      ('public.zella_shared_sms_number()', '32b4edd2b9b586db9722c364afcf2e71'),
      ('public.zella_shared_number_stop(text,text,text)', '8ae0ce002081119c1c7b5542bd6d7ef8'),
      ('public.zella_route_inbound_sms_event(uuid)', 'cc0ecaaf3a1296da38b363011a47f442')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
end $$;

drop function if exists public.zella_route_inbound_sms_event(uuid);
drop function if exists public.zella_shared_number_stop(text, text, text);
drop function if exists public.zella_shared_sms_number();
drop function if exists public.zella_sms_e164(text);
drop function if exists public.zella_sms_stop_keyword(text);

do $$ begin
  if to_regclass('public.inbound_sms_routes') is not null then
    if not exists (select 1 from public.inbound_sms_routes) then drop table public.inbound_sms_routes; end if;
  end if;
end $$;
commit;
