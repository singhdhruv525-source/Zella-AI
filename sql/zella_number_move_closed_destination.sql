-- Zella Voice: a number move whose receiving business was canceled or paused after approval is canceled when someone
-- completes it, and the number stays where it was (owner decision D-272, 9 Dec 2026, "Cancel move, alert admin";
-- CodeAnt nitpick on #607; rules TEN-5, TEN-8, TEN-11, NN-6, DB-3).
-- Before this file zella_number_move_complete (sql/zella_number_moves.sql) checked the business the number leaves but
-- never the one it goes to: zella_number_move_prepare refuses a canceled business, but a business canceled
-- (cancelled_at) or suspended (suspended_at) during the 24 hour hold still received the number, paused, where nothing
-- answers it (zella_business_for_number never routes a suspended or canceled business's numbers).
-- Now zella_number_move_complete, after its approver, status and hold checks, locks the receiving business's row
-- (FOR SHARE until commit, as zella_admin_number_assign does: a cancellation or suspension in flight is waited for and
-- then seen, and one that starts later waits for this completion). When that business is canceled or suspended:
--   * the move is canceled (status cancelled, hold_until null, decision_reason says why; decided_by and decided_at kept),
--   * the number is not touched (not even locked): it stays with the business it belongs to, with its status,
--   * audit telephony.number_move_cancelled on both businesses; the losing business's row says only that the move was
--     canceled and the number stays (it never learns the other business's state, TEN-8); the receiving business's row
--     says it is paused or canceled,
--   * a platform alert (zella_platform_alert, kind number_move_destination_closed, warning, on the receiving business,
--     one per move) asks an admin to check with both businesses before preparing a new move,
--   * the answer is { id, status: 'cancelled', cancelled_because: 'DESTINATION_CLOSED' }, never an error: an error
--     would roll back the cancellation, the audit rows and the alert with it. The admin page says "Not moved. ..." for it.
-- Everything else is unchanged from sql/zella_number_moves.sql's version (the order the move guard of
-- sql/zella_admin_number_assign.sql needs: the move's row locked first, the number updated, then the move completed;
-- never inside a savepoint or an exception block). Lock order: the move's row, the receiving business's row (shared),
-- the number's row.
-- Who can do what after it: unchanged (only the owner or the partner complete a move; server only).
-- Version guard (DB-3): zella_number_move_complete must be sql/zella_number_moves.sql's version (4ab99e2a) or this
-- file's (50ef298cb14b47b868dae03ac5e19052), otherwise VERSION_MISMATCH and nothing changes; zella_platform_alert must exist.
-- Read committed only, under the zella_schema_change lock. Safe to run twice. No table or row changes.
-- Needs sql/zella_number_moves.sql (built, not applied). Deploy order: after zella_admin_number_assign (#607).
-- Verify: tests/number_move_closed_destination/run.sh. Rollback: sql/rollback/zella_number_move_closed_destination_rollback.sql
-- (puts sql/zella_number_moves.sql's version back exactly). Needs the owner's approval before production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare v text;
begin
  if to_regclass('public.number_moves') is null or to_regprocedure('public.zella_number_move_complete(uuid,uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_number_moves.sql first)';
  end if;
  v := md5(pg_get_functiondef('public.zella_number_move_complete(uuid,uuid)'::regprocedure));
  if v not in ('4ab99e2a8595d85c62a4e8b8200205d1', '50ef298cb14b47b868dae03ac5e19052') then
    raise exception 'VERSION_MISMATCH: zella_number_move_complete is neither sql/zella_number_moves.sql''s version nor this file''s (%)', v;
  end if;
end $$;

create or replace function public.zella_number_move_complete(p_actor uuid, p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.number_moves; n public.business_phone_numbers; t public.businesses;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  select * into m from public.number_moves where id = p_id for update;
  if m.id is null then raise exception 'NOT_FOUND'; end if;
  if m.status <> 'approved' then raise exception 'NOT_APPROVED'; end if;
  if m.hold_until > now() then raise exception 'ON_HOLD'; end if;
  -- the receiving business, FOR SHARE until commit (D-272): canceled or paused after approval, the move is canceled and
  -- the number stays where it is, with an audit row on both businesses and an admin alert; answered, never raised
  select * into t from public.businesses where id = m.to_business for share;
  if t.cancelled_at is not null or t.suspended_at is not null then
    update public.number_moves set status = 'cancelled', hold_until = null, decided_by = coalesce(decided_by, p_actor),
           decided_at = coalesce(decided_at, now()),
           decision_reason = 'Canceled when completed: the business getting the number is paused or canceled.'
     where id = m.id returning * into m;
    perform public.zella_actor_audit(p_actor, 'telephony.number_move_cancelled', 'number_move', m.id, m.from_business,
      jsonb_build_object('status', 'approved'), jsonb_build_object('status', 'cancelled', 'number', 'stays with this business'));
    perform public.zella_actor_audit(p_actor, 'telephony.number_move_cancelled', 'number_move', m.id, m.to_business,
      jsonb_build_object('status', 'approved'), jsonb_build_object('status', 'cancelled',
        'reason', 'This business is paused or canceled, so the number was not moved.'));
    perform public.zella_platform_alert('number_move_destination_closed', 'A number move was canceled: the new business is closed',
      'The business getting the number was paused or canceled after the move was approved. The move was canceled and the number stays with its business. Check with both businesses before preparing a new move.',
      'warning', m.to_business, 'number_move_destination_closed:' || m.id::text, jsonb_build_object('move', m.id));
    return jsonb_build_object('id', m.id, 'status', m.status, 'cancelled_because', 'DESTINATION_CLOSED');
  end if;
  select * into n from public.business_phone_numbers where id = m.phone_number_id for update;
  if n.id is null or n.business_id <> m.from_business or n.e164 <> m.e164 then raise exception 'STALE'; end if;
  update public.business_phone_numbers set business_id = m.to_business, status = 'paused' where id = n.id;
  update public.number_moves set status = 'completed', completed_by = p_actor, completed_at = now() where id = m.id returning * into m;
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_completed', 'number_move', m.id, b,
    jsonb_build_object('business', m.from_business, 'status', n.status), jsonb_build_object('business', m.to_business, 'status', 'paused'))
    from unnest(array[m.from_business, m.to_business]) b;
  return jsonb_build_object('id', m.id, 'status', m.status, 'number_status', 'paused');
end $$;

revoke all on function public.zella_number_move_complete(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_number_move_complete(uuid, uuid) to service_role;

commit;
