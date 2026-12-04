-- Zella Voice: preview and claim share ten rejected offer code attempts per business in a rolling hour.
-- Depends on the offer RPCs from the baseline and source-tagged claim rejections from zella_review_sql_fixes.
-- Owner/admin preview and owner-only claim keep their existing grants. Claims without a code do not use the limit.
-- Verify in isolation with tests/offer_code_attempts/run.sh.
-- Roll back with sql/rollback/zella_offer_code_attempts_rollback.sql.
-- WHY (CodeRabbit security fix, PR #219; SEC-12): production's preview (zella_offer_check_code) stopped after 10 rejected
-- codes an hour, but claiming with a code (zella_offer_claim) had no limit, so codes could be guessed through claims,
-- and two requests at once could both pass the preview's count. Both now use one helper under one lock (ARC-7).
-- VERSION GUARD (DB-3): production's md5s (preview f0d8cf10d922fd242839fecf566b05e4, claim
-- a41d5ac3b9f97869574860948e97110d) or this file's; the helper absent or this file's. Otherwise VERSION_MISMATCH.
-- SAFE TO RUN TWICE (DB-2). Errors are stable reasons (too_many_attempts, DB-12) with the existing words.

begin;

do $$
declare
  v_preview text := md5(pg_get_functiondef('public.zella_offer_check_code(uuid,text)'::regprocedure));
  v_claim text := md5(pg_get_functiondef('public.zella_offer_claim(uuid,uuid,text,text)'::regprocedure));
  v_helper regprocedure := to_regprocedure('public.zella_offer_code_attempt_allowed(uuid)');
begin
  if v_preview not in ('f0d8cf10d922fd242839fecf566b05e4', '69ea9b455fbc95fb0c0e890ed6fda3df')
     or v_claim not in ('a41d5ac3b9f97869574860948e97110d', '18ca82b1bac84251656a3642daa27ce2')
     or (v_helper is not null and md5(pg_get_functiondef(v_helper)) <> '3dbf027a4e176e1cf2311f0b69094350') then
    raise exception 'VERSION_MISMATCH: offer code preview or claim has an unexpected definition';
  end if;
end $$;

-- The lock is held until the RPC commits its rejection (or a successful claim).
-- Keep it separate from the bigint locks on caller-supplied idempotency keys.
create or replace function public.zella_offer_code_attempt_allowed(p_business_id uuid)
returns boolean
language plpgsql
volatile
set search_path = ''
as $function$
begin
  -- The count must see rejections committed while this request waited for the lock.
  if current_setting('transaction_isolation') not in ('read committed', 'read uncommitted') then
    raise exception 'Offer code requests require read committed isolation' using errcode = '40001';
  end if;
  perform pg_advisory_xact_lock(hashtext('zella_offer_code_attempt'), hashtext(p_business_id::text));
  return (select count(*) < 10 from public.offer_events
          where business_id = p_business_id and created_at > now() - interval '1 hour'
            and (kind = 'code_rejected' or (kind = 'claim_rejected' and detail ->> 'source' = 'code')));
end
$function$;

revoke all on function public.zella_offer_code_attempt_allowed(uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.zella_offer_check_code(p_business_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare o public.offers; v_reason text;
begin
  if auth.uid() is null or not public.zella_has_role(p_business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_offer_code_attempt_allowed(p_business_id) then return jsonb_build_object('ok', false, 'reason', 'too_many_attempts', 'message', public.zella_offer_reason_text('too_many_attempts')); end if;
  o := public.zella_offer_find_code(left(coalesce(p_code, ''), 60));
  if o.id is null then v_reason := 'not_found';
  elsif o.status = 'paused' then v_reason := 'paused';
  elsif o.status in ('expired', 'archived') or o.ends_at <= now() then v_reason := 'expired';
  elsif o.status <> 'active' or o.starts_at > now() then v_reason := 'not_found';
  elsif not ('dashboard' = any (o.channels)) then v_reason := 'not_found';
  elsif not public.zella_offer_is_eligible(o, p_business_id) then v_reason := 'not_eligible';
  end if;
  if v_reason is not null then
    insert into public.offer_events (offer_id, business_id, kind, actor, detail)
    values (case when v_reason <> 'not_found' then o.id end, p_business_id, 'code_rejected', auth.uid(), jsonb_build_object('reason', v_reason));
    return jsonb_build_object('ok', false, 'reason', v_reason, 'message', public.zella_offer_reason_text(v_reason));
  end if;
  return jsonb_build_object('ok', true, 'offer', jsonb_build_object('id', o.id, 'name', o.name, 'description', o.description,
    'summary', public.zella_offer_summary(o), 'ends_at', o.ends_at, 'timezone', o.timezone));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_offer_claim(p_business_id uuid, p_offer_id uuid, p_code text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare o public.offers; v_res jsonb; v_previous public.offer_redemptions; v_source text := case when nullif(btrim(p_code), '') is not null then 'code' else 'dashboard' end;
begin
  if auth.uid() is null or not public.zella_has_role(p_business_id, array['owner']) then raise exception 'OWNER_ONLY'; end if;
  if v_source = 'code' then
    if not public.zella_offer_code_attempt_allowed(p_business_id) then
      return jsonb_build_object('ok', false, 'reason', 'too_many_attempts', 'message', public.zella_offer_reason_text('too_many_attempts'));
    end if;
    -- Apply the redemption table's key length limits before looking at the code.
    if p_idempotency_key is null or length(p_idempotency_key) < 8 then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
    if length(p_idempotency_key) > 120 then raise exception 'IDEMPOTENCY_KEY_TOO_LONG'; end if;
    -- Use the core's key lock so incompatible replays do not throw a code-dependent
    -- error that would roll back the rejection. A replay of the same claim still works.
    perform pg_advisory_xact_lock(hashtextextended(p_idempotency_key, 0));
    select * into v_previous from public.offer_redemptions where idempotency_key = p_idempotency_key;
    o := public.zella_offer_find_code(left(p_code, 60));
    if o.id is null or (p_offer_id is not null and o.id <> p_offer_id)
       or (v_previous.id is not null and (v_previous.offer_id <> o.id or v_previous.business_id <> p_business_id)) then
      insert into public.offer_events (business_id, kind, actor, detail)
      values (p_business_id, 'code_rejected', auth.uid(), jsonb_build_object('reason', 'not_found'));
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', public.zella_offer_reason_text('not_found'));
    end if;
  else
    o.id := p_offer_id;
  end if;
  v_res := public.zella_offer_redeem_core(o.id, p_business_id, v_source, p_idempotency_key);
  return v_res || case when v_res ? 'reason' then jsonb_build_object('message', public.zella_offer_reason_text(v_res ->> 'reason')) else '{}'::jsonb end;
end $function$;

commit;
