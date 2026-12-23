-- The "Continue my plan" email link decides in the database (backend check 13 Dec 2026, item 5; ARC-2, ARC-3, NN-6).
-- Safe to run twice; refuses an unexpected function body. Rollback: sql/rollback/zella_continue_plan_link_rollback.sql
-- (run it only after the previous continue-plan function is back: that version doesn't call this function).
-- Verify: tests/continue_plan_link/run.sh on an ISOLATED copy of production (tests/lib/build_live.sh). Never production.
-- WHY: the continue-plan edge function read the business with the server key, compared the cancellation date itself,
-- updated businesses directly and then inserted the audit row separately, so a failed audit insert left the change
-- without its record, and a rule changed in SQL would not reach this path. Now one server-only function does it in one
-- transaction: the lookup, every check, the update (only if the cancellation is still the one the link was for) and
-- the audit row. The Stripe sync is unchanged: it is a trigger on businesses (zella_stripe_cancel.sql).
-- NEW: public.zella_continue_plan_link(p_business_id uuid, p_cancel_at timestamptz, p_continue boolean, p_user_agent text)
--   returns jsonb {status, businessName?, cancelAt?, timeZone?}. status: invalid (no such business), ended (already
--   cancelled, or its cancellation date has passed and the cancellation job hasn't run yet), already_continued
--   (nothing scheduled, or another request continued it first), outdated (a newer
--   cancellation than the link's), scheduled (preview), continued.
-- WHO CAN DO WHAT AFTER: only the service role calls it (the edge function, after it has checked the signed link and the
-- rate limits). anon and signed-in users can't. Nothing else changes.
-- VERSION GUARD (DB-3): the function must not exist yet, or have exactly this file's body (e411a69f97a62109d87795cac010bdb8).
-- VERIFY: select md5(prosrc) from pg_proc where oid = 'public.zella_continue_plan_link(uuid,timestamptz,boolean,text)'::regprocedure;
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
  select md5(prosrc) into v from pg_proc where oid = to_regprocedure('public.zella_continue_plan_link(uuid,timestamptz,boolean,text)');
  -- e411a69f…: this file's first version (never applied to production), replaced; 28f75322…: this version (a second run)
  if v is not null and v not in ('e411a69f97a62109d87795cac010bdb8', '28f75322ed799271950c270092454639') then raise exception 'VERSION_MISMATCH: public.zella_continue_plan_link'; end if;
end $$;

create or replace function public.zella_continue_plan_link(p_business_id uuid, p_cancel_at timestamptz, p_continue boolean,
  p_user_agent text default null) returns jsonb
language plpgsql security definer set search_path = public as $f$
declare
  b record;
begin
  if p_business_id is null or p_cancel_at is null or p_continue is null then raise exception 'BAD_INPUT'; end if;
  -- the row is locked when continuing, so the checks and the update see the same cancellation
  if p_continue then
    select id, name, cancel_at, cancelled_at, timezone into b from businesses where id = p_business_id for update;
  else
    select id, name, cancel_at, cancelled_at, timezone into b from businesses where id = p_business_id;
  end if;
  if not found then return jsonb_build_object('status', 'invalid'); end if;
  if b.cancelled_at is not null then return jsonb_build_object('status', 'ended', 'businessName', b.name); end if;
  if b.cancel_at is null then return jsonb_build_object('status', 'already_continued', 'businessName', b.name); end if;
  if b.cancel_at <> p_cancel_at then return jsonb_build_object('status', 'outdated', 'businessName', b.name); end if;
  -- the date has passed: the plan has ended even if the cancellation job hasn't run yet (Stripe ended it already)
  -- clock_timestamp(), not now(): now() is when the call started, which can be before a wait for the row lock
  if b.cancel_at <= clock_timestamp() then return jsonb_build_object('status', 'ended', 'businessName', b.name); end if;
  if not p_continue then
    -- the business's zone, so the page says the end on the business's clock and names it
    return jsonb_build_object('status', 'scheduled', 'businessName', b.name, 'cancelAt', b.cancel_at, 'timeZone', b.timezone);
  end if;
  update businesses set cancel_at = null, cancel_requested_at = null, cancellation_reason = null, updated_at = now()
   where id = b.id;
  -- the record of the change, in the same transaction: no change without its audit row (DB-13)
  insert into audit_logs (action, business_id, entity_type, entity_id, old_data, new_data, user_agent)
  values ('business.continued_by_owner', b.id, 'business', b.id, jsonb_build_object('cancel_at', b.cancel_at),
          jsonb_build_object('via', 'continue-plan email link'), left(p_user_agent, 300));
  return jsonb_build_object('status', 'continued', 'businessName', b.name);
end $f$;

revoke all on function public.zella_continue_plan_link(uuid, timestamptz, boolean, text) from public, anon, authenticated;
grant execute on function public.zella_continue_plan_link(uuid, timestamptz, boolean, text) to service_role;
commit;
