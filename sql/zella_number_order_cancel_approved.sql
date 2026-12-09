-- Zella Voice: cancel an approved number order that was never claimed (owner decision, 3 Dec 2026, PR #169 review;
-- #169 rebuild R2, docs/admin/PR169_REBUILD_PLAN.md; rules NN-3, DB-13, D-80).
-- Purpose: an order is approved, then claimed just before a provider is called. If ordering is switched off between the
-- two (the claim then refuses ORDERS_OFF, sql/zella_number_order_requests_off.sql) or the edge stops in between, the
-- order stays approved, and zella_number_order_cancel closes requested orders only. Now:
--   zella_number_order_cancel_approved(actor, order, reason): the owner or the partner (zella_platform_is_approver,
--     D-80; not only the approver) cancels an approved order with a reason of 10 to 300 characters. It holds the order
--     row, so a claim running at the same time waits and then finds it cancelled (NOT_APPROVED): nothing reaches a
--     provider. Refused once claimed or sent (placing, completed, failed, needs_check: ORDER_CLAIMED); any other
--     state is NOT_APPROVED (a requested order uses zella_number_order_cancel). Audit
--     telephony.number_order_approved_cancelled (before: the status, the approver and the approval reason; after: the
--     status, the reason, the kind and the number) in the same transaction. The number is then free for a new order.
-- Who can do what after it: only the server (service_role: owner-provision-business number_order_cancel_approved)
-- runs it, naming the admin whose session it checked; the database checks that admin again (OWNER_REQUIRED). Signed in
-- and signed out callers can't run it (SEC-7).
-- Codes (DB-12): OWNER_REQUIRED, REASON_LENGTH, NOT_FOUND, ORDER_CLAIMED, NOT_APPROVED.
-- Dependencies: sql/zella_number_orders.sql (applied), sql/zella_platform_approvers.sql (built, not applied).
-- Version guard (DB-3): the function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/number_order_cancel_approved/run.sh. Rollback: sql/rollback/zella_number_order_cancel_approved_rollback.sql
-- (drops the function; keeps every order and audit row). Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f constant text := 'public.zella_number_order_cancel_approved(uuid,uuid,text)';
begin
  if to_regclass('public.number_orders') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_number_orders.sql, sql/zella_platform_approvers.sql)';
  end if;
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> '7e9d3205298f67928bdcfa4a1f06b419' then
    raise exception 'VERSION_MISMATCH: a different % already exists', f;
  end if;
end $$;

create or replace function public.zella_number_order_cancel_approved(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.number_orders; v_reason text := btrim(coalesce(p_reason, '')); v_before jsonb;
begin
  -- who the actor is, held to commit (CodeAnt on #602), as zella_platform_approvers' own decisions: a partner change
  -- (zella_platform_partner_set) and a change to this actor's platform_admins row wait for this cancel, and one in
  -- progress is waited for here, then read again; so an owner or partner losing that place can't cancel meanwhile
  lock table public.platform_partner in share mode;
  perform 1 from public.platform_admins where user_id = p_actor for share;
  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;
  if length(v_reason) < 10 or length(v_reason) > 300 then raise exception 'REASON_LENGTH'; end if;
  -- the row is held, so a claim running at the same time waits and then finds the order cancelled
  select * into o from public.number_orders where id = p_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status in ('placing', 'completed', 'failed', 'needs_check') then raise exception 'ORDER_CLAIMED'; end if;
  if o.status <> 'approved' then raise exception 'NOT_APPROVED'; end if;
  v_before := jsonb_build_object('status', o.status, 'decided_by', o.decided_by, 'decision_reason', o.decision_reason);
  update public.number_orders set status = 'cancelled', decided_by = p_actor, decided_at = now(), decision_reason = v_reason, updated_at = now()
   where id = o.id returning * into o;
  perform public.zella_actor_audit(p_actor, 'telephony.number_order_approved_cancelled', 'number_order', o.id, o.business_id,
    v_before, jsonb_build_object('status', 'cancelled', 'reason', v_reason, 'kind', o.kind, 'e164', o.e164));
  return to_jsonb(o);
end $$;

revoke all on function public.zella_number_order_cancel_approved(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.zella_number_order_cancel_approved(uuid, uuid, text) to service_role;

commit;
