-- Zella Voice: undo sql/zella_fallback_number_required.sql exactly (D-131, D-273): drops the five
-- zella_fallback_number_guard triggers (business_invitations, businesses, business_phone_numbers, ai_agent_configs,
-- ai_agents), the zella_deletion_freeze_mark trigger and the four functions, puts zella_business_deletion_cancel back
-- as production's, and drops business_deletion_requests.froze_suspended_at (the freeze's marker the file added; the
-- freeze is then known again by froze_business and its note, as before). No other row is changed. A function
-- that isn't this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only,
-- under the zella_schema_change lock. Verify: tests/fallback_number_required/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_fallback_number(uuid,text)": "2a6a5a660dde0e3347a6be53efd3ce16",
    "public.zella_fallback_number_guard()": "b4b7d2661ee45d0aa7f9adc4793f3ea2",
    "public.zella_owner_invitation_give_back(uuid,timestamptz,timestamptz)": "5ef531c015fbe104674062ed1e430f1d",
    "public.zella_deletion_freeze_mark()": "29e76000605aace39df40a44e1a004e3"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_fallback_number_required.sql installed', f.sig;
    end if;
  end loop;
end $$;
-- the five triggers: absent, or exactly this file's (CodeAnt on #681): a trigger of the same name that was changed
-- since (another event set or function, or disabled, replica only or always) is never dropped silently
do $$
declare t record;
  trg constant jsonb := '{
    "business_invitations": "321f413387152192cd748d2f9d229d23",
    "businesses": "512d54e54907b5e2a1033efa320f5e3d",
    "business_phone_numbers": "2ab1ea446c19aa7d9df81b426502ee67",
    "ai_agents": "255b4be89e7cf83f50ad24e3a40b3eb8",
    "ai_agent_configs": "6a670d1dc02700c4da30cfce0d61629e"
  }';
begin
  for t in select key as tbl, value #>> '{}' as want from jsonb_each(trg) loop
    if exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.' || t.tbl) and g.tgname = 'zella_fallback_number_guard'
                 and (md5(pg_get_triggerdef(g.oid)) <> t.want or g.tgenabled <> 'O')) then
      -- tgenabled too: pg_get_triggerdef doesn't show a trigger disabled, replica only or always (CodeAnt round 3)
      raise exception 'ROLLBACK_DRIFT: the zella_fallback_number_guard trigger on public.% is not the one sql/zella_fallback_number_required.sql made', t.tbl;
    end if;
  end loop;
  if exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.business_deletion_requests') and g.tgname = 'zella_deletion_freeze_mark'
               and (md5(pg_get_triggerdef(g.oid)) <> '570dfbd1409ad09e74f79227fc85a354' or g.tgenabled <> 'O')) then
    raise exception 'ROLLBACK_DRIFT: the zella_deletion_freeze_mark trigger is not the one sql/zella_fallback_number_required.sql made';
  end if;
end $$;
-- AI-12: these tables are read on the call path; wait at most 2 seconds for each lock, then stop with nothing changed
set local lock_timeout = '2s';
drop trigger if exists zella_fallback_number_guard on public.business_invitations;
drop trigger if exists zella_fallback_number_guard on public.businesses;
drop trigger if exists zella_fallback_number_guard on public.business_phone_numbers;
drop trigger if exists zella_fallback_number_guard on public.ai_agent_configs;
drop trigger if exists zella_fallback_number_guard on public.ai_agents;
drop function if exists public.zella_owner_invitation_give_back(uuid, timestamptz, timestamptz);
drop function if exists public.zella_fallback_number_guard();
drop function if exists public.zella_fallback_number(uuid, text);
-- zella_business_deletion_cancel back to production's version exactly (f3e11179817eb9477d4dabcee45c3344)
do $zdo$
declare v text;
begin
  if to_regprocedure('public.zella_business_deletion_cancel(uuid)') is null then return; end if;
  v := md5(pg_get_functiondef('public.zella_business_deletion_cancel(uuid)'::regprocedure));
  if v = 'f3e11179817eb9477d4dabcee45c3344' then return; end if;
  if v <> 'fc7ae93611f6542d32e6e16162c25062' then raise exception 'ROLLBACK_DRIFT: zella_business_deletion_cancel changed since (%)', v; end if;
  execute $fn$
CREATE OR REPLACE FUNCTION public.zella_business_deletion_cancel(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.business_deletion_requests;
begin
  if auth.uid() is null or not (public.zella_has_role(p_business_id, array['owner']) or public.zella_admin_can('businesses.manage')) then raise exception 'NOT_ALLOWED'; end if;
  update public.business_deletion_requests set status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
   where business_id = p_business_id and status in ('requested', 'confirmed', 'blocked') returning * into r;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- lift only the freeze this flow put on (an admin's own suspension stays)
  if r.froze_business then
    update public.businesses set suspended_at = null, suspension_reason = null, updated_at = now()
     where id = p_business_id and suspension_reason = public.zella_business_deletion_freeze_note();
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id) values (p_business_id, auth.uid(), 'business.deletion_cancelled', 'business_deletion_request', r.id);
  perform public.zella_resolve_platform_alerts('business_deletion_requested', p_business_id, null, 'Cancelled');
  return jsonb_build_object('id', r.id, 'status', r.status);
end $function$
$fn$;
  if md5(pg_get_functiondef('public.zella_business_deletion_cancel(uuid)'::regprocedure)) <> 'f3e11179817eb9477d4dabcee45c3344' then
    raise exception 'ROLLBACK_DRIFT: the restored zella_business_deletion_cancel is not production''s version';
  end if;
end $zdo$;
-- the freeze's marker last, once nothing reads it
drop trigger if exists zella_deletion_freeze_mark on public.business_deletion_requests;
drop function if exists public.zella_deletion_freeze_mark();
alter table public.business_deletion_requests drop column if exists froze_suspended_at;

commit;
