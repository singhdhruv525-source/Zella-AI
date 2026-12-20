-- Zella Voice: the web CRM by plan, decided by the database (owner, 15 Dec 2026: "yes as recommended", option 3 of the
-- web CRM gate; REQ-MOB-01a, D-77, D-278, D-307).
-- PURPOSE
--   One server decision, zella_web_crm(business), says whether a business's plan includes the web CRM. Nova, Apex and
--   Custom do; Core is app only. The web CRM asks it when it opens and refuses with WEB_CRM_NOT_IN_PLAN; setup
--   (web/src/onboarding/FinishScreens.jsx) asks it to send a Core owner to the Zella Voice app.
-- WHAT IT ENFORCES, HONESTLY (UX-3, NN-6; never claim what isn't true)
--   Decided by the server, refused by the web client, not yet enforced on the server; full enforcement comes with the
--   app (option 2: the app proves it is the app, App Attest and Play Integrity, and every other client needs this
--   capability). The web CRM and the planned Zella Voice app reach the same tables, functions and row security with the
--   same sign-in token (REQ-MOB-01), and the token carries no claim that tells them apart, so the tables cannot refuse
--   the web CRM while the app keeps working. This file adds the decision only: no table, policy or existing function
--   changes, and no request of the app or of the web CRM is refused by the database because of it.
-- THE RULE (SEC-9 fails closed for a saved plan; BIL-8 for no plan)
--   A saved plan: the business has a row in business_plans, read the way sql/zella_plan_limits_closed.sql reads it
--   (zella_billing_plan_current(business).id is not null). Its tier is read from the version in force now
--   (zella_billing_plan_at(business, now()): the latest version whose effective_from has passed, or the earliest saved
--   one before any has), so a paid upgrade to Nova opens the web CRM at once and a downgrade to Core closes it when its
--   version takes effect (the period end; D-78, what the business is told, stays open).
--     saved plan, tier nova, apex or custom          -> web_crm true
--     saved plan, tier core                          -> web_crm false (WEB_CRM_NOT_IN_PLAN)
--     saved plan, any other tier (base, pro, a value
--       that can't be read or isn't known)           -> web_crm false (WEB_CRM_NOT_IN_PLAN; fails closed, SEC-9)
--     no saved plan                                  -> web_crm true (BIL-8 and zella_plan_limits_closed: no saved plan
--                                                       means no plan-based limit; all five production businesses are
--                                                       the owner's test businesses with no saved plan, owner 15 Dec 2026)
--     the caller is a Zella Voice admin              -> web_crm true (admins are unaffected), plan_allows still says the
--                                                       plan's own answer
--   Never "unlimited" by accident: a saved plan only opens the web CRM by naming nova, apex or custom exactly.
-- WHO MAY ASK
--   A signed-in member (active) of that business, or a Zella Voice admin with businesses.view (as zella_capabilities);
--   anyone else NOT_ALLOWED, no sign-in NOT_ALLOWED, a business that doesn't exist NOT_FOUND (after the access check).
--   Execute: authenticated only (revoked from public, anon and service_role). Read only, writes nothing.
-- ANSWER  { web_crm: boolean, plan_allows: boolean, source: 'plan' | 'no_plan' | 'admin',
--           plan: 'core' | 'nova' | 'apex' | 'custom' | 'unknown' | null, code: 'WEB_CRM_NOT_IN_PLAN' | null }
-- NOT CHANGED: zella_capabilities (the industry features catalog, a different thing) is left exactly as it is.
-- DEPENDS ON (applied): zella_billing_plan_current, zella_billing_plan_at (sql/zella_billing_allowances.sql),
--   zella_is_member, zella_admin_can, zella_admin_role. No pending file is needed; the deploy order puts it after the
--   deploy queue repair's files (#838).
-- VERSION GUARD (DB-3): zella_web_crm(uuid) must be absent or exactly this file's version (md5 below), otherwise
--   VERSION_MISMATCH and nothing changes. SAFE TO RUN TWICE (DB-2). Read committed and the zella_schema_change lock.
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_web_crm_gate_rollback.sql drops the function exactly (ROLLBACK_DRIFT on any
--   other version); it holds no data.
-- VERIFY: tests/web_crm_gate/run.sh (isolated copy of production plus the pending queue only; QA-1).
-- Owner approval before production (NN-4). Rules: UX-3, NN-6, SEC-9, BIL-8, NN-4, QA-1, DB-1..4.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
begin
  foreach s in array array['public.zella_billing_plan_current(uuid)', 'public.zella_billing_plan_at(uuid,timestamp with time zone)',
                           'public.zella_is_member(uuid)', 'public.zella_admin_can(text)', 'public.zella_admin_role()'] loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  end loop;
  if to_regclass('public.business_plans') is null then raise exception 'VERSION_MISMATCH: business_plans is missing'; end if;
  if to_regprocedure('public.zella_web_crm(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_web_crm(uuid)'))) <> 'b8236a8c8a7c31b13d89bdfb07f2a7fc' then
    raise exception 'VERSION_MISMATCH: a different zella_web_crm already exists';
  end if;
end $$;

create or replace function public.zella_web_crm(p_business_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare v_saved public.business_plans; v_now public.business_plans; v_tier text; v_allows boolean; v_admin boolean;
begin
  -- who may ask: a member of the business, or an admin with businesses.view; no sign-in is refused (SEC-9)
  if auth.uid() is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_is_member(p_business_id) and not public.zella_admin_can('businesses.view') then
    raise exception 'NOT_ALLOWED';
  end if;
  if not exists (select 1 from public.businesses b where b.id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  v_admin := public.zella_admin_role() is not null;
  -- a saved plan, as zella_plan_limits_closed reads it; none: no plan-based limit (BIL-8)
  v_saved := public.zella_billing_plan_current(p_business_id);
  if v_saved.id is null then
    return jsonb_build_object('web_crm', true, 'plan_allows', true, 'source', case when v_admin then 'admin' else 'no_plan' end,
                              'plan', null, 'code', null);
  end if;
  -- the version in force now; only an exact nova, apex or custom opens the web CRM (fails closed, SEC-9)
  v_now := public.zella_billing_plan_at(p_business_id, now());
  v_tier := case when v_now.tier in ('core', 'nova', 'apex', 'custom') then v_now.tier else 'unknown' end;
  v_allows := v_tier in ('nova', 'apex', 'custom');
  return jsonb_build_object('web_crm', v_allows or v_admin, 'plan_allows', v_allows,
                            'source', case when v_admin then 'admin' else 'plan' end, 'plan', v_tier,
                            'code', case when v_allows or v_admin then null else 'WEB_CRM_NOT_IN_PLAN' end);
end $function$;

comment on function public.zella_web_crm(uuid) is
  'Whether the business''s plan includes the web CRM (REQ-MOB-01a): saved nova, apex or custom true; saved core or an unknown tier false (WEB_CRM_NOT_IN_PLAN); no saved plan true (BIL-8); admins true. Decided by the server, refused by the web client, not yet enforced on the server (sql/zella_web_crm_gate.sql).';
revoke all on function public.zella_web_crm(uuid) from public, anon, service_role;
grant execute on function public.zella_web_crm(uuid) to authenticated;

commit;
