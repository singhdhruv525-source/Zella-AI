-- Rollback of sql/zella_provider_budgets.sql: drops the five functions it made. provider_budgets and any provider_budget
-- alerts are kept (DB-4). A function that isn't this file's version is refused (ROLLBACK_DRIFT) and nothing changes.
-- Safe to run twice.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare r record;
begin
  for r in select * from (values
      ('public.zella_provider_budget_set(uuid,text,bigint,text)', '5939f547993ba44716c7acf362eb143e'),
      ('public.zella_provider_budgets(uuid)', 'a0469d41e0f4899b33ba08add35cb367'),
      ('public.zella_provider_month_spend(date)', '9b249a6a169b8f0a3709ed4a665688a8'),
      ('public.zella_provider_budget_check()', 'e3895abd1408e7d99b998eaa9a23bd4e'),
      ('public.zella_provider_cost_history(uuid,integer)', '5111b176d81f00d7ff74932a785ea0b8')) v(sig, want)
  loop
    if to_regprocedure(r.sig) is not null and md5(pg_get_functiondef(r.sig::regprocedure)) <> r.want then
      raise exception 'ROLLBACK_DRIFT: % was changed after sql/zella_provider_budgets.sql', r.sig;
    end if;
  end loop;
end $$;
drop function if exists public.zella_provider_budget_set(uuid, text, bigint, text);
drop function if exists public.zella_provider_budgets(uuid);
drop function if exists public.zella_provider_budget_check();
drop function if exists public.zella_provider_cost_history(uuid, integer);
drop function if exists public.zella_provider_month_spend(date);
commit;
