-- Rollback of sql/zella_plan_discount_rule.sql: puts the five changed functions back exactly as archived (the setup
-- discount is again any percent at once and never locked; offers ignore it), drops the effective price, the approval
-- functions, the owner's rules and the two tables. Refuses (ROLLBACK_WOULD_LOSE_DATA) while any approval request exists,
-- so no record is lost (DB-4; the owner's rule changes stay in audit_logs). Refuses (ROLLBACK_DRIFT) if a changed
-- function is neither that file's version nor the one it replaced. Safe to run twice.
begin;

do $$
declare s text; d text; v_has boolean := false;
  known constant jsonb := '{
    "public.zella_admin_plan_discount_set(uuid,integer,text)": ["675d44f78c6504a6e002f93ff7b0fe23", "54fa5f69a09e64411cb5896ca4553b73"],
    "public.zella_plan_effective_prices(uuid)": ["555895d605d0ee92703c67cc632bc324", "f10aa376982e05f490a9108963a31d5d"],
    "public.zella_admin_plan_pricing(uuid)": ["dd85ce133461e92282e8c607f978d22d", "2caf72f4690a13261bc3ec125835644a"],
    "public.zella_offer_redeem_core(uuid,uuid,text,text,text)": ["d1617bad35a3e0f3a12ab22476b3b851", "e1a624906222638dd66caa3b6a6dda04"],
    "public.zella_offer_reason_text(text)": ["961a7b6246f6a9c49252615d3afe9070", "cd23fbfa7eb0cadd5109ea58a3abc99a"]
  }';
begin
  if to_regclass('public.discount_approvals') is not null then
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
