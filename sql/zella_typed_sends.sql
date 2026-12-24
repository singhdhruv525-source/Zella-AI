-- Zella Voice: typed texts and emails, and the AI's own texts, are sent (owner, 24 Dec 2026: "first build the message sending"; REQ-CRM-06,
-- REQ-MSG-07, D-313, D-369, D-373).
-- WHY: Messages and the AI end by queueing a row in sms_messages or email_messages (zella_inbox_reply, zella_sms_queue_reply). No worker ever
--   took those rows: the senders take reminders, follow ups and team alerts only. With texting or email switched on, every reply would have
--   waited for ever, and the screen would have said "Waiting to be sent" (NN-11).
-- WHAT: the queue is the row itself (outbound, queued, of a conversation, without a worker's key); zella_typed_waiting lists it.
--   1. zella_typed_claim: what is due, the oldest first and in order within a conversation, each with its own claim token for 15 minutes.
--   2. zella_typed_begin: the last check, right before the provider, under the lock an opt out takes (NN-8): the person, the business (suspended,
--      message only, a failed payment), the channel's switch, the plan and its allowance, its own registered number or its email address, a paused
--      number range, and contact hours for a text that waited for the morning (D-373). Not allowed: blocked or failed, with the reason.
--   3. zella_typed_finish: what came of it. No clear answer is never sent again by itself (ARC-4): an email is asked for again as the same email
--      under its key (zella_email_send_begin), anything else is held for a person, with one alert. At most five tries.
--   4. zella_typed_settle, once a minute: a claim nobody finished; a message written while its channel is off becomes a dry run, so switching it on
--      never sends old messages; one more than 6 hours late fails, and a person decides.
--   5. zella_dispatch_typed_messages wakes the n8n workflow Message Sender as a message is queued and once a minute; never while both channels are off.
--   6. zella_typed_decide (owner, Admin, manager): send one that failed again, or say that one with an unclear answer went.
-- Replaces (archived in zella_function_archive): zella_failed_work and zella_messages_failed (they list these messages too), zella_sms_queue_reply
--   (a text held by a texting pause was dropped without a word; now TEXTING_PAUSED). Index: one small partial one on each table.
-- Version guard (DB-3): those three and every new function are the versions this file expects, or its own; otherwise VERSION_MISMATCH and nothing
--   changes. Read committed only, zella_schema_change lock, safe to run twice (DB-2). Sends nothing by itself: sms_live and email_live stay as they are.
-- NEEDS: sql/zella_crm_messages.sql (its send_after and zella_messages_failed).
-- TESTS: tests/typed_sends/run.sh (isolated Postgres, a fake provider). ROLLBACK: sql/rollback/zella_typed_sends_rollback.sql (exact).
-- DEPLOY: with the owner's approval (NN-4). Import and publish n8n/workflows/zella-message-sender.json before sms_live or email_live is switched on.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
  ('public.zella_sms_queue_reply(uuid,uuid,uuid,text)', '6285d497cfcd6401466a719c0470010a'),
  ('public.zella_failed_work(uuid)', '944f30c329732a27763e08f7920157eb'),
  ('public.zella_messages_failed(uuid)', '2f30267b16e73e644e081ac5fb621f2b'),
  ('public.zella_typed_due_at(jsonb,timestamptz)', '8e8d0a4a90fb2b5137488d9d7ae6fb5a'),
  ('public.zella_typed_live(text)', 'ef9587fb2914d2fba3ceb1f6a41fe592'),
  ('public.zella_typed_set(text,uuid,text,jsonb,jsonb)', 'cfb24fb66004c1b22dfb4d31e65ac113'),
  ('public.zella_typed_hold(text,uuid,uuid,text)', 'ed2e0b2292ea304be3faa6c0d423828a'),
  ('public.zella_typed_settle()', '9762c864e1b84a8448c80a5921450479'),
  ('public.zella_typed_claim(integer)', '73d9d902c150b273e9d1b51f2a7da6ef'),
  ('public.zella_typed_begin(text,uuid,uuid,text)', '758713687615e83199e76f7f3f7a75b8'),
  ('public.zella_typed_finish(text,uuid,uuid,text,text,text,text,integer)', '2c2c8717bceb5c7d2ef6a2e19f5184cc'),
  ('public.zella_dispatch_typed_messages()', '48ed270711a3dd8d6de4dc49c4497d8a'),
  ('public.zella_kick_typed_messages()', 'd6cfb386cc948c2e3c8ef8119bffcbe0'),
  ('public.zella_typed_decide(uuid,uuid,boolean)', 'efa2f9aef0916e51091022f972c40716') $$;
create function pg_temp.olds() returns table (sig text, want text) language sql as $$ values
  ('public.zella_sms_queue_reply(uuid,uuid,uuid,text)', '411ce017d690e0b3a632e1e0c4aa5de5'),
  ('public.zella_failed_work(uuid)', '757f9b58abc740f4609d27b812177f86'),
  ('public.zella_messages_failed(uuid)', '6a37f362c1de808057fe75cb2378bbba') $$;
do $$
declare v_mine integer; v_old integer; v_there integer;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)') is null or to_regprocedure('public.zella_email_send_begin(uuid,jsonb)') is null
     or to_regprocedure('public.zella_business_email_sender(uuid)') is null or to_regprocedure('public.zella_text_sender(uuid)') is null or to_regprocedure('public.zella_message_only(uuid)') is null
     or to_regprocedure('public.zella_contact_next(text,uuid,uuid,timestamptz,uuid,time,time)') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_mine from pg_temp.mine();
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_old from pg_temp.olds();
  select count(*) into v_there from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_typed_due_at', 'zella_typed_live', 'zella_typed_set', 'zella_typed_hold', 'zella_typed_settle', 'zella_typed_claim', 'zella_typed_begin', 'zella_typed_finish', 'zella_dispatch_typed_messages', 'zella_kick_typed_messages', 'zella_typed_decide');
  if v_old = 3 and v_there = 0 and to_regclass('public.zella_typed_waiting') is null then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    select 'zella_typed_sends', sig, pg_get_functiondef(to_regprocedure(sig)), want from pg_temp.olds();
  elsif v_mine = 14 and v_there = 11 and md5(pg_get_viewdef(to_regclass('public.zella_typed_waiting'))) = '1644793f307dadda58b1afde7e19843d' then
    if (select count(*) from pg_temp.olds() o join public.zella_function_archive z on z.migration = 'zella_typed_sends' and z.signature = o.sig and z.definition_md5 = o.want) <> 3 then
      raise exception 'VERSION_MISMATCH: an archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: a function is neither the version this file replaces nor this file''s';
  end if;
end $$;

-- ---------- Which rows are ours, and when one is due ----------
-- A typed text or email, or the AI's own text, waits as a queued row of its conversation. A row another worker logged carries a key.
create or replace function public.zella_typed_due_at(p_meta jsonb, p_created timestamptz) returns timestamptz
language sql stable set search_path = public as $$
  select greatest(coalesce((p_meta ->> 'due_at')::timestamptz, p_created), (p_meta ->> 'send_after')::timestamptz, (p_meta #>> '{typed,retry_at}')::timestamptz);
$$;

-- Both channels as one list. lease: a worker has it; begun: the provider may have been asked.
create or replace view public.zella_typed_waiting with (security_invoker = true) as
  select 'sms'::text as channel, m.id, m.business_id, m.customer_id, m.conversation_id, m.created_at, m.metadata,
         public.zella_typed_due_at(m.metadata, m.created_at) as due_at, (m.metadata #>> '{typed,until}')::timestamptz as lease
    from public.sms_messages m
   where m.direction = 'outbound' and m.status = 'queued' and m.conversation_id is not null and not m.metadata ? 'dedupe_key' and not m.metadata ? 'send_unknown'
  union all
  select 'email', e.id, e.business_id, e.customer_id, e.conversation_id, e.created_at, e.metadata,
         public.zella_typed_due_at(e.metadata, e.created_at), (e.metadata #>> '{typed,until}')::timestamptz
    from public.email_messages e
   where e.direction = 'outbound' and e.status = 'queued' and e.conversation_id is not null and not e.metadata ? 'dedupe_key' and not e.metadata ? 'send_unknown';

create or replace function public.zella_typed_live(p_channel text) returns boolean
language sql stable security definer set search_path = public as $$
  select case p_channel when 'sms' then coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false)
                        when 'email' then coalesce(public.zella_setting('email_live', 'false'::jsonb) = 'true'::jsonb, false) else false end;
$$;

-- One write for both tables: its status, its words about it, and our own notes (null: the claim is over).
create or replace function public.zella_typed_set(p_channel text, p_id uuid, p_status text, p_add jsonb, p_typed jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_channel = 'sms' then
    update public.sms_messages set status = p_status, updated_at = now(), sent_at = case when p_status = 'sent' then coalesce(sent_at, now()) else sent_at end,
           metadata = (metadata - 'typed') || coalesce(p_add, '{}'::jsonb) || case when p_typed is null then '{}'::jsonb else jsonb_build_object('typed', p_typed) end where id = p_id;
  else
    update public.email_messages set status = p_status, updated_at = now(), sent_at = case when p_status = 'sent' then coalesce(sent_at, now()) else sent_at end,
           metadata = (metadata - 'typed') || coalesce(p_add, '{}'::jsonb) || case when p_typed is null then '{}'::jsonb else jsonb_build_object('typed', p_typed) end where id = p_id;
  end if;
end $$;

-- No clear answer: it may have gone. Kept as it is, never sent again by itself; a person says what became of it (ARC-4).
create or replace function public.zella_typed_hold(p_channel text, p_id uuid, p_business_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_typed_set(p_channel, p_id, 'queued', jsonb_build_object('send_unknown', true, 'error', left(coalesce(nullif(btrim(p_reason), ''), 'No clear answer from the provider.'), 300)), null);
  perform public.zella_platform_alert('typed_message_unknown', 'A message to a customer may or may not have been sent',
    'The provider gave no clear answer, so it may have gone out. It is never sent again by itself. The business sees it under Messages, Failed, and says whether to send it again.',
    'warning', p_business_id, 'typed_message_unknown:' || p_id, jsonb_build_object('message_id', p_id, 'channel', p_channel));
end $$;

-- ---------- Tidying: what a worker left behind, what is switched off, what came too late ----------
create or replace function public.zella_typed_settle() returns void
language plpgsql security definer set search_path = public as $$
declare w record; t jsonb; v_n integer;
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  for w in select v.channel, v.id from public.zella_typed_waiting v
            where (v.lease is not null and v.lease < now()) or (v.lease is null and v.due_at <= now() and (not public.zella_typed_live(v.channel) or v.due_at < now() - interval '6 hours'))
            order by v.created_at limit 200 loop
    if w.channel = 'sms' then perform 1 from public.sms_messages where id = w.id for update skip locked; else perform 1 from public.email_messages where id = w.id for update skip locked; end if;
    continue when not found;
    select * into w from public.zella_typed_waiting v where v.channel = w.channel and v.id = w.id;   -- as it is now it is locked
    continue when not found;
    t := coalesce(w.metadata -> 'typed', '{}'::jsonb); v_n := coalesce((t ->> 'tries')::integer, 0);
    if w.lease is not null then
      continue when w.lease >= now();
      -- the worker stopped. Not begun: nothing was asked, so it goes again. Begun: an email under a key is asked again as the same email; the rest may have gone
      if coalesce((t ->> 'begun')::boolean, false) and not w.metadata ? 'send' then
        perform public.zella_typed_hold(w.channel, w.id, w.business_id, 'The worker stopped before the provider''s answer was read; it may have been sent.');
      elsif v_n >= 5 then
        if w.metadata ? 'send' then perform public.zella_typed_hold(w.channel, w.id, w.business_id, 'The email provider never gave a clear answer; it may have been sent.');
        else perform public.zella_typed_set(w.channel, w.id, 'failed', jsonb_build_object('error', 'stuck'), null); end if;
      else
        perform public.zella_typed_set(w.channel, w.id, 'queued', null, jsonb_build_object('tries', v_n, 'retry_at', now()));
      end if;
    elsif w.metadata ? 'send' then
      continue;   -- an email already asked for under a key: zella_email_send_begin ends it
    elsif not public.zella_typed_live(w.channel) then
      perform public.zella_typed_set(w.channel, w.id, 'dry_run', jsonb_build_object('dry_run', true, 'reason', w.channel || '_not_live'), null);
    elsif w.due_at < now() - interval '6 hours' then   -- hours late it would no longer make sense: a person decides
      perform public.zella_typed_set(w.channel, w.id, 'failed', jsonb_build_object('error', 'not_sent_in_time'), null);
    end if;
  end loop;
end $$;

-- ---------- The worker's three steps ----------
-- 1. Take what is due, the oldest first. A message waits while an earlier one of its conversation is out or waits to be tried again.
create or replace function public.zella_typed_claim(p_limit integer default 10) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record; v_token text; v_out jsonb := '[]'::jsonb; v_ids uuid[] := '{}';
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_typed_settle();
  perform pg_advisory_xact_lock(hashtextextended('zella_typed_claim', 0));   -- two runs never split one conversation
  for w in select v.* from public.zella_typed_waiting v where v.lease is null and v.due_at <= now() and public.zella_typed_live(v.channel)
            order by v.created_at, v.id limit least(greatest(coalesce(p_limit, 10), 1), 20) loop
    continue when exists (select 1 from public.zella_typed_waiting x where x.conversation_id = w.conversation_id and x.id <> w.id and (x.created_at, x.id) < (w.created_at, w.id)
                            and not x.id = any (v_ids) and (x.lease is not null or x.metadata #> '{typed,retry_at}' is not null or x.due_at <= now()));
    if w.channel = 'sms' then perform 1 from public.sms_messages where id = w.id and status = 'queued' for update skip locked;
    else perform 1 from public.email_messages where id = w.id and status = 'queued' for update skip locked; end if;
    continue when not found;
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    perform public.zella_typed_set(w.channel, w.id, 'queued', null, jsonb_build_object('token', encode(sha256(convert_to(v_token, 'UTF8')), 'hex'),
      'until', now() + interval '15 minutes', 'tries', coalesce((w.metadata #>> '{typed,tries}')::integer, 0) + 1));
    v_ids := v_ids || w.id;
    v_out := v_out || jsonb_build_array(jsonb_build_object('channel', w.channel, 'message_id', w.id, 'business_id', w.business_id, 'claim_token', v_token));
  end loop;
  return v_out;
end $$;

-- 2. The last check, right before the provider: who it goes to, whether it may go, and from which number or address. "send" comes with
--    everything to send; "done" means the database has already said why not, or when.
create or replace function public.zella_typed_begin(p_channel text, p_message_id uuid, p_business_id uuid, p_claim_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record; b public.businesses; t jsonb; s jsonb; v_out text; v_why text; v_later timestamptz; v_gate jsonb; v_to text; v_text text; v_subject text; v_html text; v_cust uuid;
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  if p_channel is null or p_channel not in ('sms', 'email') then raise exception 'BAD_CHANNEL'; end if;
  select v.customer_id into v_cust from public.zella_typed_waiting v where v.channel = p_channel and v.id = p_message_id and v.business_id = p_business_id;
  -- the person first, then the message: the order an opt out and an erasure take them in (NN-8)
  if v_cust is not null then v_out := public.zella_send_refused(p_business_id, v_cust, p_channel, 'transactional', '{}'::jsonb); else v_out := 'customer_missing'; end if;
  if p_channel = 'sms' then perform 1 from public.sms_messages where id = p_message_id for update; else perform 1 from public.email_messages where id = p_message_id for update; end if;
  select * into w from public.zella_typed_waiting v where v.channel = p_channel and v.id = p_message_id;
  t := w.metadata -> 'typed';
  if w.id is null or w.business_id is distinct from p_business_id or w.lease is null or w.lease < now() or p_claim_token is null
     or t ->> 'token' is distinct from encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') or coalesce((t ->> 'begun')::boolean, false) then
    return jsonb_build_object('state', 'done', 'reason', 'claim_lost');
  end if;
  if v_out is not null then
    if w.metadata ? 'send' then perform public.zella_typed_hold(p_channel, w.id, w.business_id, 'The person opted out, and an earlier try was never answered; that email may have been sent.');
    else perform public.zella_typed_set(p_channel, w.id, 'blocked', jsonb_build_object('error', v_out), null); end if;
    return jsonb_build_object('state', 'done', 'reason', v_out);
  end if;
  select * into b from public.businesses where id = p_business_id;
  if b.suspended_at is not null or b.cancelled_at is not null then v_why := 'business_not_available';
  elsif public.zella_message_only(p_business_id) then v_why := 'message_only';   -- a failed payment too
  elsif not public.zella_typed_live(p_channel) then v_why := p_channel || '_not_live';
  else
    v_gate := public.zella_message_gate(p_business_id, p_channel, 'typed_message');
    if not (v_gate ->> 'allow')::boolean then v_why := case when v_gate ->> 'reason' = 'no_active_plan' then 'no_active_plan' else 'allowance_used' end; end if;
  end if;
  if v_why is null and p_channel = 'sms' then
    s := public.zella_text_sender(p_business_id); v_why := s ->> 'reason';
    if v_why is null and public.zella_texting_paused(p_business_id) then v_later := now() + interval '15 minutes'; end if;
  elsif v_why is null then
    s := public.zella_business_email_sender(p_business_id);
    if nullif(s ->> 'from', '') is null then v_why := 'sender_address_not_set'; else v_later := (s ->> 'pace_until')::timestamptz; end if;
  end if;
  -- taken together with an earlier one that didn't go after all: it waits for that one, so a conversation keeps its order
  if v_why is null and v_later is null and exists (select 1 from public.zella_typed_waiting x where x.conversation_id = w.conversation_id and x.id <> w.id and (x.created_at, x.id) < (w.created_at, w.id)
       and (x.lease is not null or x.metadata #> '{typed,retry_at}' is not null or x.due_at <= now())) then v_later := now(); end if;
  -- it waited for the morning: a try hours later waits again
  if v_why is null and v_later is null and w.metadata ? 'send_after' then
    v_later := public.zella_contact_next('service', p_business_id, w.customer_id, now());
    if v_later is null then v_why := 'no_allowed_time'; elsif v_later <= now() then v_later := null; end if;
  end if;
  if v_why is null and v_later is null and p_channel = 'sms' then
    select public.zella_sms_destination(m.to_number), m.message_body into v_to, v_text from public.sms_messages m where m.id = w.id;
    if v_to is null then v_why := 'no_valid_phone';
    elsif (public.zella_sms_range_check(v_to) ->> 'held')::boolean then v_later := now() + interval '15 minutes'; end if;   -- a paused number range
  end if;
  if v_why is not null then
    if w.metadata ? 'send' then perform public.zella_typed_hold(p_channel, w.id, w.business_id, 'An earlier try was never answered, and it can''t be sent now (' || v_why || ').');
    else perform public.zella_typed_set(p_channel, w.id, 'failed', jsonb_build_object('error', v_why), null); end if;
    return jsonb_build_object('state', 'done', 'reason', v_why);
  elsif v_later is not null then   -- not a try: nothing was asked. due_at too, so waiting here never makes it "too late"
    perform public.zella_typed_set(p_channel, w.id, 'queued', jsonb_build_object('due_at', v_later), jsonb_build_object('tries', greatest((t ->> 'tries')::integer - 1, 0), 'retry_at', v_later));
    return jsonb_build_object('state', 'done', 'reason', 'later');
  end if;
  if p_channel = 'sms' then
    update public.sms_messages set from_number = s ->> 'from', updated_at = now(), metadata = jsonb_set(metadata, '{typed,begun}', 'true') where id = w.id;
    return jsonb_build_object('state', 'send', 'channel', 'sms', 'from', s ->> 'from', 'to', v_to, 'text', v_text);
  end if;
  select m.to_email, coalesce(nullif(btrim(regexp_replace(m.subject, '[\r\n]+', ' ', 'g')), ''), 'Your message'), coalesce(m.body_text, '') into v_to, v_subject, v_text from public.email_messages m where m.id = w.id;
  v_html := replace(replace(replace(replace(replace(v_text, '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;');
  v_html := '<p>' || replace(replace(replace(v_html, E'\r\n', E'\n'), E'\n\n', '</p><p>'), E'\n', '<br>') || '</p>';
  -- a second try goes the way the first did, whatever changed since: it is the same email
  if w.metadata ? 'send' then s := s || jsonb_build_object('transport', 'resend'); end if;
  update public.email_messages set from_email = s ->> 'from', updated_at = now(), metadata = jsonb_set(metadata, '{typed,begun}', 'true')
         || jsonb_build_object('transport', s ->> 'transport', 'sender_route', s ->> 'sender_route') where id = w.id;
  return jsonb_build_object('state', 'send', 'channel', 'email', 'transport', s ->> 'transport', 'from', s ->> 'from', 'from_name', s ->> 'from_name', 'reply_to', s ->> 'reply_to',
    'to', v_to, 'subject', v_subject, 'text', v_text, 'html', v_html);
end $$;

-- 3. What came of it. sent; refused (the provider said no); blocked (the carrier has a STOP); unknown (it may have gone); again (the same email under
--    its key); retry (nothing was taken); mailbox (its limit or sign in: goes through the other route); settled (the database already wrote it).
create or replace function public.zella_typed_finish(p_channel text, p_message_id uuid, p_business_id uuid, p_claim_token text, p_result text,
  p_external_id text default null, p_error text default null, p_minutes integer default 15) returns text
language plpgsql security definer set search_path = public as $$
declare v_meta jsonb; v_status text; v_biz uuid; t jsonb; v_err text := left(nullif(btrim(p_error), ''), 300); v_wait interval := make_interval(mins => least(greatest(coalesce(p_minutes, 15), 1), 60));
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  if p_result is null or p_result not in ('sent', 'refused', 'blocked', 'unknown', 'again', 'retry', 'mailbox', 'settled') then raise exception 'BAD_RESULT'; end if;
  if p_channel = 'sms' then select metadata, status, business_id into v_meta, v_status, v_biz from public.sms_messages where id = p_message_id and direction = 'outbound' for update;
  elsif p_channel = 'email' then select metadata, status, business_id into v_meta, v_status, v_biz from public.email_messages where id = p_message_id and direction = 'outbound' for update;
  else raise exception 'BAD_CHANNEL'; end if;
  t := v_meta -> 'typed';
  if v_biz is null or v_biz is distinct from p_business_id or p_claim_token is null or t ->> 'token' is distinct from encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') then return 'CLAIM_LOST'; end if;
  if p_result = 'settled' and v_status <> 'queued' then perform public.zella_typed_set(p_channel, p_message_id, v_status, null, null); return v_status; end if;
  if p_result = 'settled' then p_result := 'retry'; end if;
  if p_result = 'sent' then
    -- also when an opt out came while the provider had it: it went, so it says so; the next one doesn't go
    if v_status = 'blocked' then perform public.zella_typed_set(p_channel, p_message_id, 'sent', jsonb_build_object('error', null), null);
      if p_channel = 'sms' then update public.sms_messages set external_message_id = left(p_external_id, 200) where id = p_message_id; else update public.email_messages set external_message_id = left(p_external_id, 200) where id = p_message_id; end if;
      return 'sent';
    end if;
    if p_channel = 'sms' then perform public.zella_update_outbound_sms(p_message_id, 'sent', p_external_id, null); else perform public.zella_update_outbound_email(p_message_id, 'sent', p_external_id, null); end if;
    perform public.zella_typed_set(p_channel, p_message_id, 'sent', null, null);
    return 'sent';
  end if;
  if v_status <> 'queued' then perform public.zella_typed_set(p_channel, p_message_id, v_status, null, null); return v_status; end if;   -- an opt out ended it meanwhile
  if p_result = 'blocked' and p_channel = 'sms' then
    perform public.zella_update_outbound_sms(p_message_id, 'blocked', null, v_err);   -- records the carrier's STOP as an opt out here too
    perform public.zella_typed_set(p_channel, p_message_id, 'blocked', null, null); return 'blocked';
  elsif p_result in ('refused', 'blocked') then
    perform public.zella_typed_set(p_channel, p_message_id, 'failed', jsonb_build_object('error', coalesce(v_err, 'refused')), null); return 'failed';
  elsif p_result = 'unknown' then
    perform public.zella_typed_hold(p_channel, p_message_id, v_biz, v_err); return 'unknown';
  elsif p_result = 'mailbox' then
    if p_channel <> 'email' or v_err is null or v_err not in ('quota', 'sign_in') then raise exception 'BAD_RESULT'; end if;
    perform public.zella_business_email_mailbox_refused(p_message_id, v_err);   -- tells the business once a day and closes the mailbox route
    update public.email_messages set metadata = metadata - 'transport' - 'sender_route' - 'error' where id = p_message_id;
    perform public.zella_typed_set(p_channel, p_message_id, 'queued', null, jsonb_build_object('tries', t -> 'tries', 'retry_at', now())); return 'queued';
  end if;
  -- again, retry: at most five tries
  if coalesce((t ->> 'tries')::integer, 1) >= 5 then
    if p_result = 'again' or v_meta ? 'send' then perform public.zella_typed_hold(p_channel, p_message_id, v_biz, v_err); return 'unknown'; end if;
    perform public.zella_typed_set(p_channel, p_message_id, 'failed', jsonb_build_object('error', coalesce(v_err, 'stuck')), null); return 'failed';
  end if;
  perform public.zella_typed_set(p_channel, p_message_id, 'queued', null, jsonb_build_object('tries', t -> 'tries', 'retry_at', now() + v_wait));
  return 'queued';
end $$;

-- ---------- Waking the worker ----------
-- As a message is queued, and once a minute for what falls due later. Nothing is asked of the worker while a channel is off.
create or replace function public.zella_dispatch_typed_messages() returns text
language plpgsql security definer set search_path = public as $$
declare v_base text := nullif(trim(public.zella_setting('n8n_base_url', '""'::jsonb) #>> '{}'), ''); v_secret text; n integer;
begin
  if not (public.zella_typed_live('sms') or public.zella_typed_live('email')) then return 'not_live'; end if;
  if not coalesce(public.zella_setting('n8n_dispatch_enabled', 'true'::jsonb) = 'true'::jsonb, true) then return 'switched_off'; end if;
  if v_base is null or v_base !~ '^https://' then return 'not_set_up'; end if;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_n8n_secret' limit 1;
  if v_secret is null or v_secret = '' then return 'no_secret'; end if;
  select count(*) into n from public.zella_typed_waiting v where v.lease is null and v.due_at <= now() and public.zella_typed_live(v.channel);
  if n = 0 then return 'nothing_due'; end if;
  for i in 1 .. least(ceil(n / 10.0)::integer, 5) loop
    perform net.http_post(url := v_base || '/webhook/zella/run/message-sender', headers := jsonb_build_object('Content-Type', 'application/json', 'X-Zella-Secret', v_secret),
                          body := '{}'::jsonb, timeout_milliseconds := 25000);
  end loop;
  return 'called';
end $$;

create or replace function public.zella_kick_typed_messages() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_dispatch_typed_messages();
  return null;
exception when others then
  raise warning 'zella_kick_typed_messages: %', sqlstate;   -- waking the worker never stops the message from being saved; the minute's run finds it
  return null;
end $$;

-- ---------- Failed, and what a person does about it ----------
create or replace function public.zella_failed_work(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object(
    /* zella_send_unknown: each list is the newest 50, and a follow up says why it failed */
    'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'channel', channel, 'outcome', outcome, 'error', outcome_notes, 'at', updated_at) order by updated_at desc)
                         from (select * from public.followup_tasks where business_id = p_business_id and status = 'failed' and updated_at > now() - interval '7 days' order by updated_at desc limit 50) t), '[]'::jsonb),
    'reminders', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'channel', channel, 'error', error, 'due_at', due_at) order by due_at desc)
                         from (select * from public.appointment_reminders where business_id = p_business_id and status = 'failed' and due_at > now() - interval '7 days' order by due_at desc limit 50) t), '[]'::jsonb),
    /* zella_send_unknown: a reply that may have been sent stays listed until someone says, first and with its own room: newer failures never hide it */
    'social', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'channel', channel, 'error', last_error, 'at', created_at, 'unknown', status = 'unknown') order by status = 'unknown' desc, created_at desc)
                         from ((select * from public.meta_outbox where business_id = p_business_id and status = 'unknown' order by created_at limit 50)
                               union all (select * from public.meta_outbox where business_id = p_business_id and status = 'failed' and created_at > now() - interval '7 days' order by created_at desc limit 50)) t), '[]'::jsonb),
    /* zella_typed_sends: texts and emails typed in Messages, and the AI's own texts */
    'messages', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'channel', channel, 'error', coalesce(error, 'delivery_failed'), 'at', at, 'unknown', unknown) order by unknown desc, at desc)
       from ((select id, 'sms' channel, metadata ->> 'error' error, updated_at at, true unknown from public.sms_messages where business_id = p_business_id and direction = 'outbound' and status = 'queued' and conversation_id is not null and metadata ? 'send_unknown' order by updated_at limit 50)
             union all (select id, 'email', metadata ->> 'error', updated_at, true from public.email_messages where business_id = p_business_id and direction = 'outbound' and status = 'queued' and conversation_id is not null and metadata ? 'send_unknown' order by updated_at limit 50)
             union all (select id, 'sms', metadata ->> 'error', updated_at, false from public.sms_messages where business_id = p_business_id and direction = 'outbound' and status = 'failed' and conversation_id is not null and not metadata ? 'dedupe_key' and updated_at > now() - interval '7 days' order by updated_at desc limit 50)
             union all (select id, 'email', metadata ->> 'error', updated_at, false from public.email_messages where business_id = p_business_id and direction = 'outbound' and status = 'failed' and conversation_id is not null and not metadata ? 'dedupe_key' and updated_at > now() - interval '7 days' order by updated_at desc limit 50)) m), '[]'::jsonb));
end $$;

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
              left join public.conversations c on c.id = t.conversation_id and c.business_id = p_business_id
            union all
            select 'message', i, coalesce(m.customer_id, e.customer_id), coalesce(m.conversation_id, e.conversation_id) from jsonb_array_elements(w -> 'messages') i
              left join public.sms_messages m on m.id = (i ->> 'id')::uuid and m.business_id = p_business_id left join public.email_messages e on e.id = (i ->> 'id')::uuid and e.business_id = p_business_id) x);
end $$;

-- Send it again, or say it went. Owner, Admin, manager, as for every other failure. Again starts afresh: a new try, a new key.
create or replace function public.zella_typed_decide(p_business_id uuid, p_id uuid, p_sent boolean) returns text
language plpgsql security definer set search_path = public as $$
declare v_channel text := 'sms'; m record; v_after timestamptz;
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_sent is null then raise exception 'INVALID_INPUT'; end if;
  if not p_sent and coalesce((public.zella_payment_stop_note(p_business_id, 'writes') ->> 'enforced')::boolean, false) then raise exception 'PAYMENT_REQUIRED'; end if;
  select id, status, metadata, customer_id, conversation_id into m from public.sms_messages where id = p_id and business_id = p_business_id and direction = 'outbound' for update;
  if m.id is null then
    v_channel := 'email';
    select id, status, metadata, customer_id, conversation_id into m from public.email_messages where id = p_id and business_id = p_business_id and direction = 'outbound' for update;
  end if;
  if m.id is null or m.conversation_id is null or m.metadata ? 'dedupe_key' or not (m.metadata ? 'send_unknown' and m.status = 'queued' or not p_sent and m.status = 'failed') then raise exception 'NOT_RETRYABLE'; end if;
  if p_sent then
    if v_channel = 'sms' then update public.sms_messages set status = 'sent', sent_at = coalesce(sent_at, now()), updated_at = now(), metadata = metadata - 'send_unknown' - 'error' where id = m.id;
    else update public.email_messages set status = 'sent', sent_at = coalesce(sent_at, now()), updated_at = now(), metadata = metadata - 'send_unknown' - 'error' where id = m.id; end if;
  else
    if not public.zella_can_contact(p_business_id, m.customer_id, v_channel, 'transactional') then raise exception 'OPTED_OUT'; end if;
    if m.metadata ? 'send_after' then v_after := public.zella_contact_next('service', p_business_id, m.customer_id, now()); if v_after is null then raise exception 'NO_ALLOWED_TIME'; end if; end if;
    m.metadata := (m.metadata - 'send_unknown' - 'error' - 'delivery_error' - 'send' - 'transport' - 'sender_route' - 'typed' - 'send_after') || jsonb_build_object('due_at', now())
                  || case when v_after > now() then jsonb_build_object('send_after', v_after) else '{}'::jsonb end;
    if v_channel = 'sms' then update public.sms_messages set status = 'queued', external_message_id = null, sent_at = null, updated_at = now(), metadata = m.metadata where id = m.id;
    else update public.email_messages set status = 'queued', external_message_id = null, sent_at = null, updated_at = now(), metadata = m.metadata where id = m.id; end if;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), case when p_sent then 'message.marked_sent' else 'failed_work_retried' end, case v_channel when 'sms' then 'sms_message' else 'email_message' end, m.id, jsonb_build_object('kind', 'message'));
  begin perform public.zella_dispatch_typed_messages(); exception when others then null; end;
  return case when p_sent then 'sent' else 'queued' end;
end $$;

-- ---------- A text held by a texting pause is refused, not lost ----------
do $do$
declare d text := pg_get_functiondef('public.zella_sms_queue_reply(uuid,uuid,uuid,text)'::regprocedure);
begin
  if position('TEXTING_PAUSED' in d) = 0 then
    execute replace(d, $a$  returning id into v_sms;
$a$, $b$  returning id into v_sms;
  if v_sms is null then raise exception 'TEXTING_PAUSED'; end if;   /* zella_typed_sends: held by zella_texting_pause_guard; never said to be waiting when nothing was kept */
$b$);
  end if;
end $do$;

create index if not exists sms_messages_typed_waiting_idx on public.sms_messages (created_at) where direction = 'outbound' and status = 'queued' and conversation_id is not null;
create index if not exists email_messages_typed_waiting_idx on public.email_messages (created_at) where direction = 'outbound' and status = 'queued' and conversation_id is not null;

do $$ declare f text; begin
  foreach f in array array['zella_typed_due_at(jsonb,timestamptz)', 'zella_typed_live(text)', 'zella_typed_set(text,uuid,text,jsonb,jsonb)', 'zella_typed_hold(text,uuid,uuid,text)', 'zella_typed_settle()', 'zella_typed_claim(integer)', 'zella_typed_begin(text,uuid,uuid,text)', 'zella_typed_finish(text,uuid,uuid,text,text,text,text,integer)', 'zella_dispatch_typed_messages()', 'zella_kick_typed_messages()', 'zella_typed_decide(uuid,uuid,boolean)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
grant execute on function public.zella_typed_decide(uuid, uuid, boolean) to authenticated;
revoke all on public.zella_typed_waiting from public, anon, authenticated, service_role;
comment on view public.zella_typed_waiting is 'Typed texts and emails, and the AI''s own texts, still to be sent (sql/zella_typed_sends.sql). Read only by its own functions.';

create or replace trigger zella_kick_typed_messages after insert on public.sms_messages for each row
  when (new.direction = 'outbound' and new.status = 'queued' and new.conversation_id is not null and not new.metadata ? 'dedupe_key') execute function public.zella_kick_typed_messages();
create or replace trigger zella_kick_typed_messages after insert on public.email_messages for each row
  when (new.direction = 'outbound' and new.status = 'queued' and new.conversation_id is not null and not new.metadata ? 'dedupe_key') execute function public.zella_kick_typed_messages();
do $$ begin
  if to_regnamespace('cron') is not null and not exists (select 1 from cron.job where jobname = 'zella_typed_messages') then
    perform cron.schedule('zella_typed_messages', '* * * * *', 'select public.zella_typed_settle(); select public.zella_dispatch_typed_messages()');
  end if;
end $$;

do $$ declare r record; begin
  for r in select * from pg_temp.mine() loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then raise exception 'VERSION_MISMATCH: stored % differs (md5 %)', r.sig, md5(pg_get_functiondef(to_regprocedure(r.sig))); end if;
  end loop;
  if md5(pg_get_viewdef('public.zella_typed_waiting'::regclass)) <> '1644793f307dadda58b1afde7e19843d' then raise exception 'VERSION_MISMATCH: stored zella_typed_waiting differs (md5 %)', md5(pg_get_viewdef('public.zella_typed_waiting'::regclass)); end if;
end $$;
commit;
