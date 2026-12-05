-- Exact rollback of sql/zella_call_attempts_cap.sql (D-103): zella_clean_automation_config comes back from
-- zella_function_archive exactly as production had it (it must be exactly the migration's version first, else
-- ROLLBACK_DRIFT and nothing changes); the triggers zella_callback_attempts_cap and zella_automation_attempts_cap, their
-- functions and
-- zella_call_attempts_ceiling are dropped; callbacks.max_attempts defaults to 3 again. The saved values the migration
-- lowered come back from zella_call_attempts_cap_backup, each only while it still holds the 2 the migration wrote (a
-- value a person changed since is kept and counted in a notice, never overwritten; auto_call comes back on an open
-- callback the migration turned off while it is still open and off), and so do the industries' starting
-- choices; then the backup tables are dropped.
-- The audit rows stay: they record what happened (DB-13). A callback a staff member started a new sequence on (D-192)
-- keeps its attempt count; its 'callback.new_sequence' audit row records the count before. Safe to run twice. Run it
-- with sql/rollback/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; v_kept integer := 0; t text;
begin
  if to_regprocedure('public.zella_call_attempts_ceiling()') is null and to_regclass('public.zella_call_attempts_cap_backup') is null
     and to_regclass('public.zella_call_attempts_cap_industry_backup') is null
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_call_attempts_cap') then
    raise notice 'zella_call_attempts_cap: already rolled back, nothing to do';
    return;
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_call_attempts_ceiling()'))) is distinct from '069f28987fc1c55314e94fbe4bd11b17'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_callback_attempts_cap_trg()'))) is distinct from 'ff6a819686d152ecf60fc3558d36837c'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_automation_attempts_cap_trg()'))) is distinct from '6b25a2f97f545074b425312c29b84c72' then
    raise exception 'ROLLBACK_DRIFT: zella_call_attempts_ceiling or a trigger function of zella_call_attempts_cap has changed since';
  end if;
  for f in select signature, definition from public.zella_function_archive where migration = 'zella_call_attempts_cap' loop
    if md5(pg_get_functiondef(f.signature::regprocedure)) <> '2a33ae7080b0fef9244917116273e819' then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_call_attempts_cap', f.signature;
    end if;
    execute f.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_call_attempts_cap';
  drop trigger if exists zella_callback_attempts_cap on public.callbacks;
  drop function if exists public.zella_callback_attempts_cap_trg();
  drop trigger if exists zella_automation_attempts_cap on public.automations;
  drop function if exists public.zella_automation_attempts_cap_trg();
  drop function if exists public.zella_call_attempts_ceiling();
  alter table public.callbacks alter column max_attempts set default 3;
  if to_regclass('public.zella_call_attempts_cap_backup') is not null then
    update public.automations a set trigger_config = jsonb_set(a.trigger_config, '{max_attempts}', to_jsonb(k.old_max_attempts)), updated_at = now()
      from public.zella_call_attempts_cap_backup k
     where k.kind = 'automation' and k.id = a.id and a.trigger_config -> 'max_attempts' = '2'::jsonb;
    update public.callbacks c set max_attempts = k.old_max_attempts, updated_at = now()
      from public.zella_call_attempts_cap_backup k
     where k.kind = 'callback' and k.id = c.id and c.max_attempts = 2;
    update public.callbacks c set auto_call = k.old_auto_call, updated_at = now()
      from public.zella_call_attempts_cap_backup k
     where k.kind = 'callback_ai_off' and k.id = c.id and not c.auto_call
       and c.status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress');   -- still as the file left it
    select count(*) into v_kept from public.zella_call_attempts_cap_backup k
     where (k.kind = 'automation' and not exists (select 1 from public.automations a where a.id = k.id and a.trigger_config -> 'max_attempts' = to_jsonb(k.old_max_attempts)))
        or (k.kind = 'callback' and not exists (select 1 from public.callbacks c where c.id = k.id and c.max_attempts = k.old_max_attempts))
        or (k.kind = 'callback_ai_off' and not exists (select 1 from public.callbacks c where c.id = k.id and c.auto_call = k.old_auto_call));
    if v_kept > 0 then
      raise notice 'zella_call_attempts_cap rollback: % saved values were changed (or removed) since and were kept as they are', v_kept;
    end if;
    drop table public.zella_call_attempts_cap_backup;
  end if;
  if to_regclass('public.zella_call_attempts_cap_industry_backup') is not null then
    foreach t in array array['missed_call_follow_up', 'new_lead_callback'] loop   -- one key at a time: one row can hold both
      update public.industry_configurations c
         set automation_defaults = jsonb_set(c.automation_defaults, array[t, 'settings', 'max_attempts'], to_jsonb(k.old_max_attempts)), updated_at = now()
        from public.zella_call_attempts_cap_industry_backup k
       where k.source = 'configuration' and k.trigger_type = t and k.industry_id = c.industry_id
         and c.automation_defaults #> array[t, 'settings', 'max_attempts'] = '2'::jsonb;
    end loop;
    update public.industry_automation_defaults d set config = jsonb_set(d.config, '{max_attempts}', to_jsonb(k.old_max_attempts))
      from public.zella_call_attempts_cap_industry_backup k
     where k.source = 'defaults' and k.industry_id = d.industry_id and k.trigger_type = d.trigger_type and d.config -> 'max_attempts' = '2'::jsonb;
    drop table public.zella_call_attempts_cap_industry_backup;
  end if;
end $$;
commit;
