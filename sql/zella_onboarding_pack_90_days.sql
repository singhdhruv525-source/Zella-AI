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
-- Depends on: sql/zella_stripe_owner_pay.sql (its grant, md5 c66d31d7939007d7cf37bcce11241b60) and
-- sql/zella_pack_90_days.sql (it carries a pack into the next month until its 90-day end and never uses it after). This
-- file refuses (VERSION_MISMATCH) until both are applied, so a 90-day end is never recorded without the carry-over.
-- Order: docs/admin/DEPLOY_ORDER.md.
-- Version guard (DB-3): the grant must be that version or this file's (md5 below); the original is archived in
-- zella_function_archive first; anything else raises VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Apply and rollback take the billing chain's shared advisory lock first (zella_billing_chain, the same one every file
-- of the chain takes), so neither sees this file's or another chain file's change half done. Whenever this file's
-- version is active, a valid saved original (its text's md5 is the original's) must exist: a run on the applied state
-- rebuilds a missing or changed one exactly (the replacement reversed, md5 checked) or refuses.
-- Verify: tests/onboarding_pack_90_days/run.sh (isolated server only).
-- Rollback: sql/rollback/zella_onboarding_pack_90_days_rollback.sql (restores the grant byte for byte; refuses on drift;
-- packs granted meanwhile keep their 90-day end, no customer data is deleted, DB-4). Roll this file back before
-- sql/zella_pack_90_days.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;

select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

do $$
declare
  s constant text := 'public.zella_billing_checkout_addons_grant(billing_checkouts,billing_periods)';
  v_old constant text := 'c66d31d7939007d7cf37bcce11241b60';
  v_new constant text := 'ebaee4efe0d85cc0473368e1b5564c83';
  o constant text := 'per.period_end';
  n constant text := '((select pp.purchased_at from public.pack_purchases pp where pp.id = v) + interval ''90 days'') /* zella_onboarding_pack_90_days: P9 */';
  d text; r text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_stripe_owner_pay.sql first)', s; end if;
  -- P9 carry-over (sql/zella_pack_90_days.sql): a pack continues into the next month until its end and is never used after
  if position('/* zella_pack_90_days */' in pg_get_functiondef('public.zella_billing_open_period(uuid,timestamp with time zone)'::regprocedure)) = 0
     or position('/* zella_pack_90_days: P9 */' in pg_get_functiondef('public.zella_usage_consume(uuid,text,numeric,text,text,uuid,text,timestamp with time zone)'::regprocedure)) = 0
     or position('until its 90-day end (P9)' in pg_get_functiondef('public.zella_billing_rollover_reconcile(uuid)'::regprocedure)) = 0 then
    raise exception 'VERSION_MISMATCH: packs are not carried to their 90-day end yet (apply sql/zella_pack_90_days.sql first)';
  end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = v_new then
    -- already applied: the saved original must be there and exact; rebuild it if not (the replacement reversed)
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days' and signature = s
                    and definition_md5 = v_old and md5(definition) = v_old) then
      r := replace(d, n, o);
      if md5(r) <> v_old then raise exception 'VERSION_MISMATCH: the saved original of % is missing and cannot be rebuilt exactly', s; end if;
      delete from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days' and signature = s;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_onboarding_pack_90_days', s, r, v_old);
    end if;
    return;
  end if;
  if md5(d) <> v_old then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', s; end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'VERSION_MISMATCH: the expiry of % is not there exactly once', s; end if;
  delete from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days' and signature = s;   -- a stale copy never stands in
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_onboarding_pack_90_days', s, d, md5(d));
  execute replace(d, o, n);
  if md5(pg_get_functiondef(s::regprocedure)) <> v_new then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
end $$;

commit;
