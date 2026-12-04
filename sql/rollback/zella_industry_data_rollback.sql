-- Undoes sql/zella_industry_data.sql exactly: zella_sensitive_industry comes back from zella_function_archive and the
-- four columns it added are dropped (with their constraints). The function must be exactly that file's version first,
-- otherwise ROLLBACK_DRIFT and nothing changes. Also refuses to remove any current sensitive classification.
-- Safe to run twice. An industry that had no configuration row got an
-- empty one (all defaults) from the migration; it is kept. Production's 28 industries all had one, so none was added.
-- Run sql/rollback/zella_brain_safety_rules_rollback.sql first if that migration is applied (it reads safety_rules),
-- and deploy the earlier owner-provision-business first (it reads the columns when they exist).
begin;
set transaction isolation level read committed;
do $$
declare archived_definition text; s constant text := 'public.zella_sensitive_industry(uuid)';
begin
  -- Keep classifications stable between the check and the column drop (which needs this lock anyway).
  lock table public.industries in access exclusive mode;
  if to_regclass('public.zella_function_archive') is null
     or not exists (select 1 from public.zella_function_archive where migration = 'zella_industry_data') then
    return;   -- not applied, or already rolled back
  end if;
  if md5(pg_get_functiondef(s::regprocedure)) <> 'be26e6cd036052ebd206de5573fed180' then
    raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
  end if;
  if position('safety_rules' in pg_get_functiondef('public.zella_brain_prompt_base(uuid)'::regprocedure)) > 0 then
    raise exception 'ROLLBACK_DRIFT: zella_brain_prompt_base reads safety_rules; roll back zella_brain_safety_rules.sql first';
  end if;
  select definition into strict archived_definition from public.zella_function_archive where migration = 'zella_industry_data';
  if md5(archived_definition) is distinct from 'ad2e363ec6fa112404cc2710cc7132e4' then
    raise exception 'ROLLBACK_DRIFT: archived % is not the expected legacy classifier', s;
  end if;
  -- The verified legacy classifier only protects these slugs. Even without a current staff opt-in,
  -- losing sensitivity would let a business admin opt in later without the platform owner's decision.
  if exists (select 1 from public.industries where sensitive and
             (slug in ('dental', 'healthcare', 'pet-care-veterinary', 'legal', 'financial-services', 'insurance', 'childcare')) is not true) then
    raise exception 'ROLLBACK_PRIVACY: the legacy classifier cannot preserve all sensitive industry classifications';
  end if;
  execute archived_definition;
  alter table public.industries drop column if exists sensitive, drop column if exists booking_model, drop column if exists sensitive_changed_at;
  alter table public.industry_configurations drop column if exists automation_defaults, drop column if exists safety_rules;
  delete from public.zella_function_archive where migration = 'zella_industry_data';
end $$;
commit;
