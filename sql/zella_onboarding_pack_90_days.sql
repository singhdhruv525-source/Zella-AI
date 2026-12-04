-- Zella Voice: add-on packs granted with the first (onboarding) payment last 90 days from purchase and never roll over
-- (owner decision P9 on D-42, 2 Dec 2026; owner-approved fix, 4 Dec 2026).
-- Purpose: sql/zella_pack_90_days.sql moved the admin grant and the paid pack (Stripe) paths to P9, but not
-- zella_billing_checkout_addons_grant (sql/zella_stripe_owner_pay.sql), which still ends a pack ticked at the Pay step
-- with the first period (per.period_end). This file changes only that expiry expression to the pack's own purchase time
-- plus 90 days, exactly as zella_pack_90_days.sql does for the admin grant (purchased_at + interval '90 days'). The
-- bucket still belongs to the first period; zella_pack_90_days.sql's zella_billing_open_period continues what is left of
-- it, as the same pack with the same end, into each month opened before that end. No pack rolls over.
-- Not changed (DB-5): no pack, bucket or period that exists is rewritten. A pack granted before this file keeps its
-- recorded end.
-- Who can do what after it: nothing new for any role. The grant stays server only (SEC-7): owner, privileges and
-- search_path are kept (CREATE OR REPLACE from its own definition; no revoke or grant needed or made).
-- Depends on: sql/zella_stripe_owner_pay.sql (its grant, md5 c66d31d7939007d7cf37bcce11241b60). Deploy after
-- sql/zella_pack_90_days.sql and the owner-pay chain (docs/admin/DEPLOY_ORDER.md): without zella_pack_90_days.sql a
-- pack is not continued into the next month.
-- Version guard (DB-3): the grant must be that version or this file's (md5 below); the original is archived in
-- zella_function_archive first; anything else raises VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Verify: tests/onboarding_pack_90_days/run.sh (isolated server only).
-- Rollback: sql/rollback/zella_onboarding_pack_90_days_rollback.sql (restores the grant byte for byte; refuses on drift;
-- packs granted meanwhile keep their 90-day end, no customer data is deleted, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;

do $$
declare
  s constant text := 'public.zella_billing_checkout_addons_grant(billing_checkouts,billing_periods)';
  v_old constant text := 'c66d31d7939007d7cf37bcce11241b60';
  v_new constant text := 'ebaee4efe0d85cc0473368e1b5564c83';
  o constant text := 'per.period_end';
  n constant text := '((select pp.purchased_at from public.pack_purchases pp where pp.id = v) + interval ''90 days'') /* zella_onboarding_pack_90_days: P9 */';
  d text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_stripe_owner_pay.sql first)', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = v_new then return; end if;   -- already applied
  if md5(d) <> v_old then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', s; end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'VERSION_MISMATCH: the expiry of % is not there exactly once', s; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_onboarding_pack_90_days', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, o, n);
  if md5(pg_get_functiondef(s::regprocedure)) <> v_new then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
end $$;

commit;
