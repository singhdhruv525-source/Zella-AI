-- Zella Voice: zella_admin_plan_get's versions carry their id (Manage after setup, plan change; supervisor follow-up
-- 1 Dec 2026). plan_change_start (zella_admin_plan_change_request) needs a plan version id, and no read gave one.
-- Purpose: each entry of `versions` gains `id` (business_plans.id of that business's own version). Nothing else
-- changes: no new price, no Stripe id, the same permission (billing.view) and the same rows (this business's only).
-- Version guard (DB-3, DB-7): the body (md5 of prosrc) must be production's (0211787b…), the version
-- zella_stripe_plan_guard.sql makes (f4411466…; built, not applied), or this file's result of either; anything else
-- stops with VERSION_MISMATCH. One exact text replacement, checked after it is made. Safe to run twice.
-- Order with zella_stripe_plan_guard.sql: apply the plan guard first, then this file (the guard checks the whole body);
-- roll this back before rolling the guard back.
-- Verify: tests/admin_plan_versions/run.sh. Rollback: sql/rollback/zella_admin_plan_version_ids_rollback.sql (the
-- reverse replacement; restores whichever starting version exactly).
-- Needs the owner's approval before it is applied to production.
begin;
do $$
declare sig constant regprocedure := 'public.zella_admin_plan_get(uuid)'::regprocedure; h text;
  old_text constant text := $o$jsonb_agg(jsonb_build_object('version', v.version, 'tier', v.tier, 'price_cents', v.price_cents,$o$;
  new_text constant text := $n$jsonb_agg(jsonb_build_object('id', v.id, 'version', v.version, 'tier', v.tier, 'price_cents', v.price_cents,$n$;
begin
  select md5(prosrc) into h from pg_proc where oid = sig;
  if h in ('ada4803ba6249547c878149fe1b12dba', '6c67f345d70ad005bc37a40ef17c5c1d') then return; end if;   -- already applied
  if h not in ('0211787ba6c74cef30979ea8d440d452', 'f44114661c9f159b53b7d2ef44335212') then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', sig;
  end if;
  execute replace(pg_get_functiondef(sig), old_text, new_text);
  select md5(prosrc) into h from pg_proc where oid = sig;
  if h not in ('ada4803ba6249547c878149fe1b12dba', '6c67f345d70ad005bc37a40ef17c5c1d') then raise exception 'PATCH_FAILED: %', sig; end if;
end $$;
commit;
