-- Zella Voice: adding a number safely from the admin's business page (owner controls review P1 and W3; run a business
-- audit risk #1: "a number can be moved to another business silently").
-- Purpose: the business page shows "used of limit" from the plan, and the manual assign is a database rule: a number of
-- another business moves only with an explicit transfer reason, within the receiving plan's limit, audited in the same
-- transaction (TEN-5, COM-11, NN-1, NN-3, DB-13). Buying a number stays the order flow (zella_number_order_request,
-- the owner decides); nothing here calls a provider.
--   zella_admin_business_limits(business) (businesses.view): { business_id, subscription (a current one exists),
--     numbers: { used, limit, enforced, status, requested }, seats: { used, limit, enforced, status, pending_invitations } }.
--     used is what the enforcing rule counts (zella_usage_counts: active numbers; active members plus open non-owner
--     invitations). limit is the plan's (zella_plan_limits), null when no plan sets one (status no_limit; never
--     invented). enforced: a limit exists and a current subscription exists (zella_entitlement_allows allows anything
--     without one). status: no_limit | within | at_limit | over_limit. requested: open purchase orders for this business.
--   zella_admin_number_assign(business, e164, vapi id, label, number id, reason, transfer reason) (telephony.manage):
--     the edge action number_assign now calls this instead of writing the table. New number: added active (the plan
--     limit trigger and the release-order guard apply). Same business: an edit (e164, provider id, label). A number of
--     another business (found by id or by e164): TRANSFER_REASON_REQUIRED unless a transfer reason of 10 to 300
--     characters is given, and the business the operator saw as its current owner (p_expected_business: missing is
--     EXPECTED_OWNER_REQUIRED, another one is STALE; owner decision 4 Dec 2026); then it moves, still within the receiving plan's limit (PHONE_NUMBER_LIMIT_REACHED), and
--     telephony.number_transferred is written three times: each business gets its own side only (the number as it left,
--     moved out; or as it arrived, moved in), never the other business's id or the reasons, which its members can read;
--     the full record (both businesses, the reason and the transfer reason) is one platform-only row (business_id null;
--     NN-1, TEN-8; PR #169 review). Codes: NOT_ALLOWED, MFA_REQUIRED, INVALID_NUMBER,
--     NOT_FOUND, BUSINESS_CLOSED, ALREADY_ASSIGNED, TRANSFER_REASON_REQUIRED, PHONE_NUMBER_LIMIT_REACHED,
--     NUMBER_RELEASE_OPEN, NUMBER_IN_USE, REASON_TOO_LONG, EXPECTED_OWNER_REQUIRED, STALE. Answer { id, business_id, e164,
--     status, before, after,
--     transferred }.
--   zella_number_move_guard (trigger, before update of business_id on business_phone_numbers): a number changes business
--     only inside zella_admin_number_assign (a transaction-local marker naming that number), and only within the
--     receiving plan's limit. So the server key, a future edge action or a hand-written update can't move it silently.
--   zella_number_capacity_lock (trigger, before insert or update of status or business_id): an active number added,
--     switched on or moved in waits for a per-business lock first, so two changes at once can't both pass the
--     receiving plan's limit (zella_number_move_guard and the existing zella_phone_capacity_trg run after it).
-- Who: signed in platform admins with the permission and a two step sign in (zella_admin_require, zella_mfa_satisfied);
-- business members never pass; not callable signed out (SEC-5, SEC-6, SEC-9).
-- Version guard (DB-3): each function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Safe to run twice.
-- Verify: tests/admin_numbers/run.sh. Rollback: sql/rollback/zella_admin_numbers_rollback.sql (drops the two triggers and
-- the four functions; keeps every number and audit row). Deploy order: apply this, then owner-provision-business (its
-- number_assign answers NOT_INSTALLED until this is applied, and never falls back to the old direct write).
-- Needs the owner's approval before it is applied to production.
begin;

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_business_limits(uuid)": "8b574d059b9d843e65e05bb8626b6462",
    "public.zella_admin_number_assign(uuid,text,text,text,uuid,text,text,uuid)": "aabaafbab827f2333ea97ea8a5822d89",
    "public.zella_number_move_guard()": "c146de8f5f67a4d964aa0ccb9ce50be1",
    "public.zella_number_capacity_lock()": "1cb14ea15770e76aad34c7865774ae49"
  }';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_plan_limits(uuid)') is null or to_regprocedure('public.zella_usage_counts(uuid,timestamp with time zone,timestamp with time zone)') is null
     or to_regprocedure('public.zella_entitlement_allows(uuid,text,numeric)') is null or to_regprocedure('public.zella_current_subscription(uuid)') is null
     or to_regprocedure('public.zella_normalize_e164(text)') is null
     or to_regclass('public.business_phone_numbers') is null or to_regclass('public.number_orders') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_business_limits(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; v_limits jsonb; v_used jsonb; v_num_limit numeric; v_seat_limit numeric; v_requested int; v_pending int;
begin
  perform public.zella_admin_require('businesses.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  s := public.zella_current_subscription(p_business_id);
  v_limits := coalesce(public.zella_plan_limits(p_business_id), '{}'::jsonb);
  v_used := public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, date_trunc('month', now())),
                                      coalesce(s.current_period_end, date_trunc('month', now()) + interval '1 month'));
  v_num_limit := case when jsonb_typeof(v_limits -> 'phone_numbers') = 'number' then (v_limits ->> 'phone_numbers')::numeric end;
  v_seat_limit := case when jsonb_typeof(v_limits -> 'team_members') = 'number' then (v_limits ->> 'team_members')::numeric end;
  select count(*) into v_requested from public.number_orders o
   where o.business_id = p_business_id and o.kind = 'purchase' and o.status in ('requested', 'approved', 'placing', 'needs_check');
  select count(*) into v_pending from public.business_invitations i
   where i.business_id = p_business_id and i.status in ('pending', 'sent') and i.role <> 'owner';
  return jsonb_build_object(
    'business_id', p_business_id,
    'subscription', s.id is not null,
    'numbers', jsonb_build_object('used', (v_used ->> 'phone_numbers')::int, 'limit', v_num_limit,
       'enforced', v_num_limit is not null and s.id is not null, 'requested', v_requested,
       'status', case when v_num_limit is null then 'no_limit' when (v_used ->> 'phone_numbers')::numeric < v_num_limit then 'within'
                      when (v_used ->> 'phone_numbers')::numeric = v_num_limit then 'at_limit' else 'over_limit' end),
    'seats', jsonb_build_object('used', (v_used ->> 'team_members')::int, 'limit', v_seat_limit,
       'enforced', v_seat_limit is not null and s.id is not null, 'pending_invitations', v_pending,
       'status', case when v_seat_limit is null then 'no_limit' when (v_used ->> 'team_members')::numeric < v_seat_limit then 'within'
                      when (v_used ->> 'team_members')::numeric = v_seat_limit then 'at_limit' else 'over_limit' end));
end $$;

-- Capacity changes queue per receiving business: an active number added, switched on or moved in takes a lock on that
-- business until commit, before the limit checks run (this trigger's name sorts first, so it fires before
-- zella_number_move_guard and zella_phone_capacity_trg). Two changes at once can't both pass the plan limit.
create or replace function public.zella_number_capacity_lock()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'active' then
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_capacity:' || new.business_id::text, 0));
  end if;
  return new;
end $$;
drop trigger if exists zella_number_capacity_lock on public.business_phone_numbers;
create trigger zella_number_capacity_lock before insert or update of status, business_id on public.business_phone_numbers
  for each row execute function public.zella_number_capacity_lock();

-- A number changes business only through zella_admin_number_assign, and only within the receiving plan's limit.
create or replace function public.zella_number_move_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.business_id is not distinct from old.business_id then return new; end if;
  if coalesce(current_setting('zella.number_transfer', true), '') <> new.id::text then raise exception 'TRANSFER_REASON_REQUIRED'; end if;
  if new.status = 'active' and not public.zella_entitlement_allows(new.business_id, 'phone_numbers', 1) then
    raise exception 'PHONE_NUMBER_LIMIT_REACHED';
  end if;
  return new;
end $$;
drop trigger if exists zella_number_move_guard on public.business_phone_numbers;
create trigger zella_number_move_guard before update of business_id on public.business_phone_numbers
  for each row execute function public.zella_number_move_guard();

create or replace function public.zella_admin_number_assign(p_business_id uuid, p_e164 text, p_vapi_id text, p_label text,
                                                            p_number_id uuid, p_reason text, p_transfer_reason text,
                                                            p_expected_business uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_e text; b public.businesses; n public.business_phone_numbers; a public.business_phone_numbers;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), ''); v_tr text := btrim(coalesce(p_transfer_reason, ''));
  v_vapi text := nullif(btrim(coalesce(p_vapi_id, '')), ''); v_label text := nullif(left(btrim(coalesce(p_label, '')), 60), '');
  v_before jsonb; v_after jsonb;
begin
  v_actor := public.zella_admin_require('telephony.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(coalesce(v_reason, '')) > 300 or length(v_tr) > 300 then raise exception 'REASON_TOO_LONG'; end if;
  v_e := public.zella_normalize_e164(p_e164);
  if v_e is null or v_e !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'INVALID_NUMBER'; end if;
  select * into b from public.businesses where id = p_business_id;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if b.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  -- the same lock as zella_number_assign_guard and the order claim, for this number
  perform pg_advisory_xact_lock(hashtextextended('zella_number:' || v_e, 0));
  if p_number_id is not null then
    select * into n from public.business_phone_numbers where id = p_number_id for update;
    if n.id is null then raise exception 'NOT_FOUND'; end if;
  else
    select * into n from public.business_phone_numbers where e164 = v_e for update;
    if n.id is not null and n.business_id = p_business_id then raise exception 'ALREADY_ASSIGNED'; end if;
  end if;

  begin
    if n.id is null then
      insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, label, status)
      values (p_business_id, v_e, v_vapi, v_label, 'active') returning * into a;
    elsif n.business_id = p_business_id then
      update public.business_phone_numbers set e164 = v_e, vapi_phone_number_id = v_vapi, label = v_label where id = n.id returning * into a;
    else
      -- another business's number: only an explicit, audited transfer
      if length(v_tr) < 10 then raise exception 'TRANSFER_REASON_REQUIRED'; end if;
      -- the business the operator saw as the current owner (PR #169 review, owner decision 4 Dec 2026): another transfer
      -- in between makes it STALE, so a third business's calls never move by surprise
      if p_expected_business is null then raise exception 'EXPECTED_OWNER_REQUIRED'; end if;
      if n.business_id is distinct from p_expected_business then raise exception 'STALE'; end if;
      perform set_config('zella.number_transfer', n.id::text, true);
      update public.business_phone_numbers set business_id = p_business_id, e164 = v_e, vapi_phone_number_id = v_vapi, label = v_label
       where id = n.id returning * into a;
      perform set_config('zella.number_transfer', '', true);
    end if;
  exception when unique_violation then raise exception 'NUMBER_IN_USE';
  end;

  v_before := case when n.id is null then null else jsonb_build_object('business_id', n.business_id, 'e164', n.e164,
                'vapi_phone_number_id', n.vapi_phone_number_id, 'label', n.label, 'status', n.status) end;
  v_after := jsonb_build_object('business_id', a.business_id, 'e164', a.e164, 'vapi_phone_number_id', a.vapi_phone_number_id,
               'label', a.label, 'status', a.status);
  if n.id is not null and n.business_id <> p_business_id then
    -- each business's activity shows its own side only: never the other business's id or the reasons, which its members
    -- could read (NN-1, TEN-8; PR #169 review). The full record is one platform-only row (business_id null: no member
    -- policy reads it).
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (n.business_id, v_actor, 'telephony.number_transferred', 'phone_number', a.id,
            jsonb_build_object('e164', n.e164, 'vapi_phone_number_id', n.vapi_phone_number_id, 'label', n.label, 'status', n.status),
            jsonb_build_object('e164', n.e164, 'moved', 'out')),
           (p_business_id, v_actor, 'telephony.number_transferred', 'phone_number', a.id, null,
            jsonb_build_object('e164', a.e164, 'vapi_phone_number_id', a.vapi_phone_number_id, 'label', a.label, 'status', a.status, 'moved', 'in')),
           (null, v_actor, 'telephony.number_transferred', 'phone_number', a.id, v_before,
            v_after || jsonb_build_object('reason', v_reason, 'transfer_reason', v_tr));
  else
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, v_actor, 'telephony.number_assigned', 'phone_number', a.id, v_before, v_after || jsonb_build_object('reason', v_reason));
  end if;
  return jsonb_build_object('id', a.id, 'business_id', a.business_id, 'e164', a.e164, 'status', a.status,
                            'before', v_before, 'after', v_after, 'transferred', n.id is not null and n.business_id <> p_business_id);
end $$;

revoke all on function public.zella_number_move_guard(), public.zella_number_capacity_lock() from public, anon, authenticated;
revoke all on function public.zella_admin_business_limits(uuid), public.zella_admin_number_assign(uuid, text, text, text, uuid, text, text, uuid) from public, anon;
grant execute on function public.zella_admin_business_limits(uuid), public.zella_admin_number_assign(uuid, text, text, text, uuid, text, text, uuid)
  to authenticated, service_role;

commit;
