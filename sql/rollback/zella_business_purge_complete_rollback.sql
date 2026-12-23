-- Zella Voice: undo sql/zella_business_purge_complete.sql exactly: the three functions that delete a business come back from
-- zella_function_archive, then this file's own functions go. No data changes; what was purged meanwhile stays purged.
-- Refuses, changing nothing:
--   ROLLBACK_BLOCKED the purge switch is on: the earlier versions leave data behind, so switch it off first
--   ROLLBACK_DRIFT   a function is not this file's version (someone changed it since)
--   ROLLBACK_ARCHIVE an archived original is missing or doesn't come back exactly
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/business_purge_complete/run.sh.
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
declare f record; arch record; v_n int := 0;
  owned constant jsonb := '{
    "public.zella_business_purge_email_codes()": "f0851aa6073a6b945c6e69a2e324be42",
    "public.zella_business_purge_rules()": "46677cda97297e483988ec6fc3979cca",
    "public.zella_business_purge_unlisted()": "4902a2f8690c31bb78e0e6236444b2ed",
    "public.zella_business_purge_sending()": "9eca4ded833ab65ea0e546f0a2df57f8",
    "public.zella_number_order_deletion_guard()": "48467f5d1ef958855ef4625a17a04a76",
    "public.zella_business_purge_stops(uuid)": "5534af7f929ff97a96494325185fa1e2",
    "public.zella_business_purge_stop(uuid)": "ec3e67ddc98fa6cd64170b67b9545c30",
    "public.zella_business_purge_files(uuid)": "b40d088c6cbf1bf3d40b580612fe1a35",
    "public.zella_business_purge_rows(uuid)": "f0118509d2064ceb056d6fdbf92606c2"
  }';
  replaced constant jsonb := '{
    "public.zella_business_purge_execute(uuid,uuid,text)": ["e224a1fefa197dc7c3b2e7290cc7fb95", "f3271b6986d71af939e0ae0c532e0e07"],
    "public.zella_business_deletion_purge_due()": ["e35b7e44e4d303e48f4662674fa94515", "24ea93376c5257363951dd24ffe27c2d"],
    "public.zella_delete_draft_business(uuid,uuid,text,text)": ["adf46ff14e17b8c53afd18f9985c4969", "115b05eb7105a5f3525e3ae1b894cf00"]
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_DRIFT: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
    if to_regprocedure(f.key) is not null then v_n := v_n + 1; end if;
  end loop;
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is null or not (f.value ? md5(pg_get_functiondef(f.key::regprocedure))) then
      raise exception 'ROLLBACK_DRIFT: % is neither this file''s version nor the one it replaced', f.key;
    end if;
  end loop;
  if v_n = 0 and not exists (select 1 from public.zella_function_archive where migration = 'zella_business_purge_complete') then return; end if;   -- not applied, or already rolled back
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'retention_purge_enabled'), false) then
    raise exception 'ROLLBACK_BLOCKED: retention_purge_enabled is on; the earlier versions leave a deleted business''s data behind';
  end if;
  for f in select key, value from jsonb_each(replaced) loop
    select * into arch from public.zella_function_archive z where z.migration = 'zella_business_purge_complete' and z.signature = f.key;
    if not found or arch.definition_md5 <> f.value ->> 0 then raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing', f.key; end if;
    execute arch.definition;
    if md5(pg_get_functiondef(f.key::regprocedure)) <> f.value ->> 0 then raise exception 'ROLLBACK_ARCHIVE: % did not come back as archived', f.key; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_business_purge_complete';
end $$;
drop trigger if exists zella_number_order_deletion_guard on public.number_orders;
drop trigger if exists zella_number_order_deletion_guard on public.number_order_attempts;
drop function if exists public.zella_number_order_deletion_guard(), public.zella_business_purge_rows(uuid), public.zella_business_purge_files(uuid), public.zella_business_purge_stop(uuid), public.zella_business_purge_stops(uuid),
  public.zella_business_purge_sending(), public.zella_business_purge_unlisted(), public.zella_business_purge_rules(), public.zella_business_purge_email_codes();
commit;
