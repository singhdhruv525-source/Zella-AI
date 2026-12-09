-- Undoes sql/zella_industry_data.sql exactly: zella_sensitive_industry comes back from zella_function_archive and the
-- four columns it added are dropped (with their constraints). The function must be exactly that file's version first,
-- otherwise ROLLBACK_DRIFT and nothing changes. Safe to run twice. An industry that had no configuration row got an
-- empty one (all defaults) from the migration; it is kept. Production's 28 industries all had one, so none was added.
-- Run sql/rollback/zella_brain_safety_rules_rollback.sql first if that migration is applied (it reads safety_rules),
-- and deploy the earlier owner-provision-business first (it reads the columns when they exist).
-- The old function is a fixed list of seven sensitive slugs. While any other industry is marked sensitive, the rollback
-- refuses with ROLLBACK_BLOCKED (its staff would read call transcripts again, PRV-3): clear that flag on purpose
-- first, or fix forward. It locks industries first, so a flag saved while it starts is seen, and runs the archived
-- definition only if it is production's (md5 ad2e363e...). Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$
declare d text; extra text; s constant text := 'public.zella_sensitive_industry(uuid)';
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed';
  end if;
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
  select definition into d from public.zella_function_archive where migration = 'zella_industry_data' and signature = s;
  if d is null or md5(d) <> 'ad2e363ec6fa112404cc2710cc7132e4'
     or (select count(*) from public.zella_function_archive where migration = 'zella_industry_data') <> 1 then
    raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version', s;
  end if;
  -- the column drop below needs this lock anyway; taking it now means no classification changes after the check
  lock table public.industries in access exclusive mode;
  select string_agg(slug, ', ' order by slug) into extra from public.industries
   where sensitive and slug not in ('dental', 'healthcare', 'pet-care-veterinary', 'legal', 'financial-services', 'insurance', 'childcare');
  if extra is not null then
    raise exception 'ROLLBACK_BLOCKED: sensitive industries the old slug list would open to staff: %', extra;
  end if;
  execute d;
  alter table public.industries drop column if exists sensitive, drop column if exists booking_model, drop column if exists sensitive_changed_at;
  alter table public.industry_configurations drop column if exists automation_defaults, drop column if exists safety_rules;
  delete from public.zella_function_archive where migration = 'zella_industry_data';
end $$;
commit;
