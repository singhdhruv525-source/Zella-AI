-- Rollback of sql/zella_plan_discount_rule.sql: puts the five changed functions back exactly as archived (the setup
-- discount is again any percent at once and never locked; offers ignore it), drops the effective price, the approval
-- functions, the owner's rules and the two tables. Refuses (ROLLBACK_WOULD_LOSE_DATA) while any approval request exists,
-- so no record is lost (DB-4; the owner's rule changes stay in audit_logs). Refuses (ROLLBACK_DRIFT) if a changed
-- function is neither that file's version nor the one it replaced, or a function that file made has changed since (it
-- would be dropped). Locks the tables it drops (and the two whose triggers it drops) before its checks, so a request or
-- grant committed while it runs either blocks it or waits for it; never dropped (DB-4). Gives up after 5 seconds of
-- waiting for a lock (nothing changed; run it again when saves are quiet). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text; v_has boolean := false;
  known constant jsonb := '{
    "public.zella_admin_plan_discount_set(uuid,integer,text)": ["675d44f78c6504a6e002f93ff7b0fe23", "607ffb394eb043ec388a537565c4d6f6"],
    "public.zella_plan_effective_prices(uuid)": ["555895d605d0ee92703c67cc632bc324", "f10aa376982e05f490a9108963a31d5d"],
    "public.zella_admin_plan_pricing(uuid)": ["dd85ce133461e92282e8c607f978d22d", "2caf72f4690a13261bc3ec125835644a"],
    "public.zella_offer_redeem_core(uuid,uuid,text,text,text)": ["d1617bad35a3e0f3a12ab22476b3b851", "e1a624906222638dd66caa3b6a6dda04"],
    "public.zella_offer_reason_text(text)": ["961a7b6246f6a9c49252615d3afe9070", "cd23fbfa7eb0cadd5109ea58a3abc99a"]
  }';
  owned constant jsonb := '{
    "public.zella_discount_policy()": "ef6a7616eb3d4aa6cba4a7a2b3c3d6af",
    "public.zella_plan_discount_in_force(uuid)": "9921bcd5a8699b5f759ca7fda56f832e",
    "public.zella_plan_discount_pending(uuid)": "8eac9fe904576bb1554661abe2316562",
    "public.zella_offer_redemption_running(public.offer_redemptions)": "0c12b975c7b3fc8da4282e104aa970a5",
    "public.zella_plan_invoice_paid(uuid)": "825f40beb476f23a5c519369f9030bb3",
    "public.zella_offer_discount_block(uuid,public.offers)": "f17d2cc09d435b7ca65687ae36f072da",
    "public.zella_offer_for_yearly(jsonb)": "377e8a83b25c46abca3e6abf595a4dda",
    "public.zella_discount_approvals_sweep()": "349f9daece07119aae3001d6a2081dad",
    "public.zella_discount_daily_digest()": "e20de108bded110aa93c6efbc0398e11",
    "public.zella_plan_discount_limit_trg()": "8e4cc091469896d4ac3a33b85019d1fe",
    "public.zella_offer_terms_guard_trg()": "d8873c66489241390f5bd05c4609a649",
    "public.zella_offer_claim_needs_approval(public.offer_redemptions)": "09a16613c6c98fc2a4356da53d5f953d",
    "public.zella_plan_effective_price(uuid)": "9baff25bf412f8cb111f4bd6c636169c",
    "public.zella_admin_effective_plan_price(uuid)": "0ad3870b7a5688e3c91b5a178007764c",
    "public.zella_admin_discount_decide(uuid,text,text)": "8ea9d01a69f574f896c2442e2a78e820",
    "public.zella_admin_discount_policy()": "0aaf811a945f0f4f22826e8b5c0c4d3f",
    "public.zella_admin_discount_policy_save(jsonb)": "1d0158d5e78d19293b4b42633c3d6d0a",
    "public.zella_discount_approval_request(uuid,text,uuid,uuid,integer,bigint,text,uuid)": "33ce4cf01c5ea5cc29a4609d220eb6ab",
    "public.zella_can_approve(uuid)": "3100aaba49e53f520bec13460dae0038",
    "public.zella_admin_approver_grant(uuid,boolean,text)": "b388af9addbfcfeac09137db07120c0a",
    "public.zella_admin_approver_status()": "63a3cce3db9894dd47457fe22d404161"
  }';
begin
  -- the locks every drop below needs, taken before the checks (no lock upgrade later), so a save committed meanwhile
  -- either commits first and is seen below, or waits and then fails on the dropped table
  perform set_config('lock_timeout', '5s', true);
  if to_regclass('public.business_plan_discounts') is not null then execute 'lock table public.business_plan_discounts in share row exclusive mode'; end if;
  if to_regclass('public.offers') is not null then execute 'lock table public.offers in share row exclusive mode'; end if;
  if to_regclass('public.discount_approvals') is not null then
    execute 'lock table public.discount_approvals, public.platform_admin_grants, public.billing_discount_policy in access exclusive mode';
    execute 'select exists (select 1 from public.discount_approvals) or exists (select 1 from public.platform_admin_grants)' into v_has;
  end if;
  if v_has then
    raise exception 'ROLLBACK_WOULD_LOSE_DATA: discount approval requests or approver grants exist; they are records and are never deleted';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_plan_discount_rule.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_plan_discount_rule.sql made it', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_plan_discount_rule' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_plan_discount_rule';
end $$;

drop function if exists public.zella_admin_discount_policy_save(jsonb);
drop function if exists public.zella_admin_discount_policy();
drop function if exists public.zella_admin_discount_decide(uuid, text, text);
drop function if exists public.zella_admin_approver_status();
drop function if exists public.zella_admin_effective_plan_price(uuid);
drop function if exists public.zella_plan_effective_price(uuid);
drop function if exists public.zella_discount_approval_request(uuid, text, uuid, uuid, integer, bigint, text, uuid);
drop function if exists public.zella_offer_claim_needs_approval(public.offer_redemptions);
drop function if exists public.zella_offer_discount_block(uuid, public.offers);
drop function if exists public.zella_offer_for_yearly(jsonb);
drop function if exists public.zella_plan_invoice_paid(uuid);
drop function if exists public.zella_offer_redemption_running(public.offer_redemptions);
drop function if exists public.zella_plan_discount_pending(uuid);
drop function if exists public.zella_plan_discount_in_force(uuid);
drop trigger if exists zella_plan_discount_limit on public.business_plan_discounts;
drop trigger if exists zella_offer_terms_guard on public.offers;
drop function if exists public.zella_plan_discount_limit_trg();
drop function if exists public.zella_offer_terms_guard_trg();
drop function if exists public.zella_discount_approvals_sweep();
drop function if exists public.zella_discount_daily_digest();
drop function if exists public.zella_discount_policy();
drop function if exists public.zella_admin_approver_grant(uuid, boolean, text);
drop function if exists public.zella_can_approve(uuid);
drop table if exists public.platform_admin_grants;
drop table if exists public.discount_approvals;
drop table if exists public.billing_discount_policy;

commit;
