-- Exact rollback of sql/zella_checkins_one_per_visit.sql (D-104): zella_set_message_policy, zella_message_policy_for and
-- zella_message_policy_trg come back from zella_function_archive exactly as the file found them (after_visit 'all'
-- accepted again, and the per customer window only), zella_industry_act (its check-in queued with no visit),
-- zella_decide_draft, zella_record_status_touches_trg (a work order's check-in with no visit) and
-- zella_admin_message_retry_check (production's version or sql/zella_brand_name_full.sql's, whichever this file
-- edited); the retry trigger is dropped (only when it, its definition and its function are exactly this file's,
-- checked whether or not the function is there), then the two helpers (zella_is_visit_checkin,
-- zella_checkin_visit_taken, only when exactly this file's) and the column message_drafts.review_request when this
-- file created it (recorded; one already there is kept). The drafts' review marks are lost with the column. Each function must be production's version already or exactly the
-- migration's, with its archived original paired and whole (stored md5 and text md5 both production's), otherwise
-- ROLLBACK_DRIFT (ROLLBACK_ARCHIVE_MISSING when the archive row is gone) and nothing changes; a missing function is
-- never made again. Only the archive rows of those seven signatures are run and deleted; an archive row under this
-- file's name for any other function is refused (ROLLBACK_DRIFT) and kept. No row is touched (none was rewritten);
-- grants are kept (same signatures). The drafts' review marks go with the column (production's zella_decide_draft never
-- reads them).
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
  rc constant text := 'public.zella_admin_message_retry_check(text,uuid)';
  -- the retry check: each version this file edits (production's, sql/zella_brand_name_full.sql's) and its result
  rc_pairs constant jsonb := jsonb_build_object('3d1d6c387b073960130a38f48c49aa31', '32cfeadf6bb5e98e1ae4cfdd8269a524', '1c96546827e051508638022a1a65234c', 'f3f534eaecb1e36985c93e7376727bd6');
  -- the retry trigger as this file creates it, and that it is on (tgenabled O)
  want_trigger constant text := 'CREATE TRIGGER zella_checkin_retry BEFORE UPDATE OF status ON public.followup_tasks FOR EACH ROW WHEN (((old.status = ''failed''::text) AND (new.status = ''pending''::text))) EXECUTE FUNCTION zella_checkin_retry_trg()|O';
  -- sql/zella_text_unknown.sql's version of the policy trigger (#950), which this file edits too
  c_unknown constant text := '2674d2f58c42e96a38b9cae86f45e92a';
  -- each function: this file's version (mine) and production's, which the archive must hold whole (orig)
  mine constant jsonb := jsonb_build_object(
    'public.zella_set_message_policy(uuid,jsonb)', '40f96c7d75ab54dfadfbe4fa12adad40',
    'public.zella_message_policy_for(uuid)', '7d18a3a1bf6afe61bb55a30cf6adcffa',
    'public.zella_message_policy_trg()', 'f66667ed375a76652fe3862a74743249',
    'public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)', 'f74dc27f2fdfa7d8146e5cac9df31361',
    'public.zella_decide_draft(uuid,boolean,text)', 'fbc5e5cb88180e385d982e66936af8b4',
    'public.zella_record_status_touches_trg()', '35265294d5198af3f620da3d8eda38b9');
  orig constant jsonb := jsonb_build_object(
    'public.zella_set_message_policy(uuid,jsonb)', '22075bca35a4e9856819ecb435b67f4a',
    'public.zella_message_policy_for(uuid)', '02bc16a9b6f66c7f6e7bf8fb88793ddc',
    'public.zella_message_policy_trg()', '9ac287b6881bfee997e0fd97eef428dc',
    'public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)', '3c9078e8cad42cc952a9c94c96868b81',
    'public.zella_decide_draft(uuid,boolean,text)', '7b92fc3ca810755ab48ffe626cbaf2e2',
    'public.zella_record_status_touches_trg()', '2472798d91f5140634ae69388b8a1153');
begin
  -- the retry trigger first: it is this file's own, dropped only when it is exactly its version
  if f is not null and md5(pg_get_functiondef(f)) <> 'bf88bef20726165bdf01856401d3052c' then
    raise exception 'ROLLBACK_DRIFT: zella_checkin_retry_trg has changed since zella_checkins_one_per_visit';
  end if;
  -- the two helpers: dropped below only when exactly this file's
  if (to_regprocedure('public.zella_is_visit_checkin(text,jsonb)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_is_visit_checkin(text,jsonb)'))) <> 'f54d469fc3f541544cbbf7ba253c372c')
     or (to_regprocedure('public.zella_checkin_visit_taken(uuid,uuid,uuid,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_checkin_visit_taken(uuid,uuid,uuid,uuid)'))) <> '9c663a793444509e0030e583488d92e6') then
    raise exception 'ROLLBACK_DRIFT: zella_is_visit_checkin or zella_checkin_visit_taken has changed since zella_checkins_one_per_visit';
  end if;
  -- the retry check: one of the two versions this file edits already (nothing to do for it, and no archive row), or one
  -- of its results with the paired original archived whole; anything else ROLLBACK_DRIFT
  if to_regprocedure(rc) is null then raise exception 'ROLLBACK_DRIFT: % is missing', rc; end if;
  cur := md5(pg_get_functiondef(rc::regprocedure));
  adef := null; amd5 := null;
  if to_regclass('public.zella_function_archive') is not null then
    select definition, definition_md5 into adef, amd5 from public.zella_function_archive
     where migration = 'zella_checkins_one_per_visit' and signature = rc;
  end if;
  if rc_pairs ? cur then
    if adef is not null then raise exception 'ROLLBACK_DRIFT: % is a version this file edits but an archive row is left', rc; end if;
  elsif exists (select 1 from jsonb_each_text(rc_pairs) p where p.value = cur) then
    if adef is null then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived version to put back', rc; end if;
    if md5(adef) is distinct from amd5 or rc_pairs ->> amd5 is distinct from cur then
      raise exception 'ROLLBACK_DRIFT: the archived % is not the version this file edited into the current one', rc;
    end if;
  else
    raise exception 'ROLLBACK_DRIFT: % has changed since zella_checkins_one_per_visit', rc;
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
    if cur = orig ->> a.sig or (a.sig = 'public.zella_message_policy_trg()' and cur = c_unknown) then
      if adef is not null then raise exception 'ROLLBACK_DRIFT: % is production''s version but an archive row is left', a.sig; end if;
    elsif cur = mine ->> a.sig then
      if adef is null then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived version to put back', a.sig; end if;
      if (amd5 is distinct from orig ->> a.sig and not (a.sig = 'public.zella_message_policy_trg()' and amd5 = c_unknown)) or md5(adef) is distinct from amd5 then
        raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version', a.sig;
      end if;
    else
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_checkins_one_per_visit', a.sig;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null then return; end if;
  -- only the seven rows checked above are run and deleted (backend review of #285): a row under this file's name for any
  -- other signature is not this file's, so the rollback refuses (ROLLBACK_DRIFT) and keeps it, and runs nothing
  if exists (select 1 from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'
              and not (signature = any (array(select jsonb_object_keys(mine)) || rc || 'created: column message_drafts.review_request'::text))) then
    raise exception 'ROLLBACK_DRIFT: zella_function_archive has a row under zella_checkins_one_per_visit for a function this rollback does not restore; nothing changed';
  end if;
  for a in select definition from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'
            and signature = any (array(select jsonb_object_keys(mine)) || rc) loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'
   and signature = any (array(select jsonb_object_keys(mine)) || rc);
end $$;
-- DROP TRIGGER takes access exclusive on followup_tasks, which the appointment triggers write for the AI receptionist's
-- bookings: it waits at most 2 seconds, then the rollback stops and changes nothing (AI-12; reviews of #285)
set local lock_timeout = '2s';
drop trigger if exists zella_checkin_retry on public.followup_tasks;
drop function if exists public.zella_checkin_retry_trg();
drop function if exists public.zella_checkin_visit_taken(uuid, uuid, uuid, uuid);
drop function if exists public.zella_is_visit_checkin(text, jsonb);
-- the column, only when this file created it (its record in zella_function_archive; review of bb880ca0): one that was
-- there before is kept. The drafts' review marks go with it (production's zella_decide_draft never reads them). The same
-- 2 second lock wait
do $$ begin
  if to_regclass('public.zella_function_archive') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_checkins_one_per_visit' and signature = 'created: column message_drafts.review_request') then
    alter table public.message_drafts drop column if exists review_request;
    delete from public.zella_function_archive where migration = 'zella_checkins_one_per_visit'
       and signature = 'created: column message_drafts.review_request';
  end if;
end $$;
commit;
