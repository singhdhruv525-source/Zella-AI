-- Restore the exact previous offer RPC definitions. Keep offer events and redemptions for audit.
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

CREATE OR REPLACE FUNCTION public.zella_offer_check_code(p_business_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare o public.offers; v_tries int; v_reason text;
begin
  if auth.uid() is null or not public.zella_has_role(p_business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  select count(*) into v_tries from public.offer_events
  where business_id = p_business_id and kind = 'code_rejected' and created_at > now() - interval '1 hour';
  if v_tries >= 10 then return jsonb_build_object('ok', false, 'reason', 'too_many_attempts', 'message', public.zella_offer_reason_text('too_many_attempts')); end if;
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
declare o public.offers; v_res jsonb; v_source text := case when nullif(btrim(p_code), '') is not null then 'code' else 'dashboard' end;
begin
  if auth.uid() is null or not public.zella_has_role(p_business_id, array['owner']) then raise exception 'OWNER_ONLY'; end if;
  if v_source = 'code' then
    o := public.zella_offer_find_code(left(p_code, 60));
    if o.id is null or (p_offer_id is not null and o.id <> p_offer_id) then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', public.zella_offer_reason_text('not_found'));
    end if;
  else
    o.id := p_offer_id;
  end if;
  v_res := public.zella_offer_redeem_core(o.id, p_business_id, v_source, p_idempotency_key);
  return v_res || case when v_res ? 'reason' then jsonb_build_object('message', public.zella_offer_reason_text(v_res ->> 'reason')) else '{}'::jsonb end;
end $function$;

drop function if exists public.zella_offer_code_attempt_allowed(uuid);

commit;
