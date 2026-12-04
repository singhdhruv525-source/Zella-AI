-- Undoes sql/zella_setup_saves.sql: drops the nine setup save functions, the live sync, the three rules and the three
-- helpers. No data is touched: what the saves wrote stays (DB-4). Deploy the previous owner-provision-business first (the
-- one that writes the saves itself), then run this, then sql/rollback/zella_setup_actor_rollback.sql. Refuses
-- (ROLLBACK_DRIFT) if a function isn't exactly the migration's version, changing nothing. Safe to run twice.
begin;

do $$
declare s text; known constant jsonb := '{
  "public.zella_setup_save_authorize(uuid)": "98adef2a844c88a9d3b294312d7f7955",
  "public.zella_setup_save_mark(uuid,text,text)": "6ce34de12a5836927e2a1d9dd9c2360a",
  "public.zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb)": "64f49e922747ecb53cab40b82c5f0937",
  "public.zella_setup_transfer_patch(text,text,text,text,text,text)": "04ec98a1e93a5708b48391ce48ad5476",
  "public.zella_setup_fallback_patch(text,text,text)": "5b7823a0df14c266d629f332b632a488",
  "public.zella_setup_automation_status(text,boolean,text,text,boolean,timestamp with time zone,timestamp with time zone,boolean)": "65c67f532bb7221f9343f9bc6a66ab01",
  "public.zella_setup_live_sync(uuid)": "f8e2be04513879fdccc763f4b2291e59",
  "public.zella_setup_save_business(uuid,uuid,jsonb,uuid,jsonb)": "162976162241982e0547847de1e3f988",
  "public.zella_setup_save_owner(uuid,uuid,jsonb,jsonb)": "8136623f895eeddb37c9869b532f2dbf",
  "public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb)": "e45c1bba3ccbbe1776b94e8d72c39a92",
  "public.zella_setup_save_team(uuid,uuid,jsonb,jsonb)": "b7e3e6d7f60cacf2a0485c1feea3eb77",
  "public.zella_setup_save_receptionist(uuid,uuid,jsonb,jsonb)": "23d5ab43b9928dd7c81412cc4cc12c7f",
  "public.zella_setup_save_integrations(uuid,uuid,jsonb,jsonb)": "ebffe00d08fda3016f3655b5364c0ea4",
  "public.zella_setup_save_spam(uuid,uuid,jsonb,jsonb)": "c0c1c2308b0c30c70ecf7cfe7f64a303",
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
drop function if exists public.zella_setup_save_mark(uuid,text,text);
drop function if exists public.zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb);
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
