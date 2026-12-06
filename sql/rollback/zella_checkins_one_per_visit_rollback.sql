-- Exact rollback of sql/zella_checkins_one_per_visit.sql (D-104): zella_set_message_policy, zella_message_policy_for and
-- zella_message_policy_trg come back from zella_function_archive exactly as production had them (after_visit 'all'
-- accepted again, and the per customer window only), zella_industry_act (its check-in queued with no visit) and zella_decide_draft; the retry trigger is dropped (only when it, its definition and its function are exactly this file's). Each must be exactly the migration's version first, otherwise
-- ROLLBACK_DRIFT and nothing changes. No row is touched (none was rewritten); grants are kept (same signatures).
-- Safe to run twice: once rolled back, it finds nothing to do. Run it with sql/rollback/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare a record;
  -- the retry trigger as this file creates it, and that it is on (tgenabled O)
  want_trigger constant text := 'CREATE TRIGGER zella_checkin_retry BEFORE UPDATE OF status ON public.followup_tasks FOR EACH ROW WHEN (((old.status = ''failed''::text) AND (new.status = ''pending''::text))) EXECUTE FUNCTION zella_checkin_retry_trg()|O';
  mine constant jsonb := jsonb_build_object(
    'public.zella_set_message_policy(uuid,jsonb)', '40f96c7d75ab54dfadfbe4fa12adad40',
    'public.zella_message_policy_for(uuid)', '7d18a3a1bf6afe61bb55a30cf6adcffa',
    'public.zella_message_policy_trg()', 'caa9a0d8645599515d3955600369e130',
    'public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)', 'e820cf619836e772b6e47d0c50a4c88f',
    'public.zella_decide_draft(uuid,boolean,text)', '61d986701c23dd0d24014371202c63f8');
begin
  -- the retry trigger first: it is this file's own, dropped only when it is exactly its version
  if to_regprocedure('public.zella_checkin_retry_trg()') is not null then
    if md5(pg_get_functiondef('public.zella_checkin_retry_trg()'::regprocedure)) <> 'db50b52e5c825d5a7a986c1e0f60b9dd' then
      raise exception 'ROLLBACK_DRIFT: zella_checkin_retry_trg has changed since zella_checkins_one_per_visit';
    end if;
    -- the trigger too (CodeAnt P2 on #285): dropped only when it is exactly this file's, attached once, and switched on
    if exists (select 1 from pg_trigger t where t.tgfoid = 'public.zella_checkin_retry_trg()'::regprocedure and not (t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'))
       or coalesce((select replace(pg_get_triggerdef(t.oid), 'EXECUTE FUNCTION public.', 'EXECUTE FUNCTION ') || '|' || t.tgenabled::text
                      from pg_trigger t where t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'),
                   want_trigger) <> want_trigger then
      raise exception 'ROLLBACK_DRIFT: the zella_checkin_retry trigger has changed since zella_checkins_one_per_visit';
    end if;
  end if;
  if to_regclass('public.zella_function_archive') is null
     or not exists (select 1 from public.zella_function_archive where migration = 'zella_checkins_one_per_visit') then
    raise notice 'zella_checkins_one_per_visit: already rolled back, nothing to do';
    return;
  end if;
  for a in select signature from public.zella_function_archive where migration = 'zella_checkins_one_per_visit' loop
    if md5(pg_get_functiondef(a.signature::regprocedure)) is distinct from mine ->> a.signature then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_checkins_one_per_visit', a.signature;
    end if;
  end loop;
  for a in select definition from public.zella_function_archive where migration = 'zella_checkins_one_per_visit' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_checkins_one_per_visit';
end $$;
drop trigger if exists zella_checkin_retry on public.followup_tasks;
drop function if exists public.zella_checkin_retry_trg();
commit;
