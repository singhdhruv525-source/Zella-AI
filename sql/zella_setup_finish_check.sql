-- Zella Voice: what still blocks finishing Create Business, in the database (owner, 16 Dec 2026, Review layout A: "a";
-- ARC-2, NN-6: the finish rules were in the edge function only, owner_invite.ts setupProblems and finishPlan).
--   zella_setup_finish_problems(business) (new): {"ready": bool, "problems": [{"code", "step"}]}, in the order to fix
--   them, each with the wizard step that fixes it:
--     NAME_MISSING (business), INDUSTRY_MISSING (business), OWNER_MISSING (owner: no owner invitation that isn't
--     revoked), OWNER_INVITE_EXPIRED (null: the newest owner invitation was sent and its link ran out; Resend invitation
--     on the business page), NO_OPEN_DAYS (operations: no opening hours), FALLBACK_NOT_SAVED (integrations: no fallback
--     number on the receptionist's routing, or it is the same line as the number that forwards to Zella Voice),
--     PLAN_NOT_SAVED (plan: no saved plan, REQ-BIL-57).
--   The same facts as the edge function reads (the receptionist picked as findReceptionist does, the number made E.164
--   as setup_sync.ts toE164 does). Verification documents aren't required to finish now (documentsReady), so they
--   aren't listed. A cancelled or suspended business is NOT_ALLOWED here (the finish refuses those first).
--   The Review step shows this list; owner-provision-business refuses Finish while it isn't empty.
-- Who can do what: the server only (an admin with businesses.manage through owner-provision-business); not callable by
-- signed in users or the public. It reads only; nothing is written. Production, read only, 16 Dec 2026: the function
-- doesn't exist yet. New function: it must be absent or already this file's; otherwise VERSION_MISMATCH. Safe to run
-- twice. Read committed, under the zella_schema_change lock. Needs the owner's approval (NN-4), with the
-- owner-provision-business deploy. Verify: tests/setup_finish_check/run.sh.
-- Rollback: sql/rollback/zella_setup_finish_check_rollback.sql (exact; ROLLBACK_DRIFT if it changed after this file).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regclass('public.business_invitations') is null or to_regclass('public.business_plans') is null
     or to_regclass('public.business_hours') is null or to_regclass('public.ai_agent_configs') is null then
    raise exception 'VERSION_MISMATCH: a table this file reads is missing';
  end if;
  if to_regprocedure('public.zella_finish_e164(text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_finish_e164(text)'))) <> 'e006dcd43b4b6af06277f828a73cb1b4' then
    raise exception 'VERSION_MISMATCH: zella_finish_e164 exists and is not this file''s';
  end if;
  if to_regprocedure('public.zella_setup_finish_problems(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_setup_finish_problems(uuid)'))) <> '20781d83ff051dd78f3a875c9f9a5bfc' then
    raise exception 'VERSION_MISMATCH: zella_setup_finish_problems exists and is not this file''s';
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_setup_finish_problems(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  b public.businesses; inv public.business_invitations; v_rules jsonb; v_fallback text; v_forward text;
  p jsonb := '[]'::jsonb;
begin
  select * into b from public.businesses where id = p_business_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  if b.cancelled_at is not null or b.suspended_at is not null then raise exception 'NOT_ALLOWED'; end if;
  if nullif(btrim(coalesce(b.name, '')), '') is null then p := p || '[{"code": "NAME_MISSING", "step": "business"}]'; end if;
  if b.industry_id is null then p := p || '[{"code": "INDUSTRY_MISSING", "step": "business"}]'; end if;
  -- the newest owner invitation that isn't revoked (ownerInvitation.ts latestOwnerInvitation, finishPlan)
  select * into inv from public.business_invitations i where i.business_id = p_business_id and i.role = 'owner' and i.status <> 'revoked'
   order by i.created_at desc limit 1;
  if inv.id is null then p := p || '[{"code": "OWNER_MISSING", "step": "owner"}]';
  elsif inv.status = 'sent' and inv.expires_at is not null and inv.expires_at <= now() then p := p || '[{"code": "OWNER_INVITE_EXPIRED", "step": null}]';
  end if;
  if not exists (select 1 from public.business_hours h where h.business_id = p_business_id) then
    p := p || '[{"code": "NO_OPEN_DAYS", "step": "operations"}]';
  end if;
  -- the fallback number calls are routed to: the receptionist's rules (findReceptionist: the default one first, then
  -- the oldest, chosen before its rules are read, so one with none saved blocks and another's never stands in), made
  -- E.164 as toE164 does, and never the line that forwards to Zella Voice (sameLine)
  select c.escalation_rules into v_rules
    from (select a.id from public.ai_agents a where a.business_id = p_business_id and a.agent_type = 'receptionist'
           order by a.is_default desc, a.created_at limit 1) top
    left join public.ai_agent_configs c on c.agent_id = top.id;
  -- only text is a phone number (toE164 refuses anything else): one saved as a JSON number is none (CodeAnt on #856)
  v_fallback := public.zella_finish_e164(case when jsonb_typeof(v_rules -> 'fallback_number') = 'string' then v_rules ->> 'fallback_number' end);
  v_forward := public.zella_finish_e164(case when jsonb_typeof(b.setup_data #> '{integrations,phone,forward_from}') = 'string'
                                             then b.setup_data #>> '{integrations,phone,forward_from}' end);
  if v_fallback is null or v_fallback = v_forward then p := p || '[{"code": "FALLBACK_NOT_SAVED", "step": "integrations"}]'; end if;
  if not exists (select 1 from public.business_plans bp where bp.business_id = p_business_id) then
    p := p || '[{"code": "PLAN_NOT_SAVED", "step": "plan"}]';
  end if;
  return jsonb_build_object('ready', jsonb_array_length(p) = 0, 'problems', p);
end $function$;

-- setup_sync.ts toE164: "+" and 8 to 15 digits, or a US number of 10 digits (or 11 starting with 1); else null
CREATE OR REPLACE FUNCTION public.zella_finish_e164(p_value text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case
    when nullif(btrim(coalesce(p_value, '')), '') is null then null
    when btrim(p_value) like '+%' then case when regexp_replace(p_value, '\D', '', 'g') ~ '^[1-9][0-9]{7,14}$' then '+' || regexp_replace(p_value, '\D', '', 'g') end
    when regexp_replace(p_value, '\D', '', 'g') ~ '^[2-9][0-9]{9}$' then '+1' || regexp_replace(p_value, '\D', '', 'g')
    when regexp_replace(p_value, '\D', '', 'g') ~ '^1[2-9][0-9]{9}$' then '+' || regexp_replace(p_value, '\D', '', 'g')
  end
$function$;

revoke all on function public.zella_setup_finish_problems(uuid) from public, anon, authenticated;
grant execute on function public.zella_setup_finish_problems(uuid) to service_role;
revoke all on function public.zella_finish_e164(text) from public, anon, authenticated;
grant execute on function public.zella_finish_e164(text) to service_role;

-- each function is now exactly this file's
do $$ begin
  if md5(pg_get_functiondef('public.zella_setup_finish_problems(uuid)'::regprocedure)) <> '20781d83ff051dd78f3a875c9f9a5bfc'
     or md5(pg_get_functiondef('public.zella_finish_e164(text)'::regprocedure)) <> 'e006dcd43b4b6af06277f828a73cb1b4' then
    raise exception 'VERSION_MISMATCH: the finish check is not this file''s after applying it';
  end if;
end $$;
commit;
