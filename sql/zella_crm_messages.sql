-- Zella Voice: the CRM's Messages page (REQ-CRM-IND-01, D-353: calls and messages are separate items; 23 Dec 2026).
-- Rules DB-3 (version guards), NN-6 and TEN-3 (the database decides), NN-8 (opt outs win), ARC-4 (an unclear send is never
-- sent twice), SCL-2 (paged lists), ARCHITECTURE section 27 (a viewer never writes in the Inbox).
-- Purpose (the page the owner approved on 23 Dec 2026, D-369):
--   1. conversations gets three columns: last_team_at (when a person of the business last wrote), spam ('review': our check isn't
--      sure; 'spam': a person said so; null: neither) and waiting, worked out by the database from the row: the customer wrote
--      after the team last did, the receptionist isn't answering, not done, not spam, not a call. The To do list, its number in
--      the menu and Home read that one column. zella_conversation_touch, which already keeps the last message's times, also keeps
--      last_team_at; existing rows are filled in once.
--   2. zella_messages_page(uuid, text, text, text, timestamptz, timestamptz, integer, jsonb), new, a read: one page of the
--      business's conversations without calls, by channel (texts, emails, everything else): all, unread, to do or spam, the days
--      shown and a name, company, subject or phone number typed. All, unread and spam: newest first. To do: who needs a person
--      first, then who waits for a reply, each the longest wait first, the first p_limit (it shrinks as they are answered).
--      With how many wait per channel, are unread, and are to be checked for spam. Spam shows only under spam.
--   3. zella_message_send(uuid, uuid, text, uuid, uuid, text, text), new, a write: a typed text or email, either a reply in a
--      conversation or a new message to a customer. The caller gives each message its own id, so when the answer is lost the
--      same id can be sent again: the first one counts and nothing goes twice. It sends through zella_inbox_reply, so the
--      stop line, the opt outs, the length limit, the payment stop and the queue are the ones every reply has; before
--      that it asks zella_can_contact, which also reads the consent record. Owner, Admin, manager and staff.
--      A text that isn't an answer (the customer hasn't written in the last 24 hours and nothing of theirs is unanswered) waits
--      for contact hours, 9 AM to 7 PM on the business's clock and never at night on the customer's (zella_contact_next, class
--      service; D-373): the text and its message say send_after, and whatever sends it reads that. Emails and answers go at once.
--   4. zella_inbox_conv(uuid), replaced: the check behind reply, mark read, assign, priority, status, note and take over. It
--      asked only for membership, so a viewer could do all of them; now owner, Admin, manager or staff, as section 27 says.
--   5. zella_conversation_mark_spam(uuid, boolean), new, a write: owner, Admin, manager (section 27, spam lists and review queue),
--      as zella_call_mark_spam. It confirms or clears the conversation's spam incidents through zella_spam_review, so Spam
--      protection says the same. It never blocks the sender and sends nothing. zella_spam_conversation_trg, new: an incident our
--      check makes about a text or email marks its conversation 'review'; one a person decides on Spam protection follows here.
--   6. Saved replies: zella_saved_reply_save and zella_saved_reply_remove (owner, Admin, manager). They are the business's own rows
--      of message_templates (key saved_reply_..., the title in subject), so row security, export, purge and the payment stop
--      already cover them; the team reads the table. At most 100 a business. Removing one archives it.
--   7. zella_messages_failed(uuid), new, a read: zella_failed_work's list (same roles) with whose message it was and its conversation.
--   8. zella_messages_ai(uuid), new, a read for members: does the receptionist answer texts by itself here, must a person always
--      answer (a regulated industry), and, for an owner or Admin while the platform sells it, the add-on's price.
-- Replaces (archived in zella_function_archive): zella_inbox_conv(uuid), md5 fe6a8bce42a583c187b5c38edfceb310 (sql/zella_inbox.sql);
-- zella_conversation_touch(), md5 325204004ae3d432cac93613cd1dac83 (sql/zella_inbox.sql).
-- Version guard (DB-3): both are those versions, or this file's with their archives; the new functions are absent or this file's;
-- otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock. conversations is locked
-- and rewritten once for the worked out column (lock_timeout 2 seconds: busy means try again later). Safe to run twice.
-- Apply before the web app: the Messages page and the menu read it.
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

create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
  ('public.zella_inbox_conv(uuid)', '8e80ff3930a950cd98d231ced70e508a'),
  ('public.zella_conversation_touch()', '9424cb22f6a4087e35839187e4ecd77e'),
  ('public.zella_messages_page(uuid,text,text,text,timestamptz,timestamptz,integer,jsonb)', '38a26cf36738b74c4951a3b8321bfd43'),
  ('public.zella_message_send(uuid,uuid,text,uuid,uuid,text,text)', '7e2d7f73465d97c1ea6780fd6b7404f6'),
  ('public.zella_spam_conversation_trg()', 'fa6ffdec26e956186ea914f8d3ff3557'),
  ('public.zella_conversation_mark_spam(uuid,boolean)', '8d0b5a3009880fe2481def0cfcbef966'),
  ('public.zella_saved_reply_save(uuid,text,text,uuid)', '86750d9e5061a075a423d42def222fb5'),
  ('public.zella_saved_reply_remove(uuid,uuid)', '669db2cdb9427d831f3e8c7d564a939a'),
  ('public.zella_messages_failed(uuid)', '6a37f362c1de808057fe75cb2378bbba'),
  ('public.zella_messages_ai(uuid)', '86bf58c1f57f0f6f4b5f8cec86dff865') $$;
create function pg_temp.olds() returns table (sig text, want text) language sql as $$ values
  ('public.zella_inbox_conv(uuid)', 'fe6a8bce42a583c187b5c38edfceb310'), ('public.zella_conversation_touch()', '325204004ae3d432cac93613cd1dac83') $$;

do $$
declare r record; v_mine integer; v_old integer; v_there integer;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_inbox_reply(uuid,text,text)') is null or to_regprocedure('public.zella_can_contact(uuid,uuid,text,text)') is null
     or to_regprocedure('public.zella_contact_next(text,uuid,uuid,timestamptz,uuid,time,time)') is null
     or to_regprocedure('public.zella_b3_cursor(jsonb)') is null or to_regprocedure('public.zella_b3_member(uuid)') is null
     or to_regprocedure('public.zella_failed_work(uuid)') is null or to_regprocedure('public.zella_ai_texting_offer(uuid)') is null
     or to_regprocedure('public.zella_spam_review(uuid,text,text,boolean)') is null then
    raise exception 'VERSION_MISMATCH: a function this file relies on is missing';
  end if;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_mine from pg_temp.mine();
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_old from pg_temp.olds();
  select count(*) into v_there from pg_proc where pronamespace = 'public'::regnamespace and proname in (
    'zella_messages_page', 'zella_message_send', 'zella_conversation_mark_spam', 'zella_spam_conversation_trg', 'zella_saved_reply_save',
    'zella_saved_reply_remove', 'zella_messages_failed', 'zella_messages_ai');
  if v_old = 2 and v_there = 0 then
    if exists (select 1 from pg_attribute where attrelid = 'public.conversations'::regclass and attname in ('last_team_at', 'spam', 'waiting') and not attisdropped) then
      raise exception 'VERSION_MISMATCH: conversations already has a column this file adds';
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    select 'zella_crm_messages', sig, pg_get_functiondef(to_regprocedure(sig)), want from pg_temp.olds();
  elsif v_mine = (select count(*) from pg_temp.mine()) and v_there = 8 then
    if (select count(*) from pg_temp.olds() o join public.zella_function_archive z on z.migration = 'zella_crm_messages' and z.signature = o.sig and z.definition_md5 = o.want) <> 2 then
      raise exception 'VERSION_MISMATCH: an archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: a function is neither the version this file replaces nor this file''s';
  end if;
end $$;

-- 0. what a conversation knows about itself
do $$ begin
  if exists (select 1 from pg_attribute where attrelid = 'public.conversations'::regclass and attname = 'waiting' and not attisdropped) then return; end if;
  alter table public.conversations add column last_team_at timestamptz, add column spam text;
  update public.conversations c set last_team_at = m.at
    from (select conversation_id, max(created_at) at from public.conversation_messages where sender_type = 'agent' group by 1) m where m.conversation_id = c.id;
  alter table public.conversations
    add constraint conversations_spam_check check (spam in ('review', 'spam')),
    add column waiting boolean not null generated always as (coalesce(not ai_handled and spam is null and status <> 'closed' and channel <> 'call'
      and last_inbound_at is not null and (last_team_at is null or last_team_at < last_inbound_at), false)) stored;
  comment on column public.conversations.last_team_at is 'When a person of the business last wrote in it (sql/zella_crm_messages.sql).';
  comment on column public.conversations.spam is 'review: the spam check isn''t sure; spam: a person said so; null: neither. While set, nobody is answered automatically.';
  comment on column public.conversations.waiting is 'A person should answer: the To do list of Messages, its number in the menu and Home (sql/zella_crm_messages.sql).';
end $$;
create index if not exists conversations_waiting_idx on public.conversations (business_id) where waiting;

create or replace function public.zella_conversation_touch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.conversations
     set last_message_at = greatest(coalesce(last_message_at, new.created_at), new.created_at),
         last_inbound_at = case when new.sender_type = 'customer' then greatest(coalesce(last_inbound_at, new.created_at), new.created_at) else last_inbound_at end,
         last_team_at = case when new.sender_type = 'agent' then greatest(coalesce(last_team_at, new.created_at), new.created_at) else last_team_at end,
         updated_at = now()
   where id = new.conversation_id;
  return new;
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
  if coalesce(p_channel, '') not in ('all', 'sms', 'email', 'social') or coalesce(p_show, '') not in ('all', 'unread', 'todo', 'spam') then
    raise exception 'BAD_FILTER' using errcode = '22023';
  end if;
  select * into c from public.zella_b3_cursor(p_after);
  if v_text is not null then
    v_like := '%' || replace(replace(replace(v_text, '\', '\\'), '%', '\%'), '_', '\_') || '%';
    -- a phone number: at least four digits and nothing but digits and the marks written between them
    if v_text ~ '^[0-9+(). -]+$' then v_digits := regexp_replace(v_text, '[^0-9]', '', 'g'); end if;
    if length(coalesce(v_digits, '')) < 4 then v_digits := null; end if;
  end if;

  -- To do, in its own order: all of it is in the first answer, up to the limit, so it has no next page
  if p_show = 'todo' and p_after is not null then raise exception 'BAD_CURSOR' using errcode = '22023'; end if;

  with base as (
    select x.id, coalesce(x.last_message_at, x.created_at) at, x.customer_id, x.subject, x.status, x.ai_handled, x.handover_at,
           case when x.channel in ('sms', 'email') then x.channel else 'social' end grp,
           x.last_inbound_at is not null and (x.last_read_at is null or x.last_inbound_at > x.last_read_at) unread,
           x.waiting, x.spam, x.last_inbound_at waits_since, x.handover_at is not null needs_person
      from public.conversations x
     where x.business_id = p_business_id and x.channel <> 'call'
  ), wanted as (
    select b.id, b.at, case when p_show = 'todo' then case when b.needs_person then 0 else 1 end end grp_order, b.waits_since from base b
     where (p_channel = 'all' or b.grp = p_channel)
       and case p_show when 'spam' then b.spam is not null when 'todo' then b.waiting when 'unread' then b.unread and b.spam is null else b.spam is null end
       and (p_from is null or b.at >= p_from) and (p_to is null or b.at < p_to)
       and (v_text is null or b.subject ilike v_like or exists (
             select 1 from public.customers k where k.id = b.customer_id and k.business_id = p_business_id
                and (concat_ws(' ', k.first_name, k.last_name) ilike v_like or k.company_name ilike v_like
                     or (v_digits is not null and regexp_replace(coalesce(k.phone, ''), '[^0-9]', '', 'g') like '%' || v_digits || '%'))))
  ), page as (
    select * from wanted where c.t is null or at < c.t or (at = c.t and id < c.id)
     order by grp_order, case when p_show = 'todo' then waits_since end, at desc, id desc limit v_limit + 1
  ), shown as (
    select p.*, row_number() over (order by grp_order, case when p_show = 'todo' then waits_since end, at desc, id desc) n from page p
     order by n limit v_limit
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('at', s.at, 'id', s.id, 'row', (select to_jsonb(x) from public.conversations x where x.id = s.id)) order by s.n), '[]') from shown s),
    'next', case when p_show <> 'todo' and (select count(*) from page) > v_limit then (select jsonb_build_object('t', at, 'id', id) from (select * from shown order by n desc limit 1) q) end,
    'total', (select count(*) from wanted),
    'unread', (select count(*) from base where unread and spam is null),
    'spam', (select count(*) from base where spam = 'review'),
    'waiting', (select jsonb_build_object('all', count(*), 'sms', count(*) filter (where grp = 'sms'), 'email', count(*) filter (where grp = 'email'), 'social', count(*) filter (where grp = 'social')) from base where waiting),
    'has_social', exists (select 1 from base where grp = 'social'))
  into v_out;
  return v_out;
end $$;

-- 3. a typed message, sent once however often it is asked for
create or replace function public.zella_message_send(p_business_id uuid, p_request_id uuid, p_body text, p_conversation_id uuid default null,
  p_customer_id uuid default null, p_channel text default null, p_subject text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c public.conversations; v_customer uuid; v_channel text; v_conv uuid; v_msg uuid; v_asked timestamptz; v_after timestamptz;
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
  -- a text that answers nobody waits for contact hours (owner, 24 Dec 2026, D-373). It is an answer when the customer wrote in the
  -- last 24 hours, or nobody has answered their last message yet; an answer goes at once, at any hour
  if v_channel = 'sms' then
    select max(n.created_at) into v_asked from public.conversation_messages n where n.conversation_id = v_conv and n.sender_type = 'customer';
    if v_asked is null or (v_asked < now() - interval '24 hours' and exists (select 1 from public.conversation_messages n
         where n.conversation_id = v_conv and n.created_at > v_asked and n.sender_type in ('agent', 'ai'))) then
      v_after := public.zella_contact_next('service', p_business_id, v_customer, now());
      if v_after is null then raise exception 'NO_ALLOWED_TIME'; end if;
      if v_after <= now() then v_after := null; end if;
    end if;
  end if;
  perform public.zella_inbox_reply(v_conv, p_body, p_subject);
  if v_after is not null then   -- the sender reads this: never handed out before it
    update public.sms_messages x set metadata = x.metadata || jsonb_build_object('send_after', v_after)
     where x.conversation_id = v_conv and x.direction = 'outbound' and x.status = 'queued' and x.created_at = now();
    if not found then raise exception 'NOT_RECORDED'; end if;
  end if;
  update public.conversation_messages m set metadata = m.metadata || jsonb_build_object('request_id', p_request_id)
      || case when v_after is null then '{}'::jsonb else jsonb_build_object('send_after', v_after) end
   where m.id = (select n.id from public.conversation_messages n where n.conversation_id = v_conv and n.sender_type = 'agent' and n.created_at = now()
                    and n.metadata ->> 'sent_by' = auth.uid()::text and not (n.metadata ? 'request_id') limit 1)
  returning m.id into v_msg;
  if v_msg is null then raise exception 'NOT_RECORDED'; end if;   -- never a message that could go twice
  return jsonb_build_object('result', 'queued', 'conversation_id', v_conv, 'send_after', v_after);
end $$;

-- 4. spam
create or replace function public.zella_spam_conversation_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind in ('detected', 'occurrence') and new.source_table in ('sms_messages', 'email_messages') then
    -- one a person already called not spam that day isn't asked about again
    if (select i.status from public.spam_incidents i where i.id = new.incident_id) in ('false_positive', 'resolved') then return null; end if;
    update public.conversations c set spam = 'review', updated_at = now()
     where c.business_id = new.business_id and c.spam is null
       and c.id = case new.source_table when 'sms_messages' then (select m.conversation_id from public.sms_messages m where m.id = new.source_id and m.business_id = new.business_id)
                                        else (select m.conversation_id from public.email_messages m where m.id = new.source_id and m.business_id = new.business_id) end;
  elsif new.kind = 'status' and new.to_status in ('confirmed_spam', 'false_positive') then
    update public.conversations c set spam = case when new.to_status = 'confirmed_spam' then 'spam' end, updated_at = now()
     where c.business_id = new.business_id and c.spam is distinct from case when new.to_status = 'confirmed_spam' then 'spam' end
       and c.id in (select m.conversation_id from public.spam_incident_events e join public.sms_messages m on e.source_table = 'sms_messages' and m.id = e.source_id and m.business_id = e.business_id
                     where e.incident_id = new.incident_id and e.kind in ('detected', 'occurrence')
                    union all
                    select m.conversation_id from public.spam_incident_events e join public.email_messages m on e.source_table = 'email_messages' and m.id = e.source_id and m.business_id = e.business_id
                     where e.incident_id = new.incident_id and e.kind in ('detected', 'occurrence')
                    union all   -- one a person marked, which has no message of its own
                    select x.id from public.spam_incidents i join public.conversations x on x.business_id = i.business_id and i.dedupe_key = 'conversation:' || x.id where i.id = new.incident_id);
  end if;
  return null;
exception when others then
  raise warning 'conversation spam mark skipped: %', sqlerrm;   -- never lose the incident, or the text it is about
  return null;
end $$;
drop trigger if exists zella_spam_conversation on public.spam_incident_events;
create trigger zella_spam_conversation after insert on public.spam_incident_events for each row execute function public.zella_spam_conversation_trg();

create or replace function public.zella_conversation_mark_spam(p_conversation_id uuid, p_spam boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c public.conversations; r record; v_sender text; v_kind text; v_incident uuid; v_want text := case when p_spam then 'spam' end;
  v_reason constant jsonb := jsonb_build_array(jsonb_build_object('code', 'marked_by_team', 'label', 'Marked as spam by your team', 'points', 0));
begin
  if p_spam is null then raise exception 'BAD_INPUT'; end if;
  select * into c from public.conversations where id = p_conversation_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  if c.channel = 'call' then raise exception 'NOT_A_MESSAGE'; end if;
  if c.spam is not distinct from v_want then return jsonb_build_object('spam', p_spam, 'changed', false); end if;

  -- the incidents about its texts and emails say the same as the person
  for r in select distinct i.id, i.status from public.spam_incidents i join public.spam_incident_events e on e.incident_id = i.id and e.kind in ('detected', 'occurrence')
            where i.business_id = c.business_id
              and ((e.source_table = 'sms_messages' and e.source_id in (select m.id from public.sms_messages m where m.conversation_id = c.id and m.business_id = c.business_id))
                or (e.source_table = 'email_messages' and e.source_id in (select m.id from public.email_messages m where m.conversation_id = c.id and m.business_id = c.business_id))) order by i.id loop
    v_incident := r.id;
    if r.status <> (case when p_spam then 'confirmed_spam' else 'false_positive' end) then
      perform public.zella_spam_review(r.id, case when p_spam then 'confirmed_spam' else 'false_positive' end, case when p_spam then 'Marked in Messages' end, false);
    end if;
  end loop;
  if p_spam and v_incident is null and c.channel in ('sms', 'email') then
    select case c.channel when 'sms' then public.zella_digits(k.phone) else lower(trim(k.email)) end into v_sender from public.customers k where k.id = c.customer_id and k.business_id = c.business_id;
    -- nobody knows the number yet (zella_message_suggestions): the number it wrote from
    if v_sender is null and c.channel = 'sms' then
      select public.zella_digits(m.from_number) into v_sender from public.sms_messages m where m.conversation_id = c.id and m.business_id = c.business_id and m.direction = 'inbound' order by m.created_at desc, m.id limit 1;
    end if;
    v_sender := coalesce(nullif(v_sender, ''), 'unknown'); v_kind := c.channel;
    -- risk low: nobody is alerted about something a person has just decided
    insert into public.spam_incidents as i (business_id, channel, sender, sender_display, customer_id, risk_score, risk_level, reasons, action, dedupe_key, first_seen_at, last_seen_at)
    values (c.business_id, v_kind, v_sender, left(v_sender, 120), c.customer_id, 0, 'low', v_reason, 'flagged', 'conversation:' || c.id, coalesce(c.last_inbound_at, now()), coalesce(c.last_inbound_at, now()))
    on conflict (business_id, dedupe_key) do update set updated_at = now() returning i.id into v_incident;
    perform public.zella_spam_review(v_incident, 'confirmed_spam', 'Marked in Messages', false);
  elsif not p_spam then
    select id into v_incident from public.spam_incidents where business_id = c.business_id and dedupe_key = 'conversation:' || c.id and status <> 'false_positive';
    if found then perform public.zella_spam_review(v_incident, 'false_positive', null, false); end if;
  end if;
  update public.conversations set spam = v_want, updated_at = now() where id = c.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (c.business_id, auth.uid(), case when p_spam then 'conversation.marked_spam' else 'conversation.marked_not_spam' end, 'conversation', c.id,
          jsonb_build_object('spam', c.spam), jsonb_build_object('spam', v_want));
  return jsonb_build_object('spam', p_spam, 'changed', true);
end $$;

-- 5. saved replies
create or replace function public.zella_saved_reply_save(p_business_id uuid, p_title text, p_body text, p_id uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_title text := trim(coalesce(p_title, '')); v_body text := trim(coalesce(p_body, ''));
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  if length(v_title) not between 1 and 60 or length(v_body) not between 1 and 1000 then raise exception 'BAD_INPUT'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_saved_reply:' || p_business_id, 0));   -- the limit and the titles, one at a time
  if exists (select 1 from public.message_templates t where t.business_id = p_business_id and t.key like 'saved\_reply\_%' and t.status = 'active'
              and lower(t.subject) = lower(v_title) and t.id is distinct from p_id) then raise exception 'TITLE_TAKEN'; end if;
  if p_id is null then
    if (select count(*) from public.message_templates t where t.business_id = p_business_id and t.key like 'saved\_reply\_%' and t.status = 'active') >= 100 then raise exception 'TOO_MANY'; end if;
    v_id := gen_random_uuid();
    -- a key is letters and underscores only, so the id's digits are written as letters
    insert into public.message_templates (id, business_id, key, channel, purpose, subject, body, created_by)
    values (v_id, p_business_id, 'saved_reply_' || translate(replace(v_id::text, '-', ''), '0123456789', 'ghijklmnop'), 'sms', 'transactional', v_title, v_body, auth.uid());
  else
    update public.message_templates set subject = v_title, body = v_body, version = version + 1
     where id = p_id and business_id = p_business_id and key like 'saved\_reply\_%' and status = 'active';
    if not found then raise exception 'NOT_FOUND'; end if;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'saved_reply.saved', 'message_template', v_id, jsonb_build_object('title', v_title, 'new', p_id is null));
  return v_id;
end $$;

create or replace function public.zella_saved_reply_remove(p_business_id uuid, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_title text;
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  update public.message_templates set status = 'archived' where id = p_id and business_id = p_business_id and key like 'saved\_reply\_%' and status = 'active' returning subject into v_title;
  if not found then return; end if;   -- already gone
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data)
  values (p_business_id, auth.uid(), 'saved_reply.removed', 'message_template', p_id, jsonb_build_object('title', v_title));
end $$;

-- 6. what couldn't be sent, and whose it was. zella_failed_work checks the role and decides what is on the list.
create or replace function public.zella_messages_failed(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w jsonb := public.zella_failed_work(p_business_id);
begin
  return (
    select coalesce(jsonb_agg(x.item || jsonb_build_object('type', x.kind, 'customer_id', x.customer_id, 'conversation_id', coalesce(x.conv, (
             select c.id from public.conversations c where c.business_id = p_business_id and c.customer_id = x.customer_id and c.channel = x.item ->> 'channel'
              order by c.last_message_at desc nulls last, c.created_at desc limit 1))) order by coalesce((x.item ->> 'unknown')::boolean, false) desc, coalesce(x.item ->> 'at', x.item ->> 'due_at') desc), '[]'::jsonb)
      from (select 'task' kind, i item, t.customer_id, null::uuid conv from jsonb_array_elements(w -> 'tasks') i left join public.followup_tasks t on t.id = (i ->> 'id')::uuid and t.business_id = p_business_id
            union all
            select 'reminder', i, t.customer_id, null from jsonb_array_elements(w -> 'reminders') i left join public.appointment_reminders t on t.id = (i ->> 'id')::uuid and t.business_id = p_business_id
            union all
            select 'social', i, c.customer_id, t.conversation_id from jsonb_array_elements(w -> 'social') i left join public.meta_outbox t on t.id = (i ->> 'id')::uuid and t.business_id = p_business_id
              left join public.conversations c on c.id = t.conversation_id and c.business_id = p_business_id) x);
end $$;

-- 7. does the receptionist answer texts by itself here
create or replace function public.zella_messages_ai(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o jsonb; v_live boolean := coalesce(public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb, false); v_regulated boolean;
begin
  if not public.zella_is_member(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  o := public.zella_ai_texting_offer(p_business_id);
  select coalesce(i.regulated, false) into v_regulated from public.businesses b left join public.industries i on i.id = b.industry_id where b.id = p_business_id;
  return jsonb_build_object('regulated', v_regulated,
    'answers', v_live and not v_regulated and (o ->> 'allowed')::boolean and exists (select 1 from public.business_ai_texting s where s.business_id = p_business_id and s.enabled),
    -- nobody is offered what isn't on sale yet
    'price', case when v_live and not v_regulated and o ->> 'offer' = 'addon' and not (o ->> 'addonActive')::boolean and public.zella_has_role(p_business_id, array['owner', 'admin'])
                  then jsonb_build_object('minor', o -> 'addonPriceMinor', 'currency', o ->> 'currency') end);
end $$;

do $$ declare f text; begin
  foreach f in array array['zella_messages_page(uuid,text,text,text,timestamptz,timestamptz,integer,jsonb)', 'zella_message_send(uuid,uuid,text,uuid,uuid,text,text)',
    'zella_conversation_mark_spam(uuid,boolean)', 'zella_saved_reply_save(uuid,text,text,uuid)', 'zella_saved_reply_remove(uuid,uuid)', 'zella_messages_failed(uuid)', 'zella_messages_ai(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;
revoke all on function public.zella_inbox_conv(uuid) from public, anon, authenticated;
revoke all on function public.zella_spam_conversation_trg() from public, anon, authenticated;

do $$ declare r record; begin
  for r in select * from pg_temp.mine() loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then
      raise exception 'VERSION_MISMATCH: stored % differs (md5 %)', r.sig, md5(pg_get_functiondef(to_regprocedure(r.sig)));
    end if;
  end loop;
end $$;
commit;
