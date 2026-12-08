-- Exact rollback of sql/zella_checkins_one_per_visit.sql (D-104): zella_set_message_policy, zella_message_policy_for and
-- zella_message_policy_trg come back from zella_function_archive exactly as production had them (after_visit 'all'
-- accepted again, and the per customer window only), zella_industry_act (its check-in queued with no visit) and zella_decide_draft; the retry trigger is dropped (only when it, its definition and its function are exactly this file's,
-- checked whether or not the function is there). Each function must be production's version already or exactly the
-- migration's, with its archived original paired and whole (stored md5 and text md5 both production's), otherwise
-- ROLLBACK_DRIFT (ROLLBACK_ARCHIVE_MISSING when the archive row is gone) and nothing changes; a missing function is
-- never made again. Only the archive rows of those five signatures are run and deleted; an archive row under this
-- file's name for any other function is refused (ROLLBACK_DRIFT) and kept. No row is touched (none was rewritten);
-- grants are kept (same signatures).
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
declare a record; f regprocedure := to_regprocedure('public.zella_checkin_retry_trg()'); cur text; adef text; amd5 text;
  -- the retry trigger as this file creates it, and that it is on (tgenabled O)
  want_trigger constant text := 'CREATE TRIGGER zella_checkin_retry BEFORE UPDATE OF status ON public.followup_tasks FOR EACH ROW WHEN (((old.status = ''failed''::text) AND (new.status = ''pending''::text))) EXECUTE FUNCTION zella_checkin_retry_trg()|O';
  -- each function: this file's version (mine) and production's, which the archive must hold whole (orig)
  mine constant jsonb := jsonb_build_object(
    'public.zella_set_message_policy(uuid,jsonb)', '40f96c7d75ab54dfadfbe4fa12adad40',
    'public.zella_message_policy_for(uuid)', '7d18a3a1bf6afe61bb55a30cf6adcffa',
    'public.zella_message_policy_trg()', 'caa9a0d8645599515d3955600369e130',
    'public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)', 'e820cf619836e772b6e47d0c50a4c88f',
    'public.zella_decide_draft(uuid,boolean,text)', '1d91a90d2f7c4db94c314b42ddc4fe90');
  orig constant jsonb := jsonb_build_object(
    'public.zella_set_message_policy(uuid,jsonb)', '22075bca35a4e9856819ecb435b67f4a',
    'public.zella_message_policy_for(uuid)', '02bc16a9b6f66c7f6e7bf8fb88793ddc',
    'public.zella_message_policy_trg()', '9ac287b6881bfee997e0fd97eef428dc',
    'public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)', '3c9078e8cad42cc952a9c94c96868b81',
    'public.zella_decide_draft(uuid,boolean,text)', '7b92fc3ca810755ab48ffe626cbaf2e2');
begin
  -- the retry trigger first: it is this file's own, dropped only when it is exactly its version
  if f is not null and md5(pg_get_functiondef(f)) <> 'db50b52e5c825d5a7a986c1e0f60b9dd' then
    raise exception 'ROLLBACK_DRIFT: zella_checkin_retry_trg has changed since zella_checkins_one_per_visit';
  end if;
  -- the trigger too (CodeAnt P2 on #285), checked whether or not the function is there: a trigger of that name on
  -- followup_tasks is dropped only when it is exactly this file's and switched on, and the function is attached
  -- nowhere else
  if coalesce((select replace(pg_get_triggerdef(t.oid), 'EXECUTE FUNCTION public.', 'EXECUTE FUNCTION ') || '|' || t.tgenabled::text
                 from pg_trigger t where t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'),
              want_trigger) <> want_trigger
     or (f is not null and exists (select 1 from pg_trigger t where t.tgfoid = f and not (t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'))) then
    raise exception 'ROLLBACK_DRIFT: the zella_checkin_retry trigger has changed since zella_checkins_one_per_visit';
  end if;
  -- every function is checked before any is changed: production's version already (nothing to do for it), or this
  -- file's with its archived original paired and whole (stored md5 and text md5 both production's). This file's
  -- version with no archive row: ROLLBACK_ARCHIVE_MISSING; anything else: ROLLBACK_DRIFT. A missing function is
  -- ROLLBACK_DRIFT and is never made again.
  for a in select key as sig from jsonb_each_text(mine) loop
    if to_regprocedure(a.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', a.sig; end if;
    cur := md5(pg_get_functiondef(a.sig::regprocedure));
    adef := null; amd5 := null;
    if to_regclass('public.zella_function_archive') is not null then
      select definition, definition_md5 into adef, amd5 from public.zella_function_archive
       where migration = 'zella_checkins_one_per_visit' and signature = a.sig;
    end if;
    if cur = orig ->> a.sig then
      if adef is not null then raise exception 'ROLLBACK_DRIFT: % is production''s version but an archive row is left', a.sig; end if;
    elsif cur = mine ->> a.sig then
      if adef is null then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived version to put back', a.sig; end if;
      if amd5 is distinct from orig ->> a.sig or md5(adef) <> orig ->> a.sig then
        raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version', a.sig;
      end if;
    else
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_checkins_one_per_visit', a.sig;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null then return; end if;
  -- only the five rows checked above are run and deleted (backend review of #285): a row under this file's name for any
  -- other signature is not this file's, so the rollback refuses (ROLLBACK_DRIFT) and keeps it, and runs nothing
  if exists (select 1 from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'
              and not (signature = any (array(select jsonb_object_keys(mine))))) then
    raise exception 'ROLLBACK_DRIFT: zella_function_archive has a row under zella_checkins_one_per_visit for a function this rollback does not restore; nothing changed';
  end if;
  for a in select definition from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'
            and signature = any (array(select jsonb_object_keys(mine))) loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'
   and signature = any (array(select jsonb_object_keys(mine)));
end $$;
-- DROP TRIGGER takes access exclusive on followup_tasks, which the appointment triggers write for the AI receptionist's
-- bookings: it waits at most 2 seconds, then the rollback stops and changes nothing (AI-12; reviews of #285)
set local lock_timeout = '2s';
drop trigger if exists zella_checkin_retry on public.followup_tasks;
drop function if exists public.zella_checkin_retry_trg();
commit;
