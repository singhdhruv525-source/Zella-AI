-- Zella Voice: a customer's email address is masked on the admin dashboard, like a phone number (owner, 20 Dec 2026:
-- "Mask them", the Messaging page in the UI Kit; rules PRV-1, NN-7, DB-12, DB-13).
-- Before: zella_admin_messages and zella_admin_message_detail masked the address an email went TO
-- (zella_admin_mask: "j…@gmail.com") but returned the address an email came FROM in full. For an email a customer sent a
-- business, that is the customer's full address, shown in Messaging, Delivery and its detail.
-- Now: both return "from" through zella_admin_mask too. Nothing else changes: searching for one full address still
-- finds it (the results show it masked); the words of a message still open only with comms.manage and a reason
-- (unchanged, audited). Production's versions (read only, 20 Dec 2026) include D-292 (sql/zella_admin_no_caller_numbers.sql).
-- Version guard: each function must be production's version or this file's (VERSION_MISMATCH otherwise); the replaced
-- ones are archived (zella_function_archive). Safe to run twice. Read committed, under the zella_schema_change lock.
-- Grants: unchanged (CREATE OR REPLACE keeps them).
-- Verify: select md5(pg_get_functiondef('public.zella_admin_message_detail(text,uuid,boolean)'::regprocedure)); -> f137128d2c4311eb4955df23c86edbf0
-- Tests: tests/admin_email_mask/run.sh. Rollback: sql/rollback/zella_admin_email_mask_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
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
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_admin_mask(text)') is null then raise exception 'VERSION_MISMATCH: zella_admin_mask is missing'; end if;
  if to_regprocedure('public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)') is null
     or md5(pg_get_functiondef('public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)'::regprocedure)) not in ('7c56b4760c327f354b240c6b6057dc6d', '635312e6c2838ac061b2db52b80e503a') then
    raise exception 'VERSION_MISMATCH: zella_admin_messages is missing or not the version this file was written against (apply sql/zella_admin_no_caller_numbers.sql first)';
  end if;
  if to_regprocedure('public.zella_admin_message_detail(text,uuid,boolean)') is null
     or md5(pg_get_functiondef('public.zella_admin_message_detail(text,uuid,boolean)'::regprocedure)) not in ('6ec257ac84400ea3af7626c1f5d66ced', 'f137128d2c4311eb4955df23c86edbf0') then
    raise exception 'VERSION_MISMATCH: zella_admin_message_detail is missing or not the version this file was written against (apply sql/zella_admin_no_caller_numbers.sql first)';
  end if;
end $$;

-- archive the replaced functions (first run only: the archive keeps the originals)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_admin_email_mask', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)', 'public.zella_admin_message_detail(text,uuid,boolean)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) in ('7c56b4760c327f354b240c6b6057dc6d', '6ec257ac84400ea3af7626c1f5d66ced')
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_admin_messages(p_channel text, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone, p_business uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_direction text DEFAULT NULL::text, p_kind text DEFAULT NULL::text, p_q text DEFAULT NULL::text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_lim int := least(greatest(coalesce(p_limit, 25), 1), 100); v_q text := nullif(lower(trim(coalesce(p_q, ''))), '');
        v_from timestamptz := coalesce(p_from, now() - interval '30 days'); v_to timestamptz := coalesce(p_to, now() + interval '1 minute');
begin
  perform public.zella_admin_require('businesses.view');
  if p_channel = 'sms' then
    return (with f as (
        select m.*, case when m.metadata ? 'reminder_id' then 'reminder' when m.metadata ? 'task_id' then 'follow_up'
                         when m.metadata ? 'notification_id' then 'staff_alert' when m.direction = 'inbound' then 'inbound' else 'other' end as kind
          from public.sms_messages m
         where m.created_at >= v_from and m.created_at < v_to and (p_business is null or m.business_id = p_business)
           and (p_status is null or m.status = p_status) and (p_direction is null or m.direction = p_direction)
           and (v_q is null or length(regexp_replace(v_q, '\D', '', 'g')) >= 4 and (regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g') like '%' || regexp_replace(v_q, '\D', '', 'g') || '%'
                or regexp_replace(coalesce(m.from_number, ''), '\D', '', 'g') like '%' || regexp_replace(v_q, '\D', '', 'g') || '%')
                or m.external_message_id = p_q)),
      g as (select * from f where p_kind is null or kind = p_kind)
      select jsonb_build_object('total', (select count(*) from g), 'rows', coalesce((select jsonb_agg(jsonb_build_object(
          'id', g.id, 'created_at', g.created_at, 'business_id', g.business_id, 'business_name', b.name, 'direction', g.direction, 'status', g.status,
          'to', case when g.direction = 'inbound' then public.zella_admin_mask(g.to_number) end, 'from', case when g.direction = 'outbound' then public.zella_admin_mask(g.from_number) end, 'kind', g.kind,   /* D-292 */
          'provider_id', g.external_message_id, 'conversation_id', g.conversation_id, 'sent_at', g.sent_at, 'delivered_at', g.delivered_at,
          'error', left(public.zella_hide_phone_numbers(coalesce(g.metadata ->> 'error', g.metadata ->> 'failure_reason')), 160)) order by g.created_at desc, g.id)
        from (select * from g order by created_at desc, id limit v_lim offset greatest(coalesce(p_offset, 0), 0)) g join public.businesses b on b.id = g.business_id), '[]'::jsonb)));
  elsif p_channel = 'email' then
    return (with f as (
        select m.*, case when m.metadata ? 'reminder_id' then 'reminder' when m.metadata ? 'task_id' then 'follow_up'
                         when m.metadata ? 'notification_id' then 'owner_email' when m.direction = 'inbound' then 'inbound' else 'other' end as kind
          from public.email_messages m
         where m.created_at >= v_from and m.created_at < v_to and (p_business is null or m.business_id = p_business)
           and (p_status is null or m.status = p_status) and (p_direction is null or m.direction = p_direction)
           and (v_q is null or lower(coalesce(m.to_email, '')) = v_q or lower(coalesce(m.from_email, '')) = v_q
                or lower(coalesce(m.subject, '')) like '%' || v_q || '%' or m.external_message_id = p_q)),
      g as (select * from f where p_kind is null or kind = p_kind)
      select jsonb_build_object('total', (select count(*) from g), 'rows', coalesce((select jsonb_agg(jsonb_build_object(
          'id', g.id, 'created_at', g.created_at, 'business_id', g.business_id, 'business_name', b.name, 'direction', g.direction, 'status', g.status,
          'to', public.zella_admin_mask(g.to_email), 'from', public.zella_admin_mask(g.from_email), 'subject', left(public.zella_hide_phone_numbers(g.subject), 120), 'kind', g.kind,
          'provider_id', g.external_message_id, 'sent_at', g.sent_at, 'delivered_at', g.delivered_at,
          'last_event', (select ev.type from public.email_events ev where ev.email_message_id = g.id order by ev.created_at desc limit 1),
          'error', left(public.zella_hide_phone_numbers(coalesce(g.metadata ->> 'error', g.metadata ->> 'failure_reason')), 160)) order by g.created_at desc, g.id)
        from (select * from g order by created_at desc, id limit v_lim offset greatest(coalesce(p_offset, 0), 0)) g join public.businesses b on b.id = g.business_id), '[]'::jsonb)));
  end if;
  raise exception 'INVALID_CHANNEL';
end $function$;

CREATE OR REPLACE FUNCTION public.zella_admin_message_detail(p_channel text, p_id uuid, p_with_content boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.sms_messages; e public.email_messages; v_content boolean := coalesce(p_with_content, false) and public.zella_admin_can('comms.manage'); out jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  if p_channel = 'sms' then
    select * into s from public.sms_messages where id = p_id;
    if s.id is null then raise exception 'NOT_FOUND'; end if;
    out := jsonb_build_object('message', jsonb_build_object('id', s.id, 'business_id', s.business_id, 'business_name', (select name from public.businesses where id = s.business_id),
        'direction', s.direction, 'status', s.status, 'to', case when s.direction = 'inbound' then public.zella_admin_mask(s.to_number) end, 'from', case when s.direction = 'outbound' then public.zella_admin_mask(s.from_number) end,   /* D-292 */
        'provider_id', s.external_message_id, 'created_at', s.created_at, 'sent_at', s.sent_at, 'delivered_at', s.delivered_at, 'updated_at', s.updated_at,
        'conversation_id', s.conversation_id, 'customer_id', s.customer_id,
        'meta', public.zella_hide_phone_numbers_json(s.metadata - 'body' - 'text')),
      'content', case when v_content then jsonb_build_object('body', public.zella_hide_phone_numbers(public.zella_mask_booking_codes(s.message_body))) end);
    if v_content then perform public.zella_admin_audit('admin.message_content_viewed', 'sms_message', s.id, s.business_id, null, null); end if;
  elsif p_channel = 'email' then
    select * into e from public.email_messages where id = p_id;
    if e.id is null then raise exception 'NOT_FOUND'; end if;
    out := jsonb_build_object('message', jsonb_build_object('id', e.id, 'business_id', e.business_id, 'business_name', (select name from public.businesses where id = e.business_id),
        'direction', e.direction, 'status', e.status, 'to', public.zella_admin_mask(e.to_email), 'from', public.zella_admin_mask(e.from_email), 'subject', public.zella_hide_phone_numbers(public.zella_mask_booking_codes(e.subject)),
        'provider_id', e.external_message_id, 'created_at', e.created_at, 'sent_at', e.sent_at, 'delivered_at', e.delivered_at, 'updated_at', e.updated_at,
        'conversation_id', e.conversation_id, 'customer_id', e.customer_id, 'meta', public.zella_hide_phone_numbers_json(e.metadata - 'body' - 'text' - 'html' - 'body_text' - 'body_html')),
      'events', coalesce((select jsonb_agg(jsonb_build_object('type', ev.type, 'at', ev.created_at, 'detail', ev.detail - 'to' - 'from' - 'email') order by ev.created_at)
                            from public.email_events ev where ev.email_message_id = e.id), '[]'::jsonb),
      'content', case when v_content then jsonb_build_object('body', public.zella_hide_phone_numbers(public.zella_mask_booking_codes(e.body_text))) end);
    if v_content then perform public.zella_admin_audit('admin.message_content_viewed', 'email_message', e.id, e.business_id, null, null); end if;
  else raise exception 'INVALID_CHANNEL'; end if;
  return out || jsonb_build_object('content_allowed', public.zella_admin_can('comms.manage'), 'retry', public.zella_admin_message_retry_check(p_channel, p_id));
end $function$;

do $$ begin
  if md5(pg_get_functiondef('public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)'::regprocedure)) <> '635312e6c2838ac061b2db52b80e503a'
     or md5(pg_get_functiondef('public.zella_admin_message_detail(text,uuid,boolean)'::regprocedure)) <> 'f137128d2c4311eb4955df23c86edbf0' then
    raise exception 'VERSION_MISMATCH: the message reads are not this file''s after applying it';
  end if;
end $$;
commit;
