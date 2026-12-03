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
--     number (the whole number in +E.164, never only its last 10 digits) in the last 90 days (any outbound text that was not a dry run or blocked, team alerts excluded), and an
--     alert is raised (urgent when no business matched). Why: until now every business texted from this number, so
--     the person may mean any of them, and an opt-out must always win (NN-8). An opt-out only stops contact, so
--     over-including is the safe side; it is limited to businesses that really texted the person recently, so no
--     business that never contacted them is touched. Never the opposite: START or any other word to the shared number
--     opts nobody in and is not given to any business; it is quarantined with an alert.
--   - to a number nobody owns: quarantined with an alert (TEN-12), not assigned by guesswork.
-- Alerts never hold a full phone number or the message text (PRV-7): the sender shows as its last 4 digits.
-- Not wired yet: no provider webhook calls this function today (the Telnyx inbound webhook, with its signature check,
-- is still to be built; docs/admin/TEXTING_SENDER.md). The Event Router path is unchanged.
-- Who can do what after it: only the server (service_role) runs it.
-- Nothing existing is replaced. The function must be absent or exactly this file's version, otherwise
-- VERSION_MISMATCH. Safe to run twice. Needs the owner's approval before it is applied.
-- Verify: select to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)');
-- Rollback: sql/rollback/zella_texting_inbound_rollback.sql. Tests: tests/texting_sender/run.sh.
begin;

do $$
begin
  if to_regprocedure('public.zella_handle_inbound_sms_keyword(uuid,text,text)') is null
     or to_regprocedure('public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)'))) <> '2faaa81c10a20ab0814126827ee004c1' then
    raise exception 'VERSION_MISMATCH: zella_receive_inbound_sms is not a version this file was written for';
  end if;
end $$;

create or replace function public.zella_receive_inbound_sms(p_to text, p_from text, p_body text, p_provider_message_id text default null) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_e164 text; v_shared text; v_digits text := public.zella_digits(p_from); v_biz uuid; v_from text;
  k text := upper(regexp_replace(trim(coalesce(p_body, '')), '[^A-Za-z]', '', 'g'));
  v_mask text; v_ids uuid[] := '{}'; b record; v_ev jsonb;
  e164 constant text := '^\+[1-9][0-9]{7,14}$';
begin
  -- the number it was sent to, as +E.164
  v_e164 := regexp_replace(coalesce(p_to, ''), '\D', '', 'g');
  v_e164 := case when coalesce(p_to, '') like '+%' then '+' || v_e164 when length(v_e164) = 10 then '+1' || v_e164
                 when length(v_e164) = 11 and left(v_e164, 1) = '1' then '+' || v_e164 end;
  if v_e164 is null or v_e164 !~ e164 or v_digits is null or length(v_digits) < 10 or nullif(trim(coalesce(p_body, '')), '') is null then
    raise exception 'INVALID_INPUT';
  end if;
  -- the sender as +E.164 (null when it has no full form): a STOP is matched on the whole number, never its last 10 digits
  v_from := regexp_replace(coalesce(p_from, ''), '\D', '', 'g');
  v_from := case when ltrim(coalesce(p_from, '')) like '+%' then '+' || v_from when length(v_from) = 10 then '+1' || v_from
                 when length(v_from) = 11 and left(v_from, 1) = '1' then '+' || v_from end;
  if v_from !~ e164 then v_from := null; end if;
  v_mask := '…' || right(v_digits, 4);
  v_shared := regexp_replace(coalesce(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', ''), '\D', '', 'g');
  v_shared := case when v_shared = '' then null when length(v_shared) = 10 then '+1' || v_shared else '+' || v_shared end;

  if v_shared is not null and v_e164 = v_shared then
    if k in ('STOP', 'STOPALL', 'UNSUBSCRIBE', 'CANCEL', 'END', 'QUIT') then
      v_ev := jsonb_build_object('via', 'shared_number', 'provider_message_id', left(p_provider_message_id, 200));
      for b in select distinct m.business_id from sms_messages m
                cross join lateral (select regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g') as d) x
                where v_from is not null and m.direction = 'outbound' and m.created_at > now() - interval '90 days'
                  and m.status not in ('dry_run', 'blocked') and coalesce(m.metadata ->> 'staff_alert', '') <> 'true'
                  and case when ltrim(coalesce(m.to_number, '')) like '+%' then '+' || x.d when length(x.d) = 10 then '+1' || x.d
                           when length(x.d) = 11 and left(x.d, 1) = '1' then '+' || x.d end = v_from loop
        perform public.zella_record_consent(b.business_id, 'sms', 'opted_out', 'inbound_sms_keyword', null, p_from, null, 'marketing', k, v_ev);
        perform public.zella_record_consent(b.business_id, 'sms', 'opted_out', 'inbound_sms_keyword', null, p_from, null, 'transactional', k, v_ev);
        v_ids := v_ids || b.business_id;
      end loop;
      perform public.zella_platform_alert('inbound_stop_shared_number', 'A STOP reached the shared texting number',
        case when cardinality(v_ids) = 0 then 'From ' || v_mask || '. No business texted this number in the last 90 days, so no opt-out could be tied to one. Check who texted them.'
             else 'From ' || v_mask || '. Opted out of texts from the ' || cardinality(v_ids) || ' business(es) that texted this number in the last 90 days.' end,
        case when cardinality(v_ids) = 0 then 'urgent' else 'warning' end, null, 'stop:' || md5(coalesce(v_from, v_digits)),
        jsonb_build_object('from', v_mask, 'business_ids', to_jsonb(v_ids), 'keyword', k));
      return jsonb_build_object('action', 'opted_out', 'scope', 'shared_number', 'businesses', cardinality(v_ids));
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
