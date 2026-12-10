-- Undoes sql/zella_setup_saves.sql: drops the nine setup save functions, the live sync, the three rules and the three
-- helpers. No data is touched: what the saves wrote stays (DB-4). Deploy the previous owner-provision-business first (the
-- one that writes the saves itself), then run this, then sql/rollback/zella_setup_actor_rollback.sql. Refuses
-- (ROLLBACK_DRIFT) if a function isn't exactly the migration's version, changing nothing. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; known constant jsonb := '{
  "public.zella_setup_save_authorize(uuid)": "98adef2a844c88a9d3b294312d7f7955",
  "public.zella_setup_spam_write(uuid,jsonb,uuid)": "7e86bab18754dde5373039ffbf2a6a44",
  "public.zella_setup_save_mark(uuid,text,text)": "6ce34de12a5836927e2a1d9dd9c2360a",
  "public.zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb,text)": "cdc3252134929807546440dd50b204e8",
  "public.zella_setup_transfer_patch(text,text,text,text,text,text)": "49f65ae95d4f25aa7ec9a0e357eda10c",
  "public.zella_setup_fallback_patch(text,text,text)": "5b7823a0df14c266d629f332b632a488",
  "public.zella_setup_automation_status(text,boolean,text,text,boolean,timestamp with time zone,timestamp with time zone,boolean)": "65c67f532bb7221f9343f9bc6a66ab01",
  "public.zella_setup_live_sync(uuid)": "c795bc0a87606628bc9f66276c226f8a",
  "public.zella_setup_save_business(uuid,uuid,jsonb,uuid,jsonb)": "ac9bc046f557b87537d2e3126b354e29",
  "public.zella_setup_save_owner(uuid,uuid,jsonb,jsonb)": "ef9ba5645acc3187c2e822596075fca3",
  "public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb)": "e45c1bba3ccbbe1776b94e8d72c39a92",
  "public.zella_setup_save_team(uuid,uuid,jsonb,jsonb)": "a35631a984a4d95995a3470b5c9efa78",
  "public.zella_setup_save_receptionist(uuid,uuid,jsonb,jsonb)": "229ea87210bc4f55d7db7eadd643b18c",
  "public.zella_setup_save_integrations(uuid,uuid,jsonb,jsonb)": "b852610139b04c7654962b3a979e1a28",
  "public.zella_setup_save_spam(uuid,uuid,jsonb,jsonb)": "cc8dd3a2df0019f24b40ad3a6d2eb039",
  "public.zella_setup_save_automations(uuid,uuid,jsonb,jsonb)": "34a812614a62d8b42f375dc23a498ec5",
  "public.zella_setup_save_terminology(uuid,uuid,jsonb,jsonb)": "76c008ab2dadbed361d7530b1f2b1586"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_setup_saves.sql made; nothing was changed', s;
    end if;
  end loop;
end $$;

drop function if exists public.zella_setup_save_authorize(uuid);
drop function if exists public.zella_setup_spam_write(uuid,jsonb,uuid);
drop function if exists public.zella_setup_save_mark(uuid,text,text);
drop function if exists public.zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb,text);
drop function if exists public.zella_setup_transfer_patch(text,text,text,text,text,text);
drop function if exists public.zella_setup_fallback_patch(text,text,text);
drop function if exists public.zella_setup_automation_status(text,boolean,text,text,boolean,timestamp with time zone,timestamp with time zone,boolean);
drop function if exists public.zella_setup_live_sync(uuid);
drop function if exists public.zella_setup_save_business(uuid,uuid,jsonb,uuid,jsonb);
drop function if exists public.zella_setup_save_owner(uuid,uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_team(uuid,uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_receptionist(uuid,uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_integrations(uuid,uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_spam(uuid,uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_automations(uuid,uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_terminology(uuid,uuid,jsonb,jsonb);

commit;
