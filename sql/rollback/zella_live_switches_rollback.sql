-- Rollback of sql/zella_live_switches.sql: puts the five changed functions back exactly as production had them (from
-- zella_function_archive), and removes the guard, the new functions and the switch list. live_switch_requests and every
-- request in it are kept (a rollback never deletes data; it stays server only, and applying the file again uses it).
-- Refuses (ROLLBACK_DRIFT) while a business is in message only (rolling back would put it back to full service without
-- the second person R2 asks for), while a request is waiting, or if any function differs from that file's version.
-- No platform switch changes. The audit trail stays in audit_logs. Safe to run twice.
begin;

do $$
declare
  f record; d text;
  mine constant jsonb := '{
    "public.zella_message_only(uuid)": "176ea134ef1067b01619d89c5ff4decd",
    "public.zella_live_switch_guard()": "9c3b0bb9f2902a9da58bc823f3efe36a",
    "public.zella_live_switch_off(uuid,text,uuid,text,text)": "b54a0308a77b17b6a4d128848d348c3f",
    "public.zella_live_switch_request_on(uuid,text,uuid,text)": "536a0f0171cd55222d3f1f3a7ed35259",
    "public.zella_live_switch_decide(uuid,uuid,boolean,text,text)": "87b150e5300c51cc4b9dae2bd77e1f5d",
    "public.zella_live_switch_cancel(uuid,uuid)": "c1579141a40829511f79f440cc85e2dc",
    "public.zella_live_switches(uuid)": "3c816a7b46f8f6ded74516cff2f16c92"
  }';
  patched constant jsonb := '{
    "public.zella_setup_disabled_tools(uuid)": "df490dd97f8bd4259f861f43e55602ff",
    "public.zella_prepare_sms(uuid,uuid,text,jsonb,text)": "d4d29b8c4ae326b01873024e20180de1",
    "public.zella_prepare_email(uuid,uuid,text,jsonb,text)": "7e84a439c90b9ef1733638854c756d6f",
    "public.zella_claim_callbacks(integer)": "12c40a0c9eaa9b8d5a7438d7495d9f9d",
    "public.zella_claim_followup_calls(integer,text[])": "7fb3dfcf27bb757119632a36cc8a5a4e"
  }';
  v_busy boolean := false;
begin
  if to_regclass('public.business_message_only') is not null then
    execute 'lock table public.business_message_only in share row exclusive mode';
    execute 'select exists (select 1 from public.business_message_only)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a business is in message only; an approver returns it to full service first'; end if;
  end if;
  if to_regclass('public.live_switch_requests') is not null then
    execute 'select exists (select 1 from public.live_switch_requests where status = ''requested'' and expires_at >= now())' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a request to turn a switch on is waiting; decide or cancel it first'; end if;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_live_switches.sql', f.sig;
    end if;
  end loop;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(patched) loop
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.want then
      select a.definition into d from public.zella_function_archive a where a.migration = 'zella_live_switches' and a.signature = f.sig;
      if d is null then raise exception 'ROLLBACK_DRIFT: no archived definition of %', f.sig; end if;
      execute d;
    elsif position('zella_live_switches' in d) > 0 then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_live_switches.sql', f.sig;
    end if;   -- otherwise it is already the original
  end loop;
end $$;

drop trigger if exists zella_live_switch_guard on public.platform_settings;
drop function if exists public.zella_live_switches(uuid);
drop function if exists public.zella_live_switch_cancel(uuid, uuid);
drop function if exists public.zella_live_switch_decide(uuid, uuid, boolean, text, text);
drop function if exists public.zella_live_switch_request_on(uuid, text, uuid, text);
drop function if exists public.zella_live_switch_off(uuid, text, uuid, text, text);
drop function if exists public.zella_live_switch_guard();
drop function if exists public.zella_message_only(uuid);
drop table if exists public.business_message_only;   -- empty (checked above)
drop table if exists public.live_switch_catalog;     -- the list this file wrote; no customer data
delete from public.zella_function_archive where migration = 'zella_live_switches';

commit;
