-- Zella Voice: the CRM's Messages page (REQ-CRM-IND-01, D-353: calls and messages are separate items; 23 Dec 2026).
-- Rules DB-3 (version guards), NN-6 and TEN-3 (the database decides), NN-8 (opt outs win), ARC-4 (an unclear send is never
-- sent twice), SCL-2 (paged lists), ARCHITECTURE section 27 (a viewer never writes in the Inbox).
-- Purpose:
--   1. zella_messages_page(uuid, text, text, text, timestamptz, timestamptz, integer, jsonb), new, a read: one page of the
--      business's conversations without calls, by channel (texts, emails, everything else), unread or waiting for a person,
--      the days shown and a name, company, subject or phone number typed; newest first, with how many wait for a person per channel, by the
--      menu's own rule, and how many are unread. A text conversation that also had a call is a text conversation: it is here.
--      zella_inbox_page can't do it: it mixes calls in, and has no social channels, days or search. It is left as it is.
--   2. zella_message_send(uuid, uuid, text, uuid, uuid, text, text), new, a write: a typed text or email, either a reply in a
--      conversation or a new message to a customer. The caller gives each message its own id, so when the answer is lost the
--      same id can be sent again: the first one counts and nothing goes twice. It sends through zella_inbox_reply, so the
--      stop line, the opt outs, the length limit, the payment stop and the queue are the ones every reply has; before
--      that it asks zella_can_contact, which also reads the consent record. Owner, Admin, manager and staff.
--   3. zella_inbox_conv(uuid), replaced: the check behind reply, mark read, assign, priority, status, note and take over. It
--      asked only for membership, so a viewer could do all of them; now owner, Admin, manager or staff, as section 27 says.
-- No table, row or index is changed: the page uses conversations_business_activity_idx.
-- Replaces (archived in zella_function_archive): zella_inbox_conv(uuid), md5 fe6a8bce42a583c187b5c38edfceb310 (sql/zella_inbox.sql).
-- Version guard (DB-3): zella_inbox_conv is that version, or this file's with its archive; the two new functions are absent or
-- this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock.
-- Safe to run twice. Apply before the web app: the Messages page reads the first function.
-- Verify: tests/crm_messages/run.sh (isolated database only). Rollback: sql/rollback/zella_crm_messages_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare f regprocedure := to_regprocedure('public.zella_inbox_conv(uuid)'); v text; r record;
  old_md5 constant text := 'fe6a8bce42a583c187b5c38edfceb310';
  new_md5 constant text := '8e80ff3930a950cd98d231ced70e508a';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if f is null or to_regprocedure('public.zella_inbox_reply(uuid,text,text)') is null or to_regprocedure('public.zella_can_contact(uuid,uuid,text,text)') is null
     or to_regprocedure('public.zella_b3_cursor(jsonb)') is null or to_regprocedure('public.zella_b3_member(uuid)') is null then
    raise exception 'VERSION_MISMATCH: the inbox functions are missing';
  end if;
  v := md5(pg_get_functiondef(f));
  if v = old_md5 then
    if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_messages_page', 'zella_message_send')) then
      raise exception 'VERSION_MISMATCH: zella_messages_page or zella_message_send is there without this file''s zella_inbox_conv';
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_crm_messages', 'public.zella_inbox_conv(uuid)', pg_get_functiondef(f), old_md5);
  elsif v = new_md5 then
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_crm_messages' and z.signature = 'public.zella_inbox_conv(uuid)' and z.definition_md5 = old_md5) then
      raise exception 'VERSION_MISMATCH: zella_inbox_conv is this file''s version, but its archived original is missing';
    end if;
    if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_messages_page', 'zella_message_send')) <> 2 then
      raise exception 'VERSION_MISMATCH: this file''s functions are not all there';
    end if;
    for r in select * from (values ('public.zella_messages_page(uuid,text,text,text,timestamptz,timestamptz,integer,jsonb)', '95563c5747257b5386267ce7437a479b'),
                                   ('public.zella_message_send(uuid,uuid,text,uuid,uuid,text,text)', '4557dc2feaa2d69eaec9766914d687f7')) x(sig, want) loop
      if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then raise exception 'VERSION_MISMATCH: % is not this file''s version', r.sig; end if;
    end loop;
  else
    raise exception 'VERSION_MISMATCH: zella_inbox_conv is not the version this file replaces (md5 %)', v;
  end if;
end $$;

-- 1. who may change a conversation
create or replace function public.zella_inbox_conv(p_id uuid) returns public.conversations
language plpgsql stable security definer set search_path = public as $$
declare c public.conversations;
begin
  select * into c from public.conversations where id = p_id;
  -- a signed-in member (zella_is_member) whose role may write; the server's own key has no member and is refused, as before
  if not found or not public.zella_is_member(c.business_id) or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager', 'staff']) then raise exception 'NOT_ALLOWED'; end if;
  return c;
end $$;

-- 2. one page of messages. Security invoker: the caller's own row level security decides what is there.
create or replace function public.zella_messages_page(p_business_id uuid, p_channel text default 'all', p_show text default 'all', p_search text default null,
  p_from timestamptz default null, p_to timestamptz default null, p_limit integer default 50, p_after jsonb default null)
returns jsonb language plpgsql stable security invoker set search_path = public as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_text text := nullif(trim(left(coalesce(p_search, ''), 100)), '');
  v_like text; v_digits text; c record; v_out jsonb;
begin
  perform public.zella_b3_member(p_business_id);
  if coalesce(p_channel, '') not in ('all', 'sms', 'email', 'social') or coalesce(p_show, '') not in ('all', 'unread', 'human') then
    raise exception 'BAD_FILTER' using errcode = '22023';
  end if;
  select * into c from public.zella_b3_cursor(p_after);
  if v_text is not null then
    v_like := '%' || replace(replace(replace(v_text, '\', '\\'), '%', '\%'), '_', '\_') || '%';
    -- a phone number: at least four digits and nothing but digits and the marks written between them
    if v_text ~ '^[0-9+(). -]+$' then v_digits := regexp_replace(v_text, '[^0-9]', '', 'g'); end if;
    if length(coalesce(v_digits, '')) < 4 then v_digits := null; end if;
  end if;

  with base as (
    select x.id, coalesce(x.last_message_at, x.created_at) at, x.customer_id, x.subject, x.status, x.ai_handled, x.handover_at,
           case when x.channel in ('sms', 'email') then x.channel else 'social' end grp,
           x.last_inbound_at is not null and (x.last_read_at is null or x.last_inbound_at > x.last_read_at) unread,
           not x.ai_handled and x.handover_at is not null and x.status <> 'closed' waiting   -- the menu's own rule (homeReads.js messagesWaiting)
      from public.conversations x
     where x.business_id = p_business_id and x.channel <> 'call'
  ), wanted as (
    select b.id, b.at from base b
     where (p_channel = 'all' or b.grp = p_channel)
       and (p_show = 'all' or (p_show = 'unread' and b.unread) or (p_show = 'human' and b.waiting))
       and (p_from is null or b.at >= p_from) and (p_to is null or b.at < p_to)
       and (v_text is null or b.subject ilike v_like or exists (
             select 1 from public.customers k where k.id = b.customer_id and k.business_id = p_business_id
                and (concat_ws(' ', k.first_name, k.last_name) ilike v_like or k.company_name ilike v_like
                     or (v_digits is not null and regexp_replace(coalesce(k.phone, ''), '[^0-9]', '', 'g') like '%' || v_digits || '%'))))
  ), page as (
    select id, at from wanted where c.t is null or at < c.t or (at = c.t and id < c.id) order by at desc, id desc limit v_limit + 1
  ), shown as (
    select * from page order by at desc, id desc limit v_limit
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('at', s.at, 'id', s.id, 'row', (select to_jsonb(x) from public.conversations x where x.id = s.id)) order by s.at desc, s.id desc), '[]') from shown s),
    'next', case when (select count(*) from page) > v_limit then (select jsonb_build_object('t', at, 'id', id) from (select * from shown order by at, id limit 1) q) end,
    'total', (select count(*) from wanted),
    'unread', (select count(*) from base where unread),
    'waiting', (select jsonb_build_object('all', count(*), 'sms', count(*) filter (where grp = 'sms'), 'email', count(*) filter (where grp = 'email'), 'social', count(*) filter (where grp = 'social')) from base where waiting),
    'has_social', exists (select 1 from base where grp = 'social'))
  into v_out;
  return v_out;
end $$;

-- 3. a typed message, sent once however often it is asked for
create or replace function public.zella_message_send(p_business_id uuid, p_request_id uuid, p_body text, p_conversation_id uuid default null,
  p_customer_id uuid default null, p_channel text default null, p_subject text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c public.conversations; v_customer uuid; v_channel text; v_conv uuid; v_msg uuid;
begin
  if not public.zella_is_member(p_business_id) or not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager', 'staff']) then raise exception 'NOT_ALLOWED'; end if;
  if p_request_id is null then raise exception 'REQUEST_ID_REQUIRED'; end if;
  if (p_conversation_id is null) = (p_customer_id is null) then raise exception 'ONE_RECIPIENT'; end if;
  if nullif(trim(coalesce(p_body, '')), '') is null then raise exception 'MESSAGE_REQUIRED'; end if;
  -- the same message asked for again waits for the first one, then finds it below
  perform pg_advisory_xact_lock(hashtextextended('zella_message_send:' || p_business_id || p_request_id, 0));
  if p_conversation_id is not null then
    select * into c from public.conversations where id = p_conversation_id and business_id = p_business_id;
    if not found then raise exception 'NOT_ALLOWED'; end if;
    v_customer := c.customer_id; v_channel := c.channel;
  else
    v_channel := p_channel;
    select k.id into v_customer from public.customers k where k.id = p_customer_id and k.business_id = p_business_id and k.status <> 'archived';
    if v_customer is null then raise exception 'NO_RECIPIENT'; end if;
  end if;
  if coalesce(v_channel, '') not in ('sms', 'email') then raise exception 'CHANNEL_NOT_SUPPORTED'; end if;
  if v_customer is null then raise exception 'NO_RECIPIENT'; end if;

  select x.id into v_conv from public.conversations x join public.conversation_messages m on m.conversation_id = x.id
   where x.business_id = p_business_id and x.customer_id = v_customer and x.channel = v_channel
     and m.sender_type = 'agent' and m.metadata ->> 'request_id' = p_request_id::text and m.metadata ->> 'sent_by' = auth.uid()::text limit 1;
  if found then return jsonb_build_object('result', 'already', 'conversation_id', v_conv); end if;

  -- the flags on the customer and the consent record: an opt out in either wins (NN-8)
  if not public.zella_can_contact(p_business_id, v_customer, v_channel, 'transactional') then raise exception 'OPTED_OUT'; end if;

  if p_conversation_id is not null then v_conv := c.id;
  else
    -- one open conversation per customer and channel: two people writing at once share it
    perform pg_advisory_xact_lock(hashtextextended('zella_message_conv:' || v_customer || v_channel, 0));
    select x.id into v_conv from public.conversations x
     where x.business_id = p_business_id and x.customer_id = v_customer and x.channel = v_channel and x.status <> 'closed'
     order by x.last_message_at desc nulls last, x.created_at desc limit 1;
    if v_conv is null then
      insert into public.conversations (business_id, customer_id, channel, status, subject, ai_handled)
      values (p_business_id, v_customer, v_channel, 'open', case when v_channel = 'email' then nullif(trim(coalesce(p_subject, '')), '') end, false)
      returning id into v_conv;
    end if;
  end if;
  perform public.zella_inbox_reply(v_conv, p_body, p_subject);
  update public.conversation_messages m set metadata = m.metadata || jsonb_build_object('request_id', p_request_id)
   where m.id = (select n.id from public.conversation_messages n where n.conversation_id = v_conv and n.sender_type = 'agent' and n.created_at = now()
                    and n.metadata ->> 'sent_by' = auth.uid()::text and not (n.metadata ? 'request_id') limit 1)
  returning m.id into v_msg;
  if v_msg is null then raise exception 'NOT_RECORDED'; end if;   -- never a message that could go twice
  return jsonb_build_object('result', 'queued', 'conversation_id', v_conv);
end $$;

revoke all on function public.zella_messages_page(uuid, text, text, text, timestamptz, timestamptz, integer, jsonb),
  public.zella_message_send(uuid, uuid, text, uuid, uuid, text, text) from public, anon;
grant execute on function public.zella_messages_page(uuid, text, text, text, timestamptz, timestamptz, integer, jsonb),
  public.zella_message_send(uuid, uuid, text, uuid, uuid, text, text) to authenticated, service_role;
revoke all on function public.zella_inbox_conv(uuid) from public, anon, authenticated;

do $$ declare r record; begin
  for r in select * from (values ('public.zella_inbox_conv(uuid)', '8e80ff3930a950cd98d231ced70e508a'),
                                 ('public.zella_messages_page(uuid,text,text,text,timestamptz,timestamptz,integer,jsonb)', '95563c5747257b5386267ce7437a479b'),
                                 ('public.zella_message_send(uuid,uuid,text,uuid,uuid,text,text)', '4557dc2feaa2d69eaec9766914d687f7')) x(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then
      raise exception 'VERSION_MISMATCH: stored % differs (md5 %)', r.sig, md5(pg_get_functiondef(to_regprocedure(r.sig)));
    end if;
  end loop;
end $$;
commit;
