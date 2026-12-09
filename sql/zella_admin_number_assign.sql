-- Zella Voice: assigning a number is a database rule, and only an approved number move changes a number's business
-- (#169 rebuild R4, docs/admin/PR169_REBUILD_PLAN.md; run a business audit risk #1 "a number can be moved to another
-- business silently"; rules ARC-2, NN-6, TEN-5, TEN-11, COM-11, DB-13).
-- Before this file the edge action number_assign wrote business_phone_numbers directly and audited afterwards, and
-- nothing in the database stopped a direct write (the server key, a future action, a hand-written update) from moving a
-- number to another business. Number moves (sql/zella_number_moves.sql, AA14: consent, the owner or the partner
-- approves, a 24 hour hold) are the only way a number changes business.
--   1. zella_admin_number_assign(actor, business, e164, vapi id, label, number id, reason, ip, user agent): server only (the edge
--      action number_assign, which checked the admin's session; the database checks the admin again: telephony.manage,
--      NOT_ALLOWED). A new number is added active to the business (the plan limit and the open-release guard still
--      apply: PHONE_NUMBER_LIMIT_REACHED, NUMBER_RELEASE_OPEN). With a number id, an edit of that number within its
--      own business: its label, and a first voice provider id (a label or voice id left out, or blank, keeps the saved
--      one); the number and a saved voice id never change in place
--      (PHONE_ROUTING_ID_IMMUTABLE; sql/zella_phone_routing_identity.sql, #263). A number of another business, by id or by number, is never moved
--      here: NUMBER_MOVE_REQUIRED. A number the business already has is ALREADY_ASSIGNED. It holds the number (the same
--      advisory lock as zella_number_assign_guard and the order claim), so two changes to one number run one at a time.
--      It locks the business's row (FOR SHARE) before checking it, so a cancellation that commits meanwhile is waited for
--      and seen (BUSINESS_CLOSED). A suspended business is refused as zella_register_phone_number refuses it
--      (BUSINESS_NOT_AVAILABLE; its numbers are never routed; CodeAnt Major on #607). Lock order: the business row, the number's lock, the number's row, the capacity lock.
--      Audit telephony.number_assigned on that business (before and after, the reason) in the same transaction.
--      Every text is trimmed only, never cut: a reason over 300 characters, a voice provider number ID over 100 or a
--      label over 60 is refused, and so is a reason under 3 characters (REASON_REQUIRED). The audit row keeps the
--      request's IP address and user agent, which the edge passes (p_ip, p_user_agent; an address that isn't one is left
--      out). Codes: NOT_ALLOWED, INVALID_NUMBER, NOT_FOUND, BUSINESS_CLOSED, BUSINESS_NOT_AVAILABLE, REASON_REQUIRED, REASON_TOO_LONG,
--      PHONE_ID_TOO_LONG, LABEL_TOO_LONG, ALREADY_ASSIGNED,
--      NUMBER_MOVE_REQUIRED, NUMBER_IN_USE, PHONE_ROUTING_ID_IMMUTABLE, and the triggers' codes. Answer { id, business_id, e164, status, before, after }.
--   2. Trigger zella_number_move_guard (before update of business_id on business_phone_numbers): a number changes
--      business only as an approved number move whose hold has ended, from the business it is leaving to the one named,
--      finished by zella_number_move_complete: the move's row locked by the same transaction, and the number moved
--      paused. Anything else is NUMBER_MOVE_REQUIRED, with the server key and for a direct update by the database owner
--      too, also after the hold has ended. Not covered: the database owner locking the move's row first, or switching
--      the trigger off (direct database access can bypass any trigger).
--   3. Trigger zella_number_capacity_lock (before insert or update of status, business_id): an active number added,
--      switched on or moved in first takes a lock on the receiving business until commit, so two changes at once can't
--      both pass the plan limit (zella_phone_capacity_trg runs after it: trigger names sort in that order).
--   4. Trigger zella_number_release_order_lock (before insert, or update of kind, status or e164, on number_orders; CodeAnt
--      Major on #607; an update that makes a release order open is checked too, CodeAnt on #607, 9 Dec): an open release
--      order takes the number's lock (the same as the assign and zella_number_assign_guard) and checks again that the
--      number isn't one of ours (RELEASE_IN_USE, as zella_number_order_request says). The request checks that without
--      the lock, so one made while an assign of that number was open passed and both committed, leaving the number
--      assigned with an open release order; now it waits for the assign and is refused. The other order was already
--      safe: an assign waits for a release request holding the lock, then sees it (NUMBER_RELEASE_OPEN).
-- Who can do what after it: telephony.manage admins assign and edit through the edge; only the owner or the partner
-- complete a number move; signed in and signed out callers can't run the function (SEC-7).
-- Dependencies: sql/zella_number_orders.sql (applied), sql/zella_number_moves.sql, sql/zella_phone_routing_identity.sql
-- (#263) and sql/zella_released_number_moves.sql (#266) (built, not applied; apply them first). #263's and #266's guards
-- must be enabled and exactly their versions (VERSION_MISMATCH otherwise): #263 refuses a business change by the server
-- key or a signed-in session outside a database function, so an approved move is only finished by
-- zella_number_move_complete; #266 refuses a released number or phone ID for another business (delete and insert).
-- Version guard (DB-3): each new function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Lock: its triggers wait at most 2 seconds for business_phone_numbers (lock_timeout, AI-12: inbound calls read it); a
-- re-run never waits behind a reader (CREATE OR REPLACE TRIGGER). The rollback's drops wait at most 2 seconds too.
-- Deploy: this file first, then owner-provision-business (its number_assign calls the function and answers that it needs
-- the update until it is applied; it never falls back to a direct write). Verify: tests/admin_number_assign/run.sh.
-- Rollback: sql/rollback/zella_admin_number_assign_rollback.sql (drops the three triggers and four functions; keeps every
-- number and audit row; deploy the previous edge function first). Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; t text;
  owned constant jsonb := '{
    "public.zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text)": "4a287ef28b95ca174d76eb210c353547",
    "public.zella_number_move_guard_trg()": "016602efff006100429ab9107e01f585",
    "public.zella_number_capacity_lock_trg()": "d5267540c849e1f78d448016242c401a",
    "public.zella_number_release_order_lock_trg()": "60915e9b3ec80d31f90109fd61f49aaa"
  }';
begin
  if to_regclass('public.business_phone_numbers') is null or to_regclass('public.number_orders') is null or to_regclass('public.number_moves') is null
     or to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regprocedure('public.zella_normalize_e164(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_number_orders.sql, sql/zella_number_moves.sql)';
  end if;
  -- #263 and #266, enabled and exactly their versions (owner decision 6 Dec 2026, ARC-7; CodeAnt P2 on #607): #263 refuses a
  -- business change by the server key or a signed-in session outside a database function, so an approved move is only
  -- finished by zella_number_move_complete; #266 records every release, so a delete and insert for another business is
  -- refused. This file's guard covers neither, so it never runs without them. And the assign guard of
  -- sql/zella_number_orders.sql (zella_number_assign_guard, applied), enabled and exactly its version: the assign relies
  -- on it to refuse a number with an open release order (NUMBER_RELEASE_OPEN), so a missing, disabled or changed one
  -- stops this file (CodeAnt on #607).
  for s, t in select * from jsonb_each_text('{
      "public.zella_phone_routing_identity_guard()": "c65bb7d1ee170217a6c6a45e946dcc06",
      "public.zella_released_number_record()": "8cae8b01a021f90f4c590c608384f9f0",
      "public.zella_released_number_guard()": "cd6e3cdc901f1cc704d376b08e24c759",
      "public.zella_released_number_record_all()": "693a25c99e5ce702467f2ca4d4f3c8a1",
      "public.zella_number_assign_guard()": "d7a31838b195ac243da4247adb4caca1"}') loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(to_regprocedure(s))) <> t then
      raise exception 'VERSION_MISMATCH: apply sql/zella_phone_routing_identity.sql and sql/zella_released_number_moves.sql first, and keep the assign guard of sql/zella_number_orders.sql as applied (% must be their version)', s;
    end if;
  end loop;
  for s, t in select * from jsonb_each_text('{
      "zella_phone_routing_identity_guard": "3538d8f46f5ea4b559fa3412d6cdbf7d",
      "zella_released_number_record": "b373e7b0b13c59af929671b83013111b",
      "zella_released_number_guard": "e1bf404269ea044f000a0c873dee4959",
      "zella_released_number_record_all": "b220002d44716a044438ce26f09af230",
      "zella_number_assign_guard": "ff7ffb9dbcaed99b37ab3e8b054dc6b2"}') loop
    if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = s
                     and tgenabled = 'O' and md5(pg_get_triggerdef(oid)) = t) then
      raise exception 'VERSION_MISMATCH: apply sql/zella_phone_routing_identity.sql and sql/zella_released_number_moves.sql first, and keep the assign guard of sql/zella_number_orders.sql as applied (the % trigger must be enabled and their version)', s;
    end if;
  end loop;
  -- the plan limit itself is zella_phone_capacity_trg's (this file's capacity lock only makes two changes to one business
  -- wait for each other, so both are counted): its function and trigger, enabled and exactly one of the known pairs,
  -- production's (counts a number switched on) or sql/zella_plan_limits_closed.sql's (also a number moved in), on main or
  -- as #288 rebuilds it (its own per-business lock added; the trigger the same), which deploy-order.txt applies before
  -- this file; a missing, disabled or other version stops this file (CodeAnt on #607)
  if not exists (select 1 from pg_trigger g where g.tgrelid = 'public.business_phone_numbers'::regclass and g.tgname = 'zella_phone_capacity_trg'
                   and g.tgenabled = 'O' and to_regprocedure('public.zella_phone_capacity_trg()') is not null
                   and (md5(pg_get_functiondef('public.zella_phone_capacity_trg()'::regprocedure)), md5(pg_get_triggerdef(g.oid))) in
                       (('af9b2976f9d865cc43f84f71df349d81', '83d473033e7b686646d40eb5f6065854'),
                        ('67edf31ddc3fba7f23bdd8e32aca42bd', 'dc124c3ee8d1faaefded91e2e6358cf0'),
                        ('f68cdceb46e3e92ee5dbe2f63d95f133', 'dc124c3ee8d1faaefded91e2e6358cf0'))) then
    raise exception 'VERSION_MISMATCH: the plan limit trigger zella_phone_capacity_trg must be enabled and production''s version or sql/zella_plan_limits_closed.sql''s';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
  -- each trigger of this file's name exactly as this file makes it (md5 of pg_get_triggerdef) and switched on, or absent;
  -- a differently defined one is refused, never dropped and replaced below (CodeAnt nitpick on #607; as the rollback)
  for s, t in select * from jsonb_each_text('{
      "zella_number_capacity_lock": "10ea7c91daaf52137b2b6c57cbcf002d",
      "zella_number_move_guard": "fb0702135a9a07164b34076bc667c8e9"}') loop
    if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = s
                 and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> t)) then
      raise exception 'VERSION_MISMATCH: a different % trigger already exists', s;
    end if;
  end loop;
  if exists (select 1 from pg_trigger where tgrelid = 'public.number_orders'::regclass and tgname = 'zella_number_release_order_lock'
               and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> '8a9de86173077b73a1d701efa8d8f881')) then
    raise exception 'VERSION_MISMATCH: a different zella_number_release_order_lock trigger already exists';
  end if;
end $$;

-- An active number added, switched on or moved in waits for a per-business lock first (this trigger's name sorts before
-- zella_number_move_guard and zella_phone_capacity_trg), so two changes at once can't both pass the plan limit.
create or replace function public.zella_number_capacity_lock_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'active' then
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_capacity:' || new.business_id::text, 0));
  end if;
  return new;
end $$;
-- the triggers wait at most 2 seconds for their lock on business_phone_numbers, which zella_business_for_number reads
-- to route every inbound call (AI-12; the voice path value, as zella_form_lead_match): a lock timeout stops the file and
-- nothing changes. CREATE OR REPLACE TRIGGER takes share row exclusive, so a re-run never waits behind a reader (DROP
-- TRIGGER took access exclusive; backend review of #607).
set local lock_timeout = '2s';
create or replace trigger zella_number_capacity_lock before insert or update of status, business_id on public.business_phone_numbers
  for each row execute function public.zella_number_capacity_lock_trg();

-- A number changes business only as an approved number move whose hold has ended, finished by
-- zella_number_move_complete: that function locks the move's row (FOR UPDATE) in its own transaction and then moves the
-- number paused. The guard asks for both: the move's row locked by this very transaction (its xmax is this
-- transaction's id) and the number paused. So a direct update, the database owner's too (#263 lets the owner through),
-- is refused even once the hold has ended (CodeAnt on #607). What it can't stop: a session that first locks the move's
-- row itself and then moves the number paused, or that switches the trigger off; only the owner's direct database
-- access can do either, and the supported path stays zella_number_move_complete. Two rules follow for that function
-- (also written above it in sql/zella_number_moves.sql): it must never run inside a savepoint or an exception block (its
-- row lock would carry the subtransaction's id, so this guard refuses: NUMBER_MOVE_REQUIRED), and it must update the
-- move's row only after the number (this guard looks for an approved move).
create or replace function public.zella_number_move_guard_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.business_id is not distinct from old.business_id then return new; end if;
  if new.status is distinct from 'paused' or not exists (select 1 from public.number_moves m
                  where m.phone_number_id = new.id and m.status = 'approved' and m.hold_until <= now()
                    and m.from_business = old.business_id and m.to_business = new.business_id
                    and m.xmax = pg_current_xact_id()::xid) then
    raise exception 'NUMBER_MOVE_REQUIRED';
  end if;
  return new;
end $$;
create or replace trigger zella_number_move_guard before update of business_id on public.business_phone_numbers
  for each row execute function public.zella_number_move_guard_trg();

create or replace function public.zella_admin_number_assign(p_actor uuid, p_business uuid, p_e164 text, p_vapi_id text, p_label text,
                                                            p_number uuid, p_reason text, p_ip text default null, p_user_agent text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_e text; b public.businesses; n public.business_phone_numbers; a public.business_phone_numbers;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_vapi text := nullif(btrim(coalesce(p_vapi_id, '')), ''); v_label text := nullif(btrim(coalesce(p_label, '')), '');
  v_before jsonb; v_after jsonb; v_ip inet;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'telephony.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  -- a reason of at least 3 characters, as the other privileged number actions ask (CodeAnt nitpick on #607)
  if length(coalesce(v_reason, '')) < 3 then raise exception 'REASON_REQUIRED'; end if;
  if length(coalesce(v_reason, '')) > 300 then raise exception 'REASON_TOO_LONG'; end if;
  -- the request's origin for the audit row, as the edge's own audit rows keep it (CodeAnt nitpick on #607): an address
  -- that isn't one is left out, never refused
  begin v_ip := nullif(btrim(coalesce(p_ip, '')), '')::inet; exception when others then v_ip := null; end;
  -- refused, never cut short: a cut voice ID would be a wrong ID (CodeAnt on #607)
  if length(coalesce(v_vapi, '')) > 100 then raise exception 'PHONE_ID_TOO_LONG'; end if;
  if length(coalesce(v_label, '')) > 60 then raise exception 'LABEL_TOO_LONG'; end if;
  v_e := public.zella_normalize_e164(p_e164);
  if v_e is null or v_e !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'INVALID_NUMBER'; end if;
  -- the business's row first, FOR SHARE until commit (CodeAnt on #607): a cancellation updates cancelled_at, which takes
  -- the row's FOR NO KEY UPDATE lock, so this waits for one in flight and then reads it committed, and a cancellation
  -- that starts later waits for this assign (FOR KEY SHARE would not wait for it). Lock order, the same on every path
  -- here: this business row, then the number's lock, then the number's row, then the business's capacity lock (trigger)
  select * into b from public.businesses where id = p_business for share;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if b.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  -- a suspended business is refused as zella_register_phone_number refuses it (BUSINESS_NOT_AVAILABLE): its numbers are
  -- never routed (zella_business_for_number), so a new or edited one would be an active number that answers nothing
  -- (CodeAnt Major on #607). Read under the same FOR SHARE, so a suspension in flight is waited for, as a cancellation
  if b.suspended_at is not null then raise exception 'BUSINESS_NOT_AVAILABLE'; end if;
  -- the same lock as zella_number_assign_guard and the order claim, for this number
  perform pg_advisory_xact_lock(hashtextextended('zella_number:' || v_e, 0));
  if p_number is not null then
    select * into n from public.business_phone_numbers where id = p_number for update;
    if n.id is null then raise exception 'NOT_FOUND'; end if;
  else
    select * into n from public.business_phone_numbers where e164 = v_e for update;
    if n.id is not null and n.business_id = p_business then raise exception 'ALREADY_ASSIGNED'; end if;
  end if;
  -- another business's number moves only through a number move (consent, an owner's approval, a 24 hour hold)
  if n.id is not null and n.business_id <> p_business then raise exception 'NUMBER_MOVE_REQUIRED'; end if;
  begin
    if n.id is null then
      insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, label, status)
      values (p_business, v_e, v_vapi, v_label, 'active') returning * into a;
    else
      -- the routing identity never changes in place (sql/zella_phone_routing_identity.sql, #263): an edit keeps the
      -- number and a saved voice provider id, and sets only the label and a first voice link; an id left out keeps the
      -- saved one (CodeAnt P2 on #607), and so does a label left out (backend review of #607)
      if v_e <> n.e164 or (n.vapi_phone_number_id is not null and v_vapi is not null and v_vapi <> n.vapi_phone_number_id) then
        raise exception 'PHONE_ROUTING_ID_IMMUTABLE';
      end if;
      update public.business_phone_numbers set vapi_phone_number_id = coalesce(n.vapi_phone_number_id, v_vapi), label = coalesce(v_label, n.label)
       where id = n.id and business_id = p_business returning * into a;
    end if;
  exception when unique_violation then raise exception 'NUMBER_IN_USE';
  end;
  v_before := case when n.id is null then null else jsonb_build_object('e164', n.e164, 'vapi_phone_number_id', n.vapi_phone_number_id,
                'label', n.label, 'status', n.status) end;
  v_after := jsonb_build_object('e164', a.e164, 'vapi_phone_number_id', a.vapi_phone_number_id, 'label', a.label, 'status', a.status);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data, ip_address, user_agent)
  values (p_business, p_actor, 'telephony.number_assigned', 'phone_number', a.id, v_before, v_after || jsonb_build_object('reason', v_reason),
          v_ip, left(nullif(btrim(coalesce(p_user_agent, '')), ''), 300));
  return jsonb_build_object('id', a.id, 'business_id', a.business_id, 'e164', a.e164, 'status', a.status, 'before', v_before, 'after', v_after);
end $$;

-- An open release order takes the number's lock and looks again (CodeAnt Major on #607): see item 4 of the header.
-- number_orders is not read on the call path; its trigger is replaced in place all the same (create or replace).
create or replace function public.zella_number_release_order_lock_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- an insert, or an update that makes it an open release order (reopened, or moved to another number; CodeAnt on #607)
  if new.kind = 'release' and new.status in ('requested', 'approved', 'placing', 'needs_check')
     and (tg_op = 'INSERT' or old.kind <> 'release' or old.status not in ('requested', 'approved', 'placing', 'needs_check')
          or old.e164 <> new.e164) then
    perform pg_advisory_xact_lock(hashtextextended('zella_number:' || new.e164, 0));
    -- its own statement after the lock: sees an assign that committed while this waited (read committed)
    if exists (select 1 from public.business_phone_numbers where e164 = new.e164) then raise exception 'RELEASE_IN_USE'; end if;
  end if;
  return new;
end $$;
create or replace trigger zella_number_release_order_lock before insert or update of kind, status, e164 on public.number_orders
  for each row execute function public.zella_number_release_order_lock_trg();

revoke all on function public.zella_number_move_guard_trg(), public.zella_number_capacity_lock_trg(), public.zella_number_release_order_lock_trg() from public, anon, authenticated;
revoke all on function public.zella_admin_number_assign(uuid, uuid, text, text, text, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.zella_admin_number_assign(uuid, uuid, text, text, text, uuid, text, text, text) to service_role;

commit;
