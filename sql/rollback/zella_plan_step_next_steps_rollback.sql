-- Rollback of sql/zella_plan_step_next_steps.sql: drops zella_plan_step_next_steps() (a new, read only function; no
-- data was changed). Refuses (ROLLBACK_DRIFT) if the function was changed after that file. Safe to run twice. Read
-- committed, under the zella_schema_change lock. Needs the owner's approval (NN-4); redeploy the previous web app first.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$ begin
  if to_regprocedure('public.zella_plan_step_next_steps()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_step_next_steps()'))) <> '717ecce4b26f3d6dff6d72f22e7afd83' then
    raise exception 'ROLLBACK_DRIFT: zella_plan_step_next_steps() changed after sql/zella_plan_step_next_steps.sql';
  end if;
end $$;
drop function if exists public.zella_plan_step_next_steps();
commit;
