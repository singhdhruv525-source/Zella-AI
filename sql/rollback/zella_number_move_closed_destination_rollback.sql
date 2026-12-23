-- Zella Voice: exact rollback of sql/zella_number_move_closed_destination.sql (D-272): puts zella_number_move_complete
-- back to sql/zella_number_moves.sql's version (md5 4ab99e2a8595d85c62a4e8b8200205d1, its text copied below
-- unchanged), so a move to a business canceled or paused after approval completes again. Moves this file canceled stay
-- canceled, and their audit rows and alerts are kept (a rollback never deletes data). Refuses (ROLLBACK_DRIFT) when
-- zella_number_move_complete is neither this file's version nor sql/zella_number_moves.sql's, and nothing changes; when
-- it is already that version, or absent, it changes nothing. Read committed only, under the zella_schema_change lock.
-- Safe to run twice. Roll this back before sql/rollback/zella_number_moves_rollback.sql, which refuses this file's version.
-- Verify: tests/number_move_closed_destination/run.sh.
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
  if to_regprocedure('public.zella_number_move_complete(uuid,uuid)') is null then return; end if;
  v := md5(pg_get_functiondef('public.zella_number_move_complete(uuid,uuid)'::regprocedure));
  if v not in ('50ef298cb14b47b868dae03ac5e19052', '4ab99e2a8595d85c62a4e8b8200205d1') then
    raise exception 'ROLLBACK_DRIFT: zella_number_move_complete is neither sql/zella_number_move_closed_destination.sql''s version nor sql/zella_number_moves.sql''s (%)', v;
  end if;
end $$;

-- only when this file's version is installed (a CREATE OR REPLACE of the same text is harmless, but a missing function
-- is never created here); sql/zella_number_moves.sql's text, unchanged
do $rb$ begin
  if to_regprocedure('public.zella_number_move_complete(uuid,uuid)') is null then return; end if;
  execute $fn$
create or replace function public.zella_number_move_complete(p_actor uuid, p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.number_moves; n public.business_phone_numbers;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  select * into m from public.number_moves where id = p_id for update;
  if m.id is null then raise exception 'NOT_FOUND'; end if;
  if m.status <> 'approved' then raise exception 'NOT_APPROVED'; end if;
  if m.hold_until > now() then raise exception 'ON_HOLD'; end if;
  select * into n from public.business_phone_numbers where id = m.phone_number_id for update;
  if n.id is null or n.business_id <> m.from_business or n.e164 <> m.e164 then raise exception 'STALE'; end if;
  update public.business_phone_numbers set business_id = m.to_business, status = 'paused' where id = n.id;
  update public.number_moves set status = 'completed', completed_by = p_actor, completed_at = now() where id = m.id returning * into m;
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_completed', 'number_move', m.id, b,
    jsonb_build_object('business', m.from_business, 'status', n.status), jsonb_build_object('business', m.to_business, 'status', 'paused'))
    from unnest(array[m.from_business, m.to_business]) b;
  return jsonb_build_object('id', m.id, 'status', m.status, 'number_status', 'paused');
end $$
$fn$;
  if md5(pg_get_functiondef('public.zella_number_move_complete(uuid,uuid)'::regprocedure)) <> '4ab99e2a8595d85c62a4e8b8200205d1' then
    raise exception 'ROLLBACK_DRIFT: the restored zella_number_move_complete is not sql/zella_number_moves.sql''s version';
  end if;
end $rb$;

commit;
