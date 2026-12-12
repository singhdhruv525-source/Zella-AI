-- Zella Voice: an inbound text is tied to a business by the number it was sent TO, never by a business id the sender
-- or a request body names (owner decision D1, 1 Dec 2026; docs/admin/ADMIN_GAPS.md #2; NN-8, TEN-11, TEN-12).
-- Before: the only inbound path (n8n Event Router, message.received -> zella_handle_inbound_sms_keyword) used the
-- business_id written into the event; with every business texting from one shared number, a STOP to that number
-- could not be tied to one business.
-- Now zella_receive_inbound_sms(p_to, p_from, p_body, p_provider_message_id), server only:
--   - to a business's own number (business_phone_numbers, active or paused): exactly that business's handling
--     (zella_handle_inbound_sms_keyword: STOP opts out of that business only, START, HELP, C, R, replies, unchanged).
--   - to the shared platform number (setting sms_from_number), a STOP word (STOP, STOPALL, UNSUBSCRIBE, CANCEL, END,
--     QUIT): the sender is opted out of texts (service and marketing) of EVERY business that sent a text to that
--     number (the whole number in +E.164, never only its last 10 digits) from the shared number in the last 90 days (any outbound text that was not a dry run or blocked, team alerts excluded; no sender recorded counts as the shared number), and an
--     alert is raised (urgent when no business matched). Why: until now every business texted from this number, so
--     the person may mean any of them, and an opt-out must always win (NN-8). An opt-out only stops contact, so
--     over-including is the safe side; it is limited to businesses that really texted the person recently, so no
--     business that never contacted them is touched. Never the opposite: START or any other word to the shared number
--     opts nobody in and is not given to any business; it is quarantined with an alert. The STOP rule itself lives in
--     sql/zella_shared_number_stop.sql (zella_shared_number_stop, one copy, ARC-7), which also runs it for the n8n
--     Event Router path; apply that file first.
--   - to a number nobody owns: quarantined with an alert (TEN-12), not assigned by guesswork.
-- Alerts never hold a full phone number or the message text (PRV-7): the sender shows as its last 4 digits.
-- Not wired yet: no provider webhook calls this function today (the Telnyx inbound webhook, with its signature check,
-- is still to be built; docs/admin/TEXTING_SENDER.md). The Event Router path is sql/zella_shared_number_stop.sql's.
-- Who can do what after it: only the server (service_role) runs it.
-- Nothing existing is replaced. The function must be absent or exactly this file's version, otherwise
-- VERSION_MISMATCH. Safe to run twice. Needs the owner's approval before it is applied.
-- Verify: select to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)');
-- Rollback: sql/rollback/zella_texting_inbound_rollback.sql. Tests: tests/texting_sender/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
begin
  if to_regprocedure('public.zella_handle_inbound_sms_keyword(uuid,text,text)') is null
     or to_regprocedure('public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_shared_number_stop(text,text,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_shared_number_stop(text,text,text)'))) <> '8ae0ce002081119c1c7b5542bd6d7ef8'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_sms_stop_keyword(text)'))) is distinct from '0276cafa78919152e37bccd086becb50'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_sms_e164(text)'))) is distinct from 'fef9a91ba4db8e2acfdefb966ac3dbba'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_shared_sms_number()'))) is distinct from '32b4edd2b9b586db9722c364afcf2e71' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_shared_number_stop.sql first (this file calls its rule)';
  end if;
  if to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)'))) <> 'bebfccdb3557921a25fd7c8b78aa89f1' then
    raise exception 'VERSION_MISMATCH: zella_receive_inbound_sms is not a version this file was written for';
  end if;
end $$;

create or replace function public.zella_receive_inbound_sms(p_to text, p_from text, p_body text, p_provider_message_id text default null) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_e164 text := public.zella_sms_e164(p_to); v_shared text := public.zella_shared_sms_number();
  v_digits text := public.zella_digits(p_from); v_biz uuid; v_mask text;
  -- the sender as +E.164 (null when it has no full form): a STOP is matched on the whole number, never its last 10 digits
  v_from text := public.zella_sms_e164(p_from);
  k text := public.zella_sms_stop_keyword(p_body);
begin
  if v_e164 is null or v_digits is null or length(v_digits) < 10 or nullif(trim(coalesce(p_body, '')), '') is null then
    raise exception 'INVALID_INPUT';
  end if;
  v_mask := '…' || right(v_digits, 4);

  if v_shared is not null and v_e164 = v_shared then
    -- the every-business STOP rule, one copy (sql/zella_shared_number_stop.sql, ARC-7)
    if k is not null then
      return public.zella_shared_number_stop(p_from, k, p_provider_message_id);
    end if;
    perform public.zella_platform_alert('inbound_text_shared_number', 'A text reached the shared texting number',
      'From ' || v_mask || '. It is not given to any business. If it asks to stop, record the opt-out for the business it means.',
      'warning', null, 'text:' || md5(coalesce(v_from, v_digits)), jsonb_build_object('from', v_mask));
    return jsonb_build_object('action', 'quarantined', 'reason', 'shared_number');
  end if;

  select n.business_id into v_biz from business_phone_numbers n where n.e164 = v_e164;
  if v_biz is null then
    perform public.zella_platform_alert('inbound_text_unmapped', 'A text reached a number no business owns',
      'To ' || v_e164 || ' from ' || v_mask || '. It is not given to any business.', 'warning', null, 'to:' || v_e164,
      jsonb_build_object('to', v_e164, 'from', v_mask));
    return jsonb_build_object('action', 'quarantined', 'reason', 'unknown_number');
  end if;
  return public.zella_handle_inbound_sms_keyword(v_biz, p_from, p_body) || jsonb_build_object('business_id', v_biz);
end $function$;

revoke all on function public.zella_receive_inbound_sms(text, text, text, text) from public, anon, authenticated;
grant execute on function public.zella_receive_inbound_sms(text, text, text, text) to service_role;

commit;
