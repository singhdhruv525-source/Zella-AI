-- Zella Voice: a private field in an industry's record types stays private (CodeRabbit Deep Scan, high, CWE-200,
-- PRs #225 and #250; PRV-2, PRV-3, TEN-9, ARC-2, NN-6).
-- Purpose:
--   The admin's Industries > Industry records editor saves through owner-provision-business (industry_records_save),
--   which rebuilt every field without its "sensitive" flag, and the editor did not send it either. One save made every
--   private field of that industry's preset (industry_crm_presets) ordinary; copying the general set for an industry
--   did the same. Every business set up from that preset afterwards (and a new record type or field reaching an
--   existing business) got the field as ordinary: its values (access codes, member IDs) went into crm_records.data,
--   which staff and viewers read and staff edit. Existing businesses' own fields kept their flags (privacy only goes
--   up, sql/zella_presets_v2.sql). Nothing in the database stopped it.
--   Now the trigger zella_preset_field_privacy (before insert or update of config on industry_crm_presets) refuses with
--   PRIVATE_FIELD_STAYS_PRIVATE (detail "<type key>.<field key>", never a value) when a field marked private in the
--   reference config is still there (same record type key, same field key) without "sensitive": true (boolean). The
--   reference is the row's current config on update and the general set (key 'other') on insert, which is what a new
--   industry preset is copied from. The row lock of the update, and on insert a share lock on the general set's row,
--   make the reference the latest committed config, so a save at the same time can't drop a flag either. Removing a field or a record type is allowed (as today: businesses
--   keep their own copies). Rows already stored are not changed.
--   A first copy of the general set for an industry goes through zella_industry_preset_copy (server only): it locks the
--   general set's row, compares its updated_at with the version the editor loaded, and writes the copy only if they
--   match (GENERAL_CHANGED and nothing written otherwise), so a copy never carries a general set older than the one saved
--   at the same moment (CodeAnt, PR #264).
-- Dependencies: public.industry_crm_presets (production's columns key, match, config, updated_at). Nothing replaced.
-- Who can do what after it: unchanged: only server code writes presets (the edge function with the service key, and
--   migrations), and none of them can make a private preset field ordinary. Browsers still can't write presets.
-- Version guard (DB-3): the table must exist; the functions and the trigger absent or exactly this file's, otherwise
--   VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Verify: tests/preset_field_privacy/run.sh; web/supabase/functions/owner-provision-business/platform_test.ts.
-- Rollback: sql/rollback/zella_preset_field_privacy_rollback.sql (exact). Deploy: this file first, then
--   owner-provision-business and the web app, each with the owner's approval (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
begin
  if to_regclass('public.industry_crm_presets') is null then
    raise exception 'VERSION_MISMATCH: industry_crm_presets is missing';
  end if;
  if to_regprocedure('public.zella_preset_field_privacy_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_preset_field_privacy_trg()'))) <> '6edeece112925a89a8e3caf678bc3a4b' then
    raise exception 'VERSION_MISMATCH: zella_preset_field_privacy_trg() exists and is not this file''s version';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.industry_crm_presets'::regclass and tgname = 'zella_preset_field_privacy'
             and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_preset_field_privacy BEFORE INSERT OR UPDATE OF config ON public.industry_crm_presets FOR EACH ROW EXECUTE FUNCTION zella_preset_field_privacy_trg()') then
    raise exception 'VERSION_MISMATCH: trigger zella_preset_field_privacy is not this file''s version';
  end if;
  if to_regprocedure('public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)'))) <> 'c2a71db3c18dc61e3499a3a5b8500b49' then
    raise exception 'VERSION_MISMATCH: zella_industry_preset_copy exists and is not this file''s version';
  end if;
end $$;

create or replace function public.zella_preset_field_privacy_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
declare ref jsonb; bad text;
begin
  if tg_op = 'UPDATE' then ref := old.config;
  -- a new preset: the general set, locked so a save of it at the same time finishes first and its flags count
  else select p.config into ref from public.industry_crm_presets p where p.key = 'other' and p.key <> new.key for share;
  end if;
  if jsonb_typeof(ref -> 'types') is distinct from 'array' then return new; end if;
  select (rt ->> 'key') || '.' || (rf ->> 'key') into bad
    from jsonb_array_elements(ref -> 'types') rt
    cross join lateral jsonb_array_elements(case when jsonb_typeof(rt -> 'fields') = 'array' then rt -> 'fields' else '[]'::jsonb end) rf
    join lateral jsonb_array_elements(case when jsonb_typeof(new.config -> 'types') = 'array' then new.config -> 'types' else '[]'::jsonb end) nt
      on nt ->> 'key' = rt ->> 'key'
    cross join lateral jsonb_array_elements(case when jsonb_typeof(nt -> 'fields') = 'array' then nt -> 'fields' else '[]'::jsonb end) nf
   where rf -> 'sensitive' = 'true'::jsonb and nf ->> 'key' = rf ->> 'key' and nf -> 'sensitive' is distinct from 'true'::jsonb
   limit 1;
  if bad is not null then raise exception 'PRIVATE_FIELD_STAYS_PRIVATE' using detail = bad; end if;
  return new;
end $$;
revoke all on function public.zella_preset_field_privacy_trg() from public, anon, authenticated, service_role;

drop trigger if exists zella_preset_field_privacy on public.industry_crm_presets;
create trigger zella_preset_field_privacy before insert or update of config on public.industry_crm_presets
  for each row execute function public.zella_preset_field_privacy_trg();

-- A first copy of the general set for an industry, as one step: the general set's row is locked (a save of it at the
-- same time finishes first), its version is compared with the one the editor loaded, and only then is the copy written.
-- GENERAL_CHANGED and nothing written if it moved; the trigger above still checks the private flags on the insert.
-- Server only (owner-provision-business industry_records_save, CodeAnt PR #264).
create or replace function public.zella_industry_preset_copy(p_key text, p_match text[], p_config jsonb, p_general_updated_at timestamptz)
returns text language plpgsql security definer set search_path = '' as $$
declare v_general timestamptz;
begin
  select p.updated_at into v_general from public.industry_crm_presets p where p.key = 'other' for share;
  if v_general is distinct from p_general_updated_at then return 'GENERAL_CHANGED'; end if;
  insert into public.industry_crm_presets (key, match, config, updated_at) values (p_key, p_match, p_config, clock_timestamp());
  return 'ok';
end $$;
revoke all on function public.zella_industry_preset_copy(text, text[], jsonb, timestamptz) from public, anon, authenticated;
grant execute on function public.zella_industry_preset_copy(text, text[], jsonb, timestamptz) to service_role;
commit;
