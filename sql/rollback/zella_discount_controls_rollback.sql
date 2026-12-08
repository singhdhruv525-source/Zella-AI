-- Rollback of sql/zella_discount_controls.sql: puts zella_offers_tick, zella_offer_find_code, zella_offers_list and
-- zella_offer_detail back exactly as archived
-- (claims lapse after 14 days again, payments on or off), drops the offer audit trigger, the code, report, preview and
-- support functions and the two code columns. Refuses (ROLLBACK_WOULD_LOSE_DATA) while a code is turned off, so that
-- record isn't lost (DB-4), and (ROLLBACK_DRIFT) if a changed function is neither version. Audit rows stay. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- offers carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text; v_has boolean := false;
  known constant jsonb := '{
    "public.zella_offers_tick(text)": ["477d173392027c5111f69d1e6dc71373", "b201020bb3cf8ae10964b90e300993dd"],
    "public.zella_offer_find_code(text)": ["711c0fdcb8a49a8ddf48af01697e6fff", "ee776a4e6d7a561d389e3353b6ddb45b"],
    "public.zella_offers_list()": ["46a5ad3933bef3859bc238f0b5368079", "d4fb810a83779d2917b654b5f08da37a"],
    "public.zella_offer_detail(uuid)": ["66c4f126eaee775fe7d80083e0a1c476", "2e9619d6c01fe625b90943baa5a0cde7"]
  }';
  owned constant jsonb := '{
    "public.zella_offer_hold_may_lapse(uuid,timestamp with time zone)": "685ffa0facd1a016b9ad4cc45d04723b",
    "public.zella_offer_terms_audit_trg()": "4dcd901921411cfe47ec5f79e269ce12",
    "public.zella_offer_code_new()": "77c565d880dc1bda639b9496cad4b8b5",
    "public.zella_admin_offer_code_generate(uuid)": "012c948284dcc957f4f8f561d2d0d80d",
    "public.zella_admin_offer_code_switch(uuid,boolean,text)": "7c2d805946b481e9fe9baf3dd30a5f38",
    "public.zella_admin_offer_claims_page(jsonb)": "d18bbd2cd0ec27ab169133c5f75e4121",
    "public.zella_admin_discount_report()": "ce67aae8b3d15d9c173382c8433d7f68",
    "public.zella_admin_plan_change_preview(uuid,text,text)": "0234e2f7e5b239ff39e50cc7af907a57",
    "public.zella_admin_business_billing_view(uuid)": "cf6424c0383f14cebc82956e0ad9addb"
  }';
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'offers' and column_name = 'code_disabled_at') then
    execute 'select exists (select 1 from public.offers where code_disabled_at is not null)' into v_has;
  end if;
  if v_has then raise exception 'ROLLBACK_WOULD_LOSE_DATA: a code is turned off; turn it back on or keep this file'; end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_discount_controls.sql', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_discount_controls.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_discount_controls' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_discount_controls';
end $$;

drop trigger if exists zella_offer_terms_audit on public.offers;
drop function if exists public.zella_offer_terms_audit_trg();
drop function if exists public.zella_admin_business_billing_view(uuid);
drop function if exists public.zella_admin_plan_change_preview(uuid, text, text);
drop function if exists public.zella_admin_discount_report();
drop function if exists public.zella_admin_offer_claims_page(jsonb);
drop function if exists public.zella_admin_offer_code_switch(uuid, boolean, text);
drop function if exists public.zella_admin_offer_code_generate(uuid);
drop function if exists public.zella_offer_code_new();
drop function if exists public.zella_offer_hold_may_lapse(uuid, timestamptz);
alter table public.offers drop column if exists code_disabled_by;
alter table public.offers drop column if exists code_disabled_at;

commit;
