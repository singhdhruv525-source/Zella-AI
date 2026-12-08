-- Rollback of sql/zella_offers_owner_only.sql: puts the five offer functions back exactly as archived (any billing.manage
-- admin may again create, change and apply offers; no one-a-year check). Refuses (ROLLBACK_DRIFT) if a function is
-- neither that file's version nor the original, and changes nothing then. Offers, redemptions and audit rows are never
-- touched (DB-4). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_offer_save(uuid,jsonb)": ["3b74b46c147dec6ca9079fa5980d2211", "fe1fdf2df7673c89e1e40bfaf5b7d2cc"],
    "public.zella_offer_transition(uuid,text,text)": ["87e36efff07d6b1d5118f77034bfc46a", "676bf09845fae5af1155a2abf6af79e8"],
    "public.zella_offer_apply_admin(uuid,uuid,text,text)": ["1544af760ec0cd2735e2b88ab0362405", "3f39c4397f18345b9feaf780b69e5d5a"],
    "public.zella_offer_redeem_core(uuid,uuid,text,text,text)": ["bbdabe8a60a313dee4cbd81b02718791", "d1617bad35a3e0f3a12ab22476b3b851"],
    "public.zella_offer_reason_text(text)": ["4c4a9dd0997c8cfcded277802bbf4905", "961a7b6246f6a9c49252615d3afe9070"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_offers_owner_only.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_offers_owner_only' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_offers_owner_only';
end $$;

commit;
