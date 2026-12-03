-- Undoes sql/zella_setup_saves.sql: drops the nine setup save functions, the live sync, the three rules and the four
-- helpers. No data is touched: what the saves wrote stays (DB-4). Deploy the previous owner-provision-business first (the
-- one that writes the saves itself), then run this. Refuses (ROLLBACK_DRIFT) if a function isn't exactly the migration's
-- version, changing nothing. Safe to run twice.
begin;

do $$
declare s text; known constant jsonb := '{
  "public.zella_setup_save_authorize()": "329cae941549fd0bd8060c8023280200",
  "public.zella_setup_save_as_server()": "a2c16effc30ee4df65c43a4ce56281f5",
  "public.zella_setup_save_mark(uuid,text,text)": "6ce34de12a5836927e2a1d9dd9c2360a",
  "public.zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb)": "9f23f4fbc26993305135c6bc425a68a5",
  "public.zella_setup_transfer_patch(text,text,text,text,text,text)": "04ec98a1e93a5708b48391ce48ad5476",
  "public.zella_setup_fallback_patch(text,text,text)": "5b7823a0df14c266d629f332b632a488",
  "public.zella_setup_automation_status(text,boolean,text,text,boolean,timestamp with time zone,timestamp with time zone,boolean)": "65c67f532bb7221f9343f9bc6a66ab01",
  "public.zella_setup_live_sync(uuid)": "32e3bb69e2ce38cb5b41aa89333e24c7",
  "public.zella_setup_save_business(uuid,jsonb,uuid,jsonb)": "d0b1012624b6b3f6d249f0b59b154711",
  "public.zella_setup_save_owner(uuid,jsonb,jsonb)": "66c18b530af126d269f321cbbee00ea8",
  "public.zella_setup_save_operations(uuid,jsonb,jsonb)": "4f6d501c1d234401e7800123a8aeccec",
  "public.zella_setup_save_team(uuid,jsonb,jsonb)": "06240085dc0426a225c4d4fa5278142a",
  "public.zella_setup_save_receptionist(uuid,jsonb,jsonb)": "58d82906cb9f859436dd91a0a259f129",
  "public.zella_setup_save_integrations(uuid,jsonb,jsonb)": "614ee06c40d6a5aaf26bb7fa0d4d2bfa",
  "public.zella_setup_save_spam(uuid,jsonb,jsonb)": "f14fd734cb672562bdbd8ac4e9ff8b44",
  "public.zella_setup_save_automations(uuid,jsonb,jsonb)": "f299f8204ae1aab996571d6eafefc1a2",
  "public.zella_setup_save_terminology(uuid,jsonb,jsonb)": "de2ffef734c1e464c76cdb9ff025e954"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_setup_saves.sql made; nothing was changed', s;
    end if;
  end loop;
end $$;

drop function if exists public.zella_setup_save_authorize();
drop function if exists public.zella_setup_save_as_server();
drop function if exists public.zella_setup_save_mark(uuid,text,text);
drop function if exists public.zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb);
drop function if exists public.zella_setup_transfer_patch(text,text,text,text,text,text);
drop function if exists public.zella_setup_fallback_patch(text,text,text);
drop function if exists public.zella_setup_automation_status(text,boolean,text,text,boolean,timestamp with time zone,timestamp with time zone,boolean);
drop function if exists public.zella_setup_live_sync(uuid);
drop function if exists public.zella_setup_save_business(uuid,jsonb,uuid,jsonb);
drop function if exists public.zella_setup_save_owner(uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_operations(uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_team(uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_receptionist(uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_integrations(uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_spam(uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_automations(uuid,jsonb,jsonb);
drop function if exists public.zella_setup_save_terminology(uuid,jsonb,jsonb);

commit;
