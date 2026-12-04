-- Undoes sql/zella_preset_privacy_guard.sql exactly: drops the trigger zella_preset_privacy_guard on
-- industry_crm_presets and the function zella_preset_privacy_guard_trg(). No rows change. After it, a preset save can
-- again make a private field public, so roll owner-provision-business back first or keep it on the version that
-- carries the flags. Each must be absent or exactly the migration's version, otherwise ROLLBACK_DRIFT and nothing
-- changes. Safe to run twice. Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$
begin
  if to_regprocedure('public.zella_preset_privacy_guard_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_preset_privacy_guard_trg()'))) <> '0f5542d2c565e60c8b108534ad1d11c0' then
    raise exception 'ROLLBACK_DRIFT: zella_preset_privacy_guard_trg() has changed since the migration';
  end if;
  if to_regclass('public.industry_crm_presets') is not null and exists (select 1 from pg_trigger
       where tgrelid = 'public.industry_crm_presets'::regclass and tgname = 'zella_preset_privacy_guard'
         and md5(pg_get_triggerdef(oid)) <> 'dc1a46bde6a65a0b10a5d07ba7ac0981') then
    raise exception 'ROLLBACK_DRIFT: the zella_preset_privacy_guard trigger has changed since the migration';
  end if;
end $$;
drop trigger if exists zella_preset_privacy_guard on public.industry_crm_presets;
drop function if exists public.zella_preset_privacy_guard_trg();
commit;
