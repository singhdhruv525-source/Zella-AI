-- Exact rollback of sql/zella_preset_field_privacy.sql: drops the trigger zella_preset_field_privacy on
-- industry_crm_presets, the function zella_preset_field_privacy_trg() and the server-only zella_industry_preset_copy, so production's structure is back exactly.
-- No rows change. After it, the database no longer stops a save that makes a private preset field ordinary: keep
-- owner-provision-business on the version that carries the flags (or roll it back first). Refuses (VERSION_MISMATCH,
-- nothing changes) when the function or the trigger is no longer this file's version. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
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
  if to_regprocedure('public.zella_preset_field_privacy_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_preset_field_privacy_trg()'))) <> '6edeece112925a89a8e3caf678bc3a4b' then
    raise exception 'VERSION_MISMATCH: zella_preset_field_privacy_trg() has changed since zella_preset_field_privacy';
  end if;
  if to_regclass('public.industry_crm_presets') is not null and exists (select 1 from pg_trigger
       where tgrelid = 'public.industry_crm_presets'::regclass and tgname = 'zella_preset_field_privacy'
         and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_preset_field_privacy BEFORE INSERT OR UPDATE OF config ON public.industry_crm_presets FOR EACH ROW EXECUTE FUNCTION zella_preset_field_privacy_trg()') then
    raise exception 'VERSION_MISMATCH: trigger zella_preset_field_privacy has changed since zella_preset_field_privacy';
  end if;
  if to_regprocedure('public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)'))) <> 'c2a71db3c18dc61e3499a3a5b8500b49' then
    raise exception 'VERSION_MISMATCH: zella_industry_preset_copy has changed since zella_preset_field_privacy';
  end if;
end $$;
drop function if exists public.zella_industry_preset_copy(text, text[], jsonb, timestamptz);
drop trigger if exists zella_preset_field_privacy on public.industry_crm_presets;
drop function if exists public.zella_preset_field_privacy_trg();
commit;
