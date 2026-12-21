-- Zella Voice: undo sql/zella_signup_checklist.sql exactly: drops its functions and its three server only columns of
-- signup_applications. Replaces nothing, so nothing comes back from the archive. Refuses, changing nothing:
--   ROLLBACK_DRIFT   one of this file's functions is not this file's version (someone changed it since)
--   ROLLBACK_IN_USE  self_signup_live is on, or an application has a checklist answer stored in the server only columns
--                    (a person decides what happens to it first)
-- The ID photos stay in business_verification_documents (the admin Verification desk owns them). Read committed only,
-- under the zella_schema_change lock; waits 2 seconds at most for a table lock. Safe to run twice.
-- Verify: tests/signup_checklist/run.sh.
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
declare v_busy boolean;
begin
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'ROLLBACK_IN_USE: self_signup_live is on; switch it off first';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'signup_applications'
              and column_name = 'forward_number_e164') then
    execute 'select exists (select 1 from public.signup_applications where reserved_area_code is not null
               or forward_number_e164 is not null or forward_carrier is not null)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: an application has a phone choice stored; a person decides what happens to it first'; end if;
  end if;
end $$;
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_checklist_gate(text)": "76a3dec751fb1bf0bba5fc362f79922a",
    "public.zella_signup_checklist_items(public.signup_applications)": "e7557dcaa71f93a3d4602a8d434617df",
    "public.zella_signup_checklist_advance(uuid)": "9945690a7df81b3ae6cb3fcc225155e8",
    "public.zella_signup_checklist_status()": "a92478e36a04ed9486c94df98be046ee",
    "public.zella_signup_identity_upload_check(uuid,text)": "c755455cb6d0884bb593d44821ad580e",
    "public.zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer)": "f3c30c4cd2c2beeafcacaabd263c9f85",
    "public.zella_signup_number_reserve(text,jsonb)": "36df7a526a00cdd5078ea96c1431761f",
    "public.zella_signup_notifications_save(jsonb)": "be21b9999fb63ccab7b8289d7b19b9b4",
    "public.zella_signup_test_call_request(text)": "4b77509e6e31037f00180a59a6f33b84",
    "public.zella_signup_submit()": "cf47450590f5f813d3785c5add6db443"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
end $$;
drop function if exists public.zella_signup_submit();
drop function if exists public.zella_signup_test_call_request(text);
drop function if exists public.zella_signup_notifications_save(jsonb);
drop function if exists public.zella_signup_number_reserve(text,jsonb);
drop function if exists public.zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer);
drop function if exists public.zella_signup_identity_upload_check(uuid,text);
drop function if exists public.zella_signup_checklist_status();
drop function if exists public.zella_signup_checklist_advance(uuid);
drop function if exists public.zella_signup_checklist_items(public.signup_applications);
drop function if exists public.zella_signup_checklist_gate(text);
alter table public.signup_applications drop column if exists forward_carrier;
alter table public.signup_applications drop column if exists forward_number_e164;
alter table public.signup_applications drop column if exists reserved_area_code;
commit;
