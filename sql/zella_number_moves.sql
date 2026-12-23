-- Zella Voice: moving a phone number from one business to another (owner decisions R4 and AA14, 2 Dec 2026; rulebook
-- proposal "Who the owner is", PR #178; rules TEN-3, TEN-11, SEC-18, DB-13, COM-11). Before this file a number could only
-- be released and bought again, or reassigned by hand with nothing recording the losing business's consent.
--   1. number_moves: one row per move. Platform owned (it names two businesses: from_business and to_business), server
--      only (row security on, no policies, no writes granted). One open move per number.
--   2. zella_number_move_prepare(actor, number, to_business, consent_note, consent_at, reason): any admin with
--      telephony.manage. The losing business's consent is recorded as words (who agreed, how, when; 3 to 300
--      characters) and a time not in the future. Refused for the same business, an unknown or cancelled business, a
--      number with an open order or move.
--   3. zella_number_move_decide(actor, move, approve, reason): the owner or the partner (zella_platform_is_approver),
--      never the person who prepared it. Approving starts a 24 hour hold (hold_until).
--   4. zella_number_move_complete(actor, move): the owner or the partner, only after the hold, only while the number is
--      still the losing business's. The number moves to the new business PAUSED: callers get that business's fallback
--      (AP3) until someone links it to its receptionist and activates it. Nothing here calls a provider.
--   5. zella_number_move_cancel(actor, move, reason): the person who prepared it, the owner or the partner, before it
--      completes (no actor: NOT_ALLOWED). zella_number_moves(actor, limit): the list (businesses.view), numbers masked to
--      the last 4 digits, with can_decide, can_complete and can_cancel.
-- Every step writes audit_logs on both businesses (telephony.number_move_*). No override of the 24 hour hold is built.
-- Who can do what after it: telephony admins prepare; only the owner or the partner approve and complete.
-- Every function here is new: absent or exactly this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
-- Needs sql/zella_platform_approvers.sql. Verify: tests/aiphone_number_moves/run.sh.
-- Rollback: sql/rollback/zella_number_moves_rollback.sql.
begin;

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_number_move_prepare(uuid,uuid,uuid,text,timestamp with time zone,text)": "de7d699899131b925a2e059fb3d79085",
    "public.zella_number_move_decide(uuid,uuid,boolean,text)": "f0b58a53785cc40253ac91bd7f623bea",
    "public.zella_number_move_complete(uuid,uuid)": "4ab99e2a8595d85c62a4e8b8200205d1",
    "public.zella_number_move_cancel(uuid,uuid,text)": "851e1ab7609fa0667be40da550e68b6e",
    "public.zella_number_moves(uuid,integer)": "fc95c167e36a38cdbd6af19a047074c6"
  }';
begin
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regclass('public.number_orders') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_platform_approvers.sql first)';
  end if;
  if to_regclass('public.number_moves') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.number_moves') and objsubid = 0 and description like 'Zella Voice number moves%') then
    raise exception 'VERSION_MISMATCH: a different number_moves table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create table if not exists public.number_moves (
  id uuid primary key default gen_random_uuid(),
  phone_number_id uuid not null references public.business_phone_numbers (id) on delete cascade,
  e164 text not null,
  from_business uuid not null references public.businesses (id) on delete cascade,
  to_business uuid not null references public.businesses (id) on delete cascade,
  reason text not null check (length(reason) between 3 and 300),
  consent_note text not null check (length(consent_note) between 3 and 300),
  consent_at timestamptz not null,
  prepared_by uuid not null,
  status text not null default 'prepared' check (status in ('prepared', 'approved', 'completed', 'rejected', 'cancelled')),
  decided_by uuid,
  decided_at timestamptz,
  decision_reason text check (decision_reason is null or length(decision_reason) <= 300),
  hold_until timestamptz,
  completed_by uuid,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  constraint number_moves_two_businesses check (from_business <> to_business),
  constraint number_moves_hold check ((status in ('approved', 'completed')) = (hold_until is not null))
);
comment on table public.number_moves is 'Zella Voice number moves between businesses: prepared, approved by the owner or the partner, 24 hour hold (sql/zella_number_moves.sql)';
create unique index if not exists number_moves_one_open on public.number_moves (phone_number_id) where status in ('prepared', 'approved');
create index if not exists number_moves_recent_idx on public.number_moves (created_at desc);
create index if not exists number_moves_from_idx on public.number_moves (from_business);
create index if not exists number_moves_to_idx on public.number_moves (to_business);
alter table public.number_moves enable row level security;
revoke all on table public.number_moves from public, anon, authenticated, service_role;
grant select on table public.number_moves to service_role;

create or replace function public.zella_number_move_prepare(p_actor uuid, p_number uuid, p_to uuid, p_consent_note text, p_consent_at timestamptz, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n public.business_phone_numbers; t public.businesses; v_reason text; v_consent text := left(btrim(coalesce(p_consent_note, '')), 300); m public.number_moves;
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if length(v_consent) < 3 or p_consent_at is null then raise exception 'CONSENT_REQUIRED'; end if;
  if p_consent_at > now() + interval '5 minutes' then raise exception 'CONSENT_IN_FUTURE'; end if;
  select * into n from public.business_phone_numbers where id = p_number for update;
  if n.id is null then raise exception 'NUMBER_NOT_FOUND'; end if;
  select * into t from public.businesses where id = p_to;
  if t.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if t.id = n.business_id then raise exception 'SAME_BUSINESS'; end if;
  if t.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  if exists (select 1 from public.number_moves where phone_number_id = n.id and status in ('prepared', 'approved')) then raise exception 'MOVE_OPEN'; end if;
  if exists (select 1 from public.number_orders where e164 = n.e164 and status in ('requested', 'approved', 'placing', 'needs_check')) then raise exception 'ORDER_OPEN'; end if;
  insert into public.number_moves (phone_number_id, e164, from_business, to_business, reason, consent_note, consent_at, prepared_by)
  values (n.id, n.e164, n.business_id, t.id, v_reason, v_consent, p_consent_at, p_actor) returning * into m;
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_prepared', 'number_move', m.id, m.from_business, null,
    jsonb_build_object('number', '…' || right(m.e164, 4), 'to_business', m.to_business, 'consent', v_consent, 'consent_at', p_consent_at, 'reason', v_reason));
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_prepared', 'number_move', m.id, m.to_business, null,
    jsonb_build_object('number', '…' || right(m.e164, 4), 'from_business', m.from_business, 'reason', v_reason));
  return jsonb_build_object('id', m.id, 'status', m.status);
end $$;

create or replace function public.zella_number_move_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.number_moves; v_reason text;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into m from public.number_moves where id = p_id for update;
  if m.id is null then raise exception 'NOT_FOUND'; end if;
  if m.status <> 'prepared' then raise exception 'NOT_PENDING'; end if;
  if m.prepared_by = p_actor then raise exception 'OWN_REQUEST'; end if;
  update public.number_moves set status = case when p_approve then 'approved' else 'rejected' end, decided_by = p_actor, decided_at = now(),
         decision_reason = v_reason, hold_until = case when p_approve then now() + interval '24 hours' end
   where id = m.id returning * into m;
  perform public.zella_actor_audit(p_actor, case when p_approve then 'telephony.number_move_approved' else 'telephony.number_move_rejected' end,
    'number_move', m.id, b, jsonb_build_object('status', 'prepared'), jsonb_build_object('status', m.status, 'hold_until', m.hold_until, 'reason', v_reason))
    from unnest(array[m.from_business, m.to_business]) b;
  return jsonb_build_object('id', m.id, 'status', m.status, 'hold_until', m.hold_until);
end $$;

-- zella_number_move_complete and sql/zella_admin_number_assign.sql's move guard (#607): the guard lets a number change
-- business only when the move's row is locked by the same transaction (its xmax is that transaction's id) and the number
-- is moved paused. So (1) never call this function inside a savepoint or an exception block: its row lock would then
-- carry the subtransaction's id, and the guard refuses the move (NUMBER_MOVE_REQUIRED); and (2) keep the order below:
-- the move's row locked first, the number updated, and only then the move's row updated to completed (the guard looks
-- for an approved move). This comment is outside the function, so its md5 doesn't change.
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
end $$;

create or replace function public.zella_number_move_cancel(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.number_moves; v_reason text;
begin
  if p_actor is null then raise exception 'NOT_ALLOWED'; end if;   -- fails closed: with no actor the check below would be null
  select * into m from public.number_moves where id = p_id for update;
  if m.id is null then raise exception 'NOT_FOUND'; end if;
  if m.prepared_by <> p_actor and not public.zella_platform_is_approver(p_actor) then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if m.status not in ('prepared', 'approved') then raise exception 'NOT_PENDING'; end if;
  update public.number_moves set status = 'cancelled', decided_by = coalesce(decided_by, p_actor), decided_at = coalesce(decided_at, now()),
         decision_reason = v_reason, hold_until = null
   where id = m.id returning * into m;
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_cancelled', 'number_move', m.id, b, null, jsonb_build_object('reason', v_reason))
    from unnest(array[m.from_business, m.to_business]) b;
  return jsonb_build_object('id', m.id, 'status', m.status);
end $$;

create or replace function public.zella_number_moves(p_actor uuid, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_approver boolean := public.zella_platform_is_approver(p_actor);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'number', '…' || right(m.e164, 4), 'status', m.status,
      'from_business_id', m.from_business, 'from_business_name', fb.name, 'to_business_id', m.to_business, 'to_business_name', tb.name,
      'reason', m.reason, 'consent_note', m.consent_note, 'consent_at', m.consent_at,
      'prepared_by_email', (select u.email from auth.users u where u.id = m.prepared_by),
      'decided_by_email', (select u.email from auth.users u where u.id = m.decided_by), 'decision_reason', m.decision_reason,
      'hold_until', m.hold_until, 'completed_at', m.completed_at, 'created_at', m.created_at,
      'can_decide', v_approver and m.status = 'prepared' and m.prepared_by <> p_actor,
      'can_complete', v_approver and m.status = 'approved' and m.hold_until <= now(),
      'can_cancel', m.status in ('prepared', 'approved') and (m.prepared_by = p_actor or v_approver)) order by m.created_at desc)
    from (select * from public.number_moves order by created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) m
    join public.businesses fb on fb.id = m.from_business join public.businesses tb on tb.id = m.to_business), '[]'::jsonb);
end $$;

revoke all on function public.zella_number_move_prepare(uuid, uuid, uuid, text, timestamptz, text), public.zella_number_move_decide(uuid, uuid, boolean, text),
  public.zella_number_move_complete(uuid, uuid), public.zella_number_move_cancel(uuid, uuid, text), public.zella_number_moves(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.zella_number_move_prepare(uuid, uuid, uuid, text, timestamptz, text), public.zella_number_move_decide(uuid, uuid, boolean, text),
  public.zella_number_move_complete(uuid, uuid), public.zella_number_move_cancel(uuid, uuid, text), public.zella_number_moves(uuid, integer)
  to service_role;

commit;
