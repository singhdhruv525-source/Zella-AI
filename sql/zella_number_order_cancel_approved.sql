-- Zella Voice: cancel an approved number order that was never claimed (owner decision, 3 Dec 2026; PR #169 review,
-- architecture finding 2; NN-3, DB-13).
-- Purpose: if number ordering is switched off after an approval commits but before the claim, the claim stops before any
-- provider is called (ORDERS_OFF) and the order stays approved. zella_number_order_cancel handles requested orders only,
-- so the way out needed ordering back on and the original approver. Now:
--   zella_number_order_cancel_approved(actor, order, reason): any Zella Voice owner (platform role zella_owner; not
--     only the approver) cancels an approved order with a reason of 10 to 300 characters (REASON_LENGTH). It holds the
--     order row, so the approver's claim waits and then finds it cancelled (NOT_APPROVED): nothing reaches a provider.
--     Refused once the order was claimed or sent (placing, completed, failed, needs_check: ORDER_CLAIMED); any other
--     state is NOT_APPROVED (a requested order uses zella_number_order_cancel). Audit
--     telephony.number_order_approved_cancelled (the status, approver and approval reason before; the reason, kind and
--     number after) in the same transaction. The number is then free for a new order.
-- Who: only the server (service_role; owner-provision-business number_order_cancel_approved), given the admin id it
-- verified, which is checked here again (OWNER_REQUIRED); signed in and signed out callers can't run it (SEC-7).
-- Codes (DB-12): OWNER_REQUIRED, REASON_LENGTH, NOT_FOUND, ORDER_CLAIMED, NOT_APPROVED.
-- Version guard (DB-3): the function absent or exactly this file's version, and number_orders as
-- sql/zella_number_orders.sql made it; otherwise VERSION_MISMATCH and nothing changes. Nothing existing is replaced.
-- Safe to run twice. Verify: tests/number_order_cancel_approved/run.sh. Rollback:
-- sql/rollback/zella_number_order_cancel_approved_rollback.sql (drops the function; keeps every order and audit row).
-- Needs the owner's approval before it is applied to production.
begin;

do $$
declare f constant text := 'public.zella_number_order_cancel_approved(uuid,uuid,text)';
begin
  if to_regclass('public.number_orders') is null or to_regprocedure('public.zella_actor_role(uuid)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: number_orders (sql/zella_number_orders.sql) is missing';
  end if;
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> 'd7bd774f4312c800fb7e7ce424abfb34' then
    raise exception 'VERSION_MISMATCH: a different % already exists', f;
  end if;
end $$;

create or replace function public.zella_number_order_cancel_approved(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.number_orders; v_reason text := btrim(coalesce(p_reason, '')); v_before jsonb;
begin
  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;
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
    v_before,
    jsonb_build_object('status', 'cancelled', 'reason', v_reason, 'kind', o.kind, 'e164', o.e164));
  return to_jsonb(o);
end $$;

revoke all on function public.zella_number_order_cancel_approved(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.zella_number_order_cancel_approved(uuid, uuid, text) to service_role;

commit;
