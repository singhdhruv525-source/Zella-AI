-- Zella Voice: the number and seat limits on the admin's business page (#169 rebuild R5, docs/admin/PR169_REBUILD_PLAN.md
-- item 1; rules ARC-7 one rule, TEN-3, TEN-7, SEC-7, SEC-9, UX-1).
-- Before this file only a business's members and admins with billing.view could read zella_plan_limit_state, the limits
-- the database enforces, and no admin screen showed them. An admin page that worked out its own count would drift from
-- the enforced rule (#169's count said "no limit" where the database refuses).
--   1. zella_plan_limit_state_read(business) (new, internal, nobody may run it directly): the body of
--      zella_plan_limit_state as sql/zella_extra_number_capacity.sql left it, without the caller check: status,
--      plan_version, team_seats { limit, used }, phone_numbers { limit, used } (paid extra numbers counted),
--      languages { limit, allowed }. A limit is null when none is enforced (no saved plan), never 0 for "unknown".
--   2. zella_plan_limit_state(business) (replaced, same caller check, same answer): checks the caller, then returns the
--      read above, so the members' read and the admin read are one rule.
--   3. zella_admin_business_limits(actor, business) (new, server only: the edge action business_detail, which checked
--      the admin's session and two step sign in; the database checks the admin again: businesses.view, NOT_ALLOWED;
--      NOT_FOUND for an unknown business): the read above plus business_id, team_seats.invitations (the open staff
--      invitations already counted in used), open_number_requests (purchase orders for this business still requested,
--      approved, being placed or needing a check) and open_invitations (pending or sent, the owner's included).
--      Read only; nothing is written or audited (opening the page is recorded as business.viewed by the edge).
--   4. Index number_orders_business_open_idx (business_id, open orders only), for the count above (DB-15).
-- Who can do what after it: members read their own business's limits as before; admins with businesses.view see the
-- same numbers on the business page; signed in and signed out callers can't run the admin read or the internal one.
-- Dependencies: sql/zella_plan_limits_closed.sql and sql/zella_extra_number_capacity.sql (built, not applied; apply them
-- first), sql/zella_number_orders.sql (applied).
-- Version guard (DB-3): zella_plan_limit_state must be sql/zella_extra_number_capacity.sql's version (archived first) or
-- this file's; each new function absent or exactly this file's; otherwise VERSION_MISMATCH and nothing changes. A re-run
-- with this file's version in place checks the archived original is exactly the paired one (stored md5 and md5 of its
-- text); an archive row left with the earlier version in place is refused, never overwritten. Read committed only,
-- under the zella_schema_change lock. Safe to run twice.
-- Deploy: this file, then owner-provision-business (business_detail reads the limits; before this file it reports them
-- as not available and the page says "Not known", never 0). Verify: tests/admin_business_limits/run.sh.
-- Rollback: sql/rollback/zella_admin_business_limits_rollback.sql (restores zella_plan_limit_state exactly from the
-- archive, drops the two new functions and the index; no row is touched). Needs the owner's approval before production
-- (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; d text; a record;
  known constant jsonb := '{
    "public.zella_plan_limit_state(uuid)": ["c7049449cbf85097b4f79cf5530d8c99", "a93c7738fe21e599efff25dc025a303c"]
  }';
  owned constant jsonb := '{
    "public.zella_plan_limit_state_read(uuid)": "e80cfe9581eee045222df9dde85e76a8",
    "public.zella_admin_business_limits(uuid,uuid)": "5729ee75dc28b9720279bc1d6b4349ba"
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.number_orders') is null
     or to_regprocedure('public.zella_extra_numbers_paid(uuid)') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_plan_limit_state(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_plan_limits_closed.sql and sql/zella_extra_number_capacity.sql first';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_admin_business_limits' and signature = s;
    if md5(d) = known -> s ->> 0 then
      -- an archive row left with the earlier version in place is refused, never overwritten or trusted
      if found then raise exception 'VERSION_MISMATCH: an archived copy of % from this file is already there, but the function is not this file''s version', s; end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_admin_business_limits', s, d, md5(d));
    elsif md5(d) = known -> s ->> 1 then
      -- already this file's: a re-run changes nothing, and only while the archived original is exactly the paired one
      if not found or a.definition_md5 is distinct from known -> s ->> 0 or md5(a.definition) is distinct from known -> s ->> 0 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or is not %', s, known -> s ->> 0;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
end $$;

-- 1. The enforced limits, with no caller check: only the two functions below call it.
create or replace function public.zella_plan_limit_state_read(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; s public.subscriptions; l jsonb; u jsonb; i jsonb; v_status text; v_seat numeric; v_num numeric;
begin
  b := public.zella_billing_plan_current(p_business_id);
  s := public.zella_current_subscription(p_business_id);
  l := public.zella_plan_limits(p_business_id);
  i := public.zella_language_plan_info(p_business_id);
  u := public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, date_trunc('month', now())),
                                 coalesce(s.current_period_end, date_trunc('month', now()) + interval '1 month'));
  v_status := case when b.id is not null then 'plan' when s.id is not null then 'shared_plan' else 'no_plan' end;
  -- the limit the database enforces, or null when none is (never a number that isn't enforced). A value is read as
  -- zella_entitlement_allows reads it, decimals included (a shared plan's JSON may say "2.0" or 3.5; CodeAnt on #688),
  -- and given as the whole number of seats or numbers it lets through (used + 1 <= limit: 3.5 lets 3 through)
  if v_status <> 'no_plan' and l ->> 'team_members' ~ '^\s*[0-9]{1,9}(\.[0-9]+)?\s*$' then v_seat := floor((l ->> 'team_members')::numeric);
  elsif v_status = 'plan' then v_seat := 0; end if;   -- a saved plan without a value refuses every seat
  if v_status <> 'no_plan' and l ->> 'phone_numbers' ~ '^\s*[0-9]{1,9}(\.[0-9]+)?\s*$' then v_num := floor((l ->> 'phone_numbers')::numeric + public.zella_extra_numbers_paid(p_business_id));
  elsif v_status = 'plan' then v_num := 0; end if;
  return jsonb_build_object('status', v_status, 'plan_version', b.version,
    'team_seats', jsonb_build_object('limit', v_seat, 'used', coalesce((u ->> 'team_members')::int, 0)),
    'phone_numbers', jsonb_build_object('limit', v_num, 'used', coalesce((u ->> 'phone_numbers')::int, 0)),
    'languages', jsonb_build_object('limit', (i ->> 'allowance')::int, 'allowed', i -> 'plan_languages'));
end $$;
revoke all on function public.zella_plan_limit_state_read(uuid) from public, anon, authenticated, service_role;

-- 2. The members' read: the same caller check as before, then the one rule.
create or replace function public.zella_plan_limit_state(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not (public.zella_has_role(p_business_id, array['owner','admin','manager','staff','viewer'])
                                or public.zella_admin_can('billing.view')) then raise exception 'NOT_ALLOWED'; end if;
  return public.zella_plan_limit_state_read(p_business_id);
end $$;

-- 3. The admin business page's read (server only; the admin is checked again here).
create or replace function public.zella_admin_business_limits(p_actor uuid, p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business) then raise exception 'NOT_FOUND'; end if;
  v := public.zella_plan_limit_state_read(p_business);
  return v || jsonb_build_object(
    'business_id', p_business,
    'team_seats', (v -> 'team_seats') || jsonb_build_object('invitations',
      (select count(*) from public.business_invitations where business_id = p_business and status in ('pending', 'sent') and role <> 'owner')),
    'open_number_requests', (select count(*) from public.number_orders where business_id = p_business and kind = 'purchase'
                              and status in ('requested', 'approved', 'placing', 'needs_check')),
    -- an invitation past its expiry stays pending or sent until cleanup but can't be accepted: not open (CodeAnt
    -- nitpick on #688). The seats keep counting it, as zella_usage_counts does, so the seat figures match what is enforced
    'open_invitations', (select count(*) from public.business_invitations where business_id = p_business and status in ('pending', 'sent')
                           and (expires_at is null or expires_at > now())));
end $$;
revoke all on function public.zella_admin_business_limits(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_admin_business_limits(uuid, uuid) to service_role;

-- 4. The open orders of one business are counted from an index.
create index if not exists number_orders_business_open_idx on public.number_orders (business_id)
  where status in ('requested', 'approved', 'placing', 'needs_check');

-- every function this file makes or replaces must now be exactly this file's
do $$
declare s text; known constant jsonb := '{
    "public.zella_plan_limit_state(uuid)": "a93c7738fe21e599efff25dc025a303c",
    "public.zella_plan_limit_state_read(uuid)": "e80cfe9581eee045222df9dde85e76a8",
    "public.zella_admin_business_limits(uuid,uuid)": "5729ee75dc28b9720279bc1d6b4349ba"
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
