-- Zella Voice: a private field in an industry's record types stays private (PRV-2, PRV-3; CodeRabbit security fix,
-- PR #225).
--
-- WHY: the admin's Industries > Record types editor saves through owner-provision-business (industry_records_save),
-- which rebuilt every field without its "sensitive" flag. One save made every private field of that industry's
-- preset public (for example a property's access instructions), so businesses set up from it afterwards got the
-- field without its privacy. Nothing in the database stopped it: industry_crm_presets has no trigger and only the
-- server writes it. The rule belongs here (ARC-2, NN-6); the edge function only carries flags and translates.
-- WHAT: trigger zella_preset_privacy_guard (before insert or update of config on industry_crm_presets) refuses with
-- PRIVATE_FIELD_STAYS_PRIVATE (detail: "<type key>.<field key>", never a value) when a field marked sensitive in the
-- reference config is still there (same record type key, same field key) without sensitive: true. The reference is
-- the row's previous config on update, and the general set (key 'other') on insert, which is what a new industry
-- preset starts from. Removing a field or a record type is not refused (businesses keep their own fields, and their
-- privacy only goes up, sql/zella_presets_v2.sql). Rows already stored are not changed.
-- VERSION GUARD (DB-3): industry_crm_presets must exist; the function must be absent or exactly this file's (md5
-- below), the trigger absent or exactly this file's; otherwise VERSION_MISMATCH and nothing changes.
-- SAFE TO RUN TWICE (DB-2): "or replace" with the same bodies.
-- WHO CAN DO WHAT AFTER: unchanged (server only writes presets); nobody can make a private preset field public.
-- VERIFY: select md5(pg_get_functiondef('public.zella_preset_privacy_guard_trg()'::regprocedure));  -- 0f5542d2c565e60c8b108534ad1d11c0
-- TESTS: tests/preset_privacy_guard/run.sh (isolated local test database only),
--        web/supabase/functions/owner-provision-business/platform_test.ts.
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_preset_privacy_guard_rollback.sql drops the trigger and the function,
-- refusing if either changed since. DEPLOY: database first, then owner-provision-business, with the owner's approval.
-- Rules: PRV-2, PRV-3, ARC-2, ARC-7, SEC-5, DB-1 to DB-4, DB-12, QA-3.
begin;

do $$
begin
  if to_regclass('public.industry_crm_presets') is null then
    raise exception 'VERSION_MISMATCH: industry_crm_presets is missing';
  end if;
  if to_regprocedure('public.zella_preset_privacy_guard_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_preset_privacy_guard_trg()'))) <> '0f5542d2c565e60c8b108534ad1d11c0' then
    raise exception 'VERSION_MISMATCH: a different zella_preset_privacy_guard_trg() already exists';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.industry_crm_presets'::regclass and tgname = 'zella_preset_privacy_guard'
             and md5(pg_get_triggerdef(oid)) <> 'dc1a46bde6a65a0b10a5d07ba7ac0981') then
    raise exception 'VERSION_MISMATCH: a different zella_preset_privacy_guard trigger already exists';
  end if;
end $$;

create or replace function public.zella_preset_privacy_guard_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
declare ref jsonb; bad text;
begin
  if tg_op = 'UPDATE' then ref := old.config;
  else select p.config into ref from public.industry_crm_presets p where p.key = 'other' and p.key <> new.key;
  end if;
  if ref is null or jsonb_typeof(ref -> 'types') <> 'array' or jsonb_typeof(new.config -> 'types') <> 'array' then return new; end if;
  select (rt ->> 'key') || '.' || (rf ->> 'key') into bad
    from jsonb_array_elements(ref -> 'types') rt
    cross join lateral jsonb_array_elements(case when jsonb_typeof(rt -> 'fields') = 'array' then rt -> 'fields' else '[]'::jsonb end) rf
    join lateral jsonb_array_elements(new.config -> 'types') nt on nt ->> 'key' = rt ->> 'key'
    cross join lateral jsonb_array_elements(case when jsonb_typeof(nt -> 'fields') = 'array' then nt -> 'fields' else '[]'::jsonb end) nf
   where rf -> 'sensitive' = 'true'::jsonb and nf ->> 'key' = rf ->> 'key' and nf -> 'sensitive' is distinct from 'true'::jsonb
   limit 1;
  if bad is not null then raise exception 'PRIVATE_FIELD_STAYS_PRIVATE' using detail = bad; end if;
  return new;
end $$;
revoke all on function public.zella_preset_privacy_guard_trg() from public, anon, authenticated, service_role;

create or replace trigger zella_preset_privacy_guard before insert or update of config on public.industry_crm_presets
  for each row execute function public.zella_preset_privacy_guard_trg();

commit;
