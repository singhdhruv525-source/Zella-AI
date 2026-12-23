-- Zella Voice: an opt-out always wins at the moment of sending (NN-8; REQ-AUT-06 the dispatch boundary, REQ-AUT-07, REQ-MSG-02;
--   audit R4-1, 23 Dec 2026).
-- WHY: whether a person may be contacted was checked when a message was prepared, not at the last step before the provider. A
--   STOP or unsubscribe between the two was recorded, and the message still went. Nothing ended the messages already waiting.
-- WHAT:
--   1. zella_send_refused(business, customer, channel, purpose, item, number): the one last check. It takes the person's lock alone
--      (their phone, email and customer: zella_contact_address_lock), then asks zella_can_contact again; 'opted_out', or 'cancelled' when the
--      claimed reminder or follow up was cancelled meanwhile. A text with no customer (a team alert) is not a customer message.
--   2. It runs in the step right before each provider: zella_log_outbound_sms (Telnyx), zella_log_outbound_email and then
--      zella_email_send_begin (Resend) or zella_business_email_mailbox_credentials (the business's mailbox),
--      zella_call_attempt_begin (Vapi) and zella_meta_send_token (Meta). A refusal sends nothing, finishes the item as 'opted_out'
--      (never retried, failed or billed) and marks an email already logged as blocked. An email with an earlier try that was
--      never answered may have gone out, so it is held for a person as before (ARC-4).
--   3. Every opt-out takes the same lock, shared with other opt-outs (trigger aaa_zella_opt_out_lock on contact_consents and on the
--      do not contact boxes of customers), so whichever page, reply, import, merge or erasure writes it is covered. So one of the two is always first: a message never leaves after an opt-out is saved.
--      One already handed to a provider can't be called back.
--   4. The opt-out ends what is waiting for that person, business, channel and purpose (zella_opt_out_cancel; triggers
--      zzz_zella_opt_out_cancel and zzz_zella_opt_out_flags): reminders and follow ups, waiting or claimed (their claim is void),
--      callbacks for calls, typed replies and social replies still queued. One that the claims would have sent another way (a text
--      for someone who can be emailed) goes that way, as they already did. Anything handed to a provider or held as unknown stays.
-- LOCK ORDER of a send: the customer (key share, which no opt-out blocks), phone, email, customer lock, the item, the message; it holds
--   nothing an opt-out needs while it waits for one, and opt-outs never block each other here. The opt-out never waits for
--   an item someone else holds (skip locked: the last check refuses that one), and a fault while ending waiting work never
--   stops the opt-out itself: one alert (opt_out_cancel_failed).
-- NOT HERE: who may be contacted (zella_can_contact) is unchanged. Contact hours are still checked when claimed.
-- VERSION GUARD (DB-3): the six functions replaced are the versions after sql/zella_send_unknown.sql, or this file's; archived first.
--   VERSION_MISMATCH otherwise, nothing changed. Read committed, zella_schema_change lock, safe to run twice (DB-2). No data changes.
-- TESTS: tests/opt_out_at_send/run.sh (isolated Postgres only); n8n/test.mjs. ROLLBACK: sql/rollback/zella_opt_out_at_send_rollback.sql.
-- DEPLOY: with the owner's approval (NN-4), after zella_send_unknown and zella_email_same_key, then the workflows (n8n). Works with
--   the workflows of before too: they read a refusal as a repeat and send nothing.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $$
declare f record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.outbound_call_attempts') is null
     or to_regprocedure('public.zella_can_contact(uuid,uuid,text,text)') is null or to_regprocedure('public.zella_contact_class(text,text)') is null
     or to_regprocedure('public.zella_text_item_finish(uuid,jsonb,boolean,text)') is null or to_regprocedure('public.zella_digits(text)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values ('public.zella_contact_address_lock(uuid,text,text,uuid,boolean)', 'af2a226f27b26459b2ee8b57a0ad9359'), ('public.zella_item_purpose(text)', 'bf8559f6403f354abc3d859cedd5dbda'),
      ('public.zella_send_purpose(uuid,jsonb)', '333360b0bbc374398da21fb065fcd177'), ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', '7acbfad3da949b9e64eb44ee17bd4105'),
      ('public.zella_opt_out_cancel(uuid,uuid,text[],text)', 'd7b69daca05d2d38086e4432ddf34699'), ('public.zella_opt_out_lock_trg()', 'aba2d5879e90c8723d5c9f9f45094c2e'),
      ('public.zella_opt_out_cancel_trg()', '9f687aefeafdd0daac000df9258ccf1e'), ('public.zella_opt_out_flags_trg()', '6d0e71639baef8c7fa283daecfb58865')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
end $$;

-- the lock on one person at one business, always in the order phone, email, customer. A send takes it alone (p_alone); opt-outs
-- share it, so one opt-out never waits for another
create or replace function public.zella_contact_address_lock(p_business_id uuid, p_phone text, p_email text, p_customer_id uuid, p_alone boolean) returns void
language plpgsql security definer set search_path = public as $function$
declare v text;
begin
  foreach v in array array['phone:' || public.zella_digits(p_phone), 'email:' || nullif(lower(btrim(p_email)), ''), 'customer:' || p_customer_id] loop
    continue when v is null;
    if p_alone then perform pg_advisory_xact_lock(hashtextextended('zella_opt_out:' || p_business_id || ':' || v, 0));
    else perform pg_advisory_xact_lock_shared(hashtextextended('zella_opt_out:' || p_business_id || ':' || v, 0)); end if;
  end loop;
end $function$;

-- what a follow up is for: the marketing kinds of zella_contact_class, else a service message
create or replace function public.zella_item_purpose(p_kind text) returns text
language sql immutable set search_path = public as $function$
  select case when public.zella_contact_class('sms', p_kind) = 'marketing' then 'marketing' else 'transactional' end
$function$;

-- the same for a message, from the item its record names (never from what the worker says it is for)
create or replace function public.zella_send_purpose(p_business_id uuid, p_meta jsonb) returns text
language sql stable security definer set search_path = public as $function$
  select coalesce((select public.zella_item_purpose(t.kind) from public.followup_tasks t where t.business_id = p_business_id and t.id::text = lower(p_meta ->> 'task_id')), 'transactional')
$function$;

-- the last check before a provider: null = go. Called inside the step that hands the message over, and holds its locks to
-- that step's end
create or replace function public.zella_send_refused(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text, p_meta jsonb, p_number text default null)
returns text language plpgsql security definer set search_path = public as $function$
declare c record; v_status text;
begin
  if p_customer_id is not null then
    -- key share first: an erasure or merge (for update) is waited for here, before anything else is held
    select phone, email into c from public.customers where id = p_customer_id and business_id = p_business_id for key share;
    if not found then return 'customer_missing'; end if;
    perform public.zella_contact_address_lock(p_business_id, c.phone, c.email, p_customer_id, true);
    if not public.zella_can_contact(p_business_id, p_customer_id, p_channel, p_purpose) then return 'opted_out'; end if;
  elsif public.zella_digits(p_number) is not null then   -- a caller who is no customer yet: their number's latest answer
    perform public.zella_contact_address_lock(p_business_id, p_number, null, null, true);
    if (select k.status from public.contact_consents k where k.business_id = p_business_id and k.channel = p_channel and k.purpose = p_purpose
          and k.phone_digits = public.zella_digits(p_number) order by k.recorded_at desc limit 1) = 'opted_out' then return 'opted_out'; end if;
  end if;
  -- cancelled since it was claimed (the booking moved, the business stopped it)
  if p_meta ? 'reminder_id' then
    select status into v_status from public.appointment_reminders where id::text = lower(p_meta ->> 'reminder_id') and business_id = p_business_id for update;
  elsif p_meta ? 'task_id' then
    select status into v_status from public.followup_tasks where id::text = lower(p_meta ->> 'task_id') and business_id = p_business_id for update;
  end if;
  if v_status = 'cancelled' then return 'cancelled'; end if;
  return null;
end $function$;

-- ends what is waiting for one person on some channels; p_purpose null = both. Only what they may no longer be sent
create or replace function public.zella_opt_out_cancel(p_business_id uuid, p_customer_id uuid, p_channels text[], p_purpose text) returns integer
language plpgsql security definer set search_path = public as $function$
declare c public.customers; t record; v_to text; v_n integer := 0; v_sms boolean; v_email boolean;
begin
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;
  if not found then return 0; end if;
  v_sms := public.zella_digits(c.phone) is not null and public.zella_can_contact(p_business_id, c.id, 'sms', 'transactional');
  v_email := public.zella_valid_email(c.email) and public.zella_can_contact(p_business_id, c.id, 'email', 'transactional');
  for t in select x.id, x.kind, x.channel, x.status, public.zella_item_purpose(x.kind) as purpose from public.followup_tasks x
            where x.customer_id = c.id and x.business_id = p_business_id and x.status in ('pending', 'in_progress') and x.channel = any (p_channels)
              and (p_purpose is null or public.zella_item_purpose(x.kind) = p_purpose)
              -- handed to a provider, or perhaps: left alone
              and (x.status = 'pending' or not (exists (select 1 from public.sms_messages m where m.business_id = x.business_id and m.metadata ->> 'dedupe_key' = 'task:' || x.id and m.status in ('queued', 'sent', 'delivered'))
                     or exists (select 1 from public.email_messages m where m.business_id = x.business_id and m.metadata ->> 'dedupe_key' = 'task:' || x.id and m.status in ('queued', 'sent', 'delivered'))
                     or exists (select 1 from public.outbound_call_attempts a where a.source = 'task' and a.source_id = x.id and a.status in ('placing', 'placed', 'unknown', 'held'))))
            order by x.id for update skip locked loop
    continue when public.zella_can_contact(p_business_id, c.id, t.channel, t.purpose);
    -- a waiting service message goes the other way the claims already choose; a reply to a text and an offer by text end
    v_to := case when t.status <> 'pending' or t.purpose = 'marketing' or t.kind like 'reply\_%' or t.kind = 'waitlist_offer' then null
                 when t.channel <> 'sms' and v_sms then 'sms' when t.channel <> 'email' and v_email then 'email' end;
    if v_to is not null then update public.followup_tasks set channel = v_to, updated_at = now() where id = t.id;
    else
      update public.followup_tasks set status = 'cancelled', outcome = 'opted_out', completed_at = now(), updated_at = now() where id = t.id; v_n := v_n + 1;
    end if;
  end loop;
  if p_purpose is distinct from 'marketing' then   -- reminders, callbacks and typed replies are service messages
    for t in select x.id, x.channel, x.status from public.appointment_reminders x
              where x.customer_id = c.id and x.business_id = p_business_id and x.status in ('pending', 'sending') and x.channel = any (p_channels)
                and (x.status = 'pending' or not (exists (select 1 from public.sms_messages m where m.business_id = x.business_id and m.metadata ->> 'dedupe_key' = 'reminder:' || x.id and m.status in ('queued', 'sent', 'delivered'))
                       or exists (select 1 from public.email_messages m where m.business_id = x.business_id and m.metadata ->> 'dedupe_key' = 'reminder:' || x.id and m.status in ('queued', 'sent', 'delivered'))))
              order by x.id for update skip locked loop
      continue when public.zella_can_contact(p_business_id, c.id, t.channel, 'transactional');
      v_to := case when t.status <> 'pending' then null when t.channel = 'sms' and v_email then 'email' when t.channel = 'email' and v_sms then 'sms' end;
      if v_to is not null then update public.appointment_reminders set channel = v_to where id = t.id;
      else update public.appointment_reminders set status = 'cancelled', error = 'opted_out', claim_token_hash = null where id = t.id; v_n := v_n + 1; end if;
    end loop;
    if 'call' = any (p_channels) and not public.zella_can_contact(p_business_id, c.id, 'call', 'transactional') then
      update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', auto_call = false, locked_at = null, completed_at = now(), updated_at = now()
       where id in (select x.id from public.callbacks x where x.customer_id = c.id and x.business_id = p_business_id and x.status not in ('completed', 'cancelled')
                      and not exists (select 1 from public.outbound_call_attempts a where a.source = 'callback' and a.source_id = x.id and a.status in ('placing', 'placed', 'unknown', 'held'))
                     order by x.id for update skip locked);
    end if;
    -- a typed or AI reply waiting in the inbox: not one a worker logged to send (those carry a key)
    if 'sms' = any (p_channels) and not v_sms then
      update public.sms_messages set status = 'blocked', updated_at = now(), metadata = metadata || jsonb_build_object('error', 'opted_out')
       where id in (select x.id from public.sms_messages x where x.customer_id = c.id and x.business_id = p_business_id and x.direction = 'outbound' and x.status = 'queued'
                      and x.conversation_id is not null and not x.metadata ? 'dedupe_key' order by x.id for update skip locked);
    end if;
    if 'email' = any (p_channels) and not v_email then
      update public.email_messages set status = 'blocked', updated_at = now(), metadata = metadata || jsonb_build_object('error', 'opted_out')
       where id in (select x.id from public.email_messages x where x.customer_id = c.id and x.business_id = p_business_id and x.direction = 'outbound' and x.status = 'queued'
                      and x.conversation_id is not null and not x.metadata ? 'dedupe_key' order by x.id for update skip locked);
    end if;
    update public.meta_outbox set status = 'cancelled', last_error = 'opted_out'
     where id in (select o.id from public.meta_outbox o join public.conversations v on v.id = o.conversation_id
                   where v.customer_id = c.id and v.business_id = p_business_id and o.business_id = p_business_id and o.status = 'queued' and o.channel = any (p_channels)
                     and not public.zella_can_contact(p_business_id, c.id, o.channel, 'transactional') order by o.id for update of o skip locked);
  end if;
  return v_n;
end $function$;

-- an opt-out being recorded (a consent row, or a do not contact box) waits for a send in progress to that person, and any later
-- send waits for it
create or replace function public.zella_opt_out_lock_trg() returns trigger
language plpgsql security definer set search_path = public as $function$
begin
  if tg_table_name = 'customers' then perform public.zella_contact_address_lock(new.business_id, new.phone, new.email, new.id, false);
  else perform public.zella_contact_address_lock(new.business_id, new.phone_digits, new.email_lower, new.customer_id, false); end if;
  return new;
end $function$;

-- once recorded, or brought to another customer by a merge: the person's waiting work ends, whichever customers of the business have that phone or email
create or replace function public.zella_opt_out_cancel_trg() returns trigger
language plpgsql security definer set search_path = public as $function$
declare v_id uuid;
begin
  for v_id in select c.id from public.customers c where c.business_id = new.business_id
                 and (c.id = new.customer_id or (new.phone_digits is not null and public.zella_digits(c.phone) = new.phone_digits)
                      or (new.email_lower is not null and lower(c.email) = new.email_lower)) order by c.id loop
    perform public.zella_opt_out_cancel(new.business_id, v_id, array[new.channel], new.purpose);
  end loop;
  return null;
exception when others then   -- the opt-out itself always stands (NN-8); the last check refuses what is still waiting
  perform public.zella_platform_alert('opt_out_cancel_failed', 'An opt out was saved, but its waiting messages were not ended',
    'They are still refused when their turn comes. Check the business''s waiting follow ups.', 'warning', new.business_id, 'opt_out_cancel_failed:' || new.business_id, jsonb_build_object('error', left(sqlerrm, 200)));
  return null;
end $function$;

-- the same for the do not contact, text, call and email boxes, however they are set
create or replace function public.zella_opt_out_flags_trg() returns trigger
language plpgsql security definer set search_path = public as $function$
declare v text[];
begin
  v := case when coalesce(new.do_not_contact, false) and not coalesce(old.do_not_contact, false) then array['sms', 'call', 'email', 'whatsapp', 'messenger', 'instagram']
       else array_remove(array[case when coalesce(new.do_not_sms, false) and not coalesce(old.do_not_sms, false) then 'sms' end,
                               case when coalesce(new.do_not_call, false) and not coalesce(old.do_not_call, false) then 'call' end,
                               case when coalesce(new.do_not_email, false) and not coalesce(old.do_not_email, false) then 'email' end], null) end;
  if cardinality(v) > 0 then perform public.zella_opt_out_cancel(new.business_id, new.id, v, null); end if;
  return null;
exception when others then
  perform public.zella_platform_alert('opt_out_cancel_failed', 'An opt out was saved, but its waiting messages were not ended',
    'They are still refused when their turn comes. Check the business''s waiting follow ups.', 'warning', new.business_id, 'opt_out_cancel_failed:' || new.business_id, jsonb_build_object('error', left(sqlerrm, 200)));
  return null;
end $function$;

revoke all on function public.zella_contact_address_lock(uuid, text, text, uuid, boolean), public.zella_item_purpose(text), public.zella_send_purpose(uuid, jsonb),
  public.zella_send_refused(uuid, uuid, text, text, jsonb, text), public.zella_opt_out_cancel(uuid, uuid, text[], text),
  public.zella_opt_out_lock_trg(), public.zella_opt_out_cancel_trg(), public.zella_opt_out_flags_trg() from public, anon, authenticated, service_role;

drop trigger if exists aaa_zella_opt_out_lock on public.contact_consents;
create trigger aaa_zella_opt_out_lock before insert on public.contact_consents for each row when (new.status = 'opted_out') execute function public.zella_opt_out_lock_trg();
drop trigger if exists zzz_zella_opt_out_cancel on public.contact_consents;
create trigger zzz_zella_opt_out_cancel after insert or update of customer_id on public.contact_consents for each row when (new.status = 'opted_out') execute function public.zella_opt_out_cancel_trg();
drop trigger if exists aaa_zella_opt_out_lock on public.customers;
create trigger aaa_zella_opt_out_lock before update of do_not_contact, do_not_sms, do_not_call, do_not_email on public.customers for each row
  when ((new.do_not_contact and not coalesce(old.do_not_contact, false)) or (new.do_not_sms and not coalesce(old.do_not_sms, false))
     or (new.do_not_call and not coalesce(old.do_not_call, false)) or (new.do_not_email and not coalesce(old.do_not_email, false)))
  execute function public.zella_opt_out_lock_trg();
drop trigger if exists zzz_zella_opt_out_flags on public.customers;
create trigger zzz_zella_opt_out_flags after update of do_not_contact, do_not_sms, do_not_call, do_not_email on public.customers for each row execute function public.zella_opt_out_flags_trg();

-- the six steps replaced: exact text replacement, archived first
do $$
declare e record; d text;
begin
  for e in select * from (values
    ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', '4e198fda7b1958308d41b112b535013d', '185f2f4ff94c77c2fa23013363d5e15a',
     $o$v_why text; v_guard jsonb;$o$, $n$v_why text; v_guard jsonb; v_out text;$n$),
    ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', null, '185f2f4ff94c77c2fa23013363d5e15a',
     $o$  /* one call per text at a time:$o$,
     $n$  /* zella_opt_out_at_send: the last check, under the lock an opt-out takes (NN-8, REQ-AUT-06) */
  if p_status = 'queued' and p_customer_id is not null then
    v_out := public.zella_send_refused(p_business_id, p_customer_id, 'sms', public.zella_send_purpose(p_business_id, v_meta), v_meta);
  end if;
  /* one call per text at a time:$n$),
    ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', null, '185f2f4ff94c77c2fa23013363d5e15a',
     $o$      v_sender := public.zella_text_sender(p_business_id);$o$,
     $n$      if v_out is not null then
        perform public.zella_text_item_finish(p_business_id, p_meta || jsonb_build_object('customer_id', p_customer_id), false, v_out);
        return jsonb_build_object('id', null, 'duplicate', true, 'status', 'blocked', 'reason', v_out);
      end if;
      v_sender := public.zella_text_sender(p_business_id);$n$),
    ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', 'f87599969aa2f6d731eabceb3712707a', '8ab8010497e0deeb77a763833f3523d2',
     $o$declare r public.email_messages;$o$,
     $n$declare r public.email_messages; v_out text; v_had text;
  /* zella_opt_out_at_send: the work envelope's claim token is used to finish the item only, never stored */
  v_meta jsonb := coalesce(p_meta, '{}'::jsonb) - 'claim_token';$n$),
    ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', null, '8ab8010497e0deeb77a763833f3523d2',
     $o$  insert into public.email_messages ($o$,
     $n$  /* zella_opt_out_at_send: the last check, under the lock an opt-out takes (NN-8, REQ-AUT-06) */
  if p_status = 'queued' and p_customer_id is not null then
    v_out := public.zella_send_refused(p_business_id, p_customer_id, 'email', public.zella_send_purpose(p_business_id, v_meta), v_meta);
    if v_out is not null then
      select status into v_had from public.email_messages where business_id = p_business_id and metadata ->> 'dedupe_key' = p_dedupe_key;
      if v_had is null or v_had = 'failed' then
        perform public.zella_text_item_finish(p_business_id, p_meta || jsonb_build_object('customer_id', p_customer_id), false, v_out);
        return jsonb_build_object('id', null, 'duplicate', true, 'status', 'blocked', 'reason', v_out);
      end if;
    end if;
  end if;
  insert into public.email_messages ($n$),
    ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', null, '8ab8010497e0deeb77a763833f3523d2',
     $o$          coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('dedupe_key', p_dedupe_key))$o$,
     $n$          v_meta || jsonb_build_object('dedupe_key', p_dedupe_key))$n$),
    ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', null, '8ab8010497e0deeb77a763833f3523d2',
     $o$so a new key */ || coalesce(p_meta, '{}'::jsonb) ||$o$, $n$so a new key */ || v_meta ||$n$),
    ('public.zella_email_send_begin(uuid,jsonb)', '238773a803e6c5aad5e14b08830b1898', '00a993fbc792fbbad984725656aef825',
     $o$v_full jsonb; v_again boolean;
begin$o$,
     $n$v_full jsonb; v_again boolean; v_out text; r record;
begin
  /* zella_opt_out_at_send: the last check before Resend, under the lock an opt-out takes, before the message is locked */
  select business_id, customer_id, metadata into r from public.email_messages where id = p_message_id and direction = 'outbound' and status = 'queued';
  if r.customer_id is not null then
    v_out := public.zella_send_refused(r.business_id, r.customer_id, 'email', public.zella_send_purpose(r.business_id, r.metadata), r.metadata);
  end if;$n$),
    ('public.zella_email_send_begin(uuid,jsonb)', null, '00a993fbc792fbbad984725656aef825',
     $o$  s := m.metadata -> 'send'; v_again := s is not null;$o$,
     $n$  s := m.metadata -> 'send'; v_again := s is not null;
  if v_out is not null and (s is not null or coalesce(m.metadata ->> 'transport', 'resend') in ('gmail', 'outlook')) then
    return jsonb_build_object('state', 'hold', 'reason', 'The person opted out, and an earlier try was never answered; that email may have been sent. It is not sent again.');
  elsif v_out is not null then
    update public.email_messages set status = 'blocked', updated_at = now(), metadata = metadata || jsonb_build_object('error', v_out) where id = m.id;
    return jsonb_build_object('state', 'blocked', 'reason', v_out);
  end if;$n$),
    ('public.zella_business_email_mailbox_credentials(uuid)', '5b865c1980c24c489815a21505dd8be8', '9cba4df45560e032dfc042d0b0514593',
     $o$ STABLE SECURITY DEFINER$o$, $n$ SECURITY DEFINER$n$),
    ('public.zella_business_email_mailbox_credentials(uuid)', null, '9cba4df45560e032dfc042d0b0514593',
     $o$v_token text;
begin$o$,
     $n$v_token text; v_out text; r record;
begin
  /* zella_opt_out_at_send: the last check before the business's mailbox, under the lock an opt-out takes */
  select e.business_id, e.customer_id, e.metadata into r from public.email_messages e
   where e.id = p_message_id and e.direction = 'outbound' and e.status = 'queued' and e.metadata ->> 'transport' in ('gmail', 'outlook');
  if r.customer_id is not null then
    v_out := public.zella_send_refused(r.business_id, r.customer_id, 'email', public.zella_send_purpose(r.business_id, r.metadata), r.metadata);
    if v_out is not null then
      update public.email_messages set status = 'blocked', updated_at = now(), metadata = metadata || jsonb_build_object('error', v_out) where id = p_message_id and status = 'queued';
      return jsonb_build_object('ok', false, 'reason', v_out);
    end if;
  end if;$n$),
    ('public.zella_call_attempt_begin(text,uuid,text,text)', '2c63fe4aa7e96bf16ef2b46f59919f24', '2a152bf414e3cb1b1a563420fff9ded7',
     $o$v_claimed timestamptz; v_id uuid;
begin$o$,
     $n$v_claimed timestamptz; v_id uuid; v_out text; r record;
begin
  /* zella_opt_out_at_send: the last check before the call, under the lock an opt-out takes, before the item is locked */
  if p_source = 'task' then select business_id, customer_id, public.zella_item_purpose(kind) as purpose, null::text as number into r from public.followup_tasks where id = p_id;
  else select business_id, customer_id, 'transactional'::text as purpose, contact_number as number into r from public.callbacks where id = p_id; end if;
  if r.business_id is not null then v_out := public.zella_send_refused(r.business_id, r.customer_id, 'call', r.purpose, '{}', r.number); end if;$n$),
    ('public.zella_call_attempt_begin(text,uuid,text,text)', null, '2a152bf414e3cb1b1a563420fff9ded7',
     $o$  -- claimed afresh, which only happens once$o$,
     $n$  if v_out is not null then
    if p_source = 'task' then update public.followup_tasks set status = 'cancelled', outcome = v_out, completed_at = now(), updated_at = now() where id = p_id;
    else update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', auto_call = false, locked_at = null, completed_at = now(), updated_at = now() where id = p_id; end if;
    return jsonb_build_object('ok', false, 'why', v_out);
  end if;
  -- claimed afresh, which only happens once$n$),
    ('public.zella_meta_send_token(uuid)', 'e3302a77e0cb66d5af86a45064a8c626', '85befd0cf7e6f3969e3fa5a288ad672e',
     $o$declare v_conv uuid; o public.meta_outbox%rowtype;$o$, $n$declare v_conv uuid; o public.meta_outbox%rowtype; v_out text; r record;$n$),
    ('public.zella_meta_send_token(uuid)', null, '85befd0cf7e6f3969e3fa5a288ad672e',
     $o$  if not found then return null; end if;$o$,
     $n$  if not found then return null; end if;
  /* zella_opt_out_at_send: the last check before Meta, under the lock an opt-out takes; the customer before the conversation */
  select x.business_id, v.customer_id, x.channel into r from public.meta_outbox x join public.conversations v on v.id = x.conversation_id and v.business_id = x.business_id
   where x.id = p_id and x.status = 'sending';
  if r.customer_id is not null then v_out := public.zella_send_refused(r.business_id, r.customer_id, r.channel, 'transactional', '{}'); end if;$n$),
    ('public.zella_meta_send_token(uuid)', null, '85befd0cf7e6f3969e3fa5a288ad672e',
     $o$  if o.status is distinct from 'sending' then return null; end if;$o$,
     $n$  if o.status is distinct from 'sending' then return null; end if;
  if v_out is not null then
    update public.meta_outbox set status = 'cancelled', last_error = v_out where id = p_id;
    return null;
  end if;$n$)) v(sig, base, want, o, n) loop
    if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
    d := pg_get_functiondef(e.sig::regprocedure);
    if md5(d) = e.want then continue; end if;
    if e.base is not null then   -- a function's later rows go on from its first one
      if md5(d) <> e.base then raise exception 'VERSION_MISMATCH: % is not the version this file was written for (md5 %)', e.sig, md5(d); end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_opt_out_at_send', e.sig, d, md5(d))
      on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    end if;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once: %', e.sig, left(e.o, 60); end if;
    execute replace(d, e.o, e.n);
  end loop;
  for e in select * from (values ('public.zella_contact_address_lock(uuid,text,text,uuid,boolean)', 'af2a226f27b26459b2ee8b57a0ad9359'), ('public.zella_item_purpose(text)', 'bf8559f6403f354abc3d859cedd5dbda'),
      ('public.zella_send_purpose(uuid,jsonb)', '333360b0bbc374398da21fb065fcd177'), ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', '7acbfad3da949b9e64eb44ee17bd4105'),
      ('public.zella_opt_out_cancel(uuid,uuid,text[],text)', 'd7b69daca05d2d38086e4432ddf34699'), ('public.zella_opt_out_lock_trg()', 'aba2d5879e90c8723d5c9f9f45094c2e'),
      ('public.zella_opt_out_cancel_trg()', '9f687aefeafdd0daac000df9258ccf1e'), ('public.zella_opt_out_flags_trg()', '6d0e71639baef8c7fa283daecfb58865'),
      ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', '185f2f4ff94c77c2fa23013363d5e15a'), ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', '8ab8010497e0deeb77a763833f3523d2'),
      ('public.zella_email_send_begin(uuid,jsonb)', '00a993fbc792fbbad984725656aef825'), ('public.zella_business_email_mailbox_credentials(uuid)', '9cba4df45560e032dfc042d0b0514593'),
      ('public.zella_call_attempt_begin(text,uuid,text,text)', '2a152bf414e3cb1b1a563420fff9ded7'), ('public.zella_meta_send_token(uuid)', '85befd0cf7e6f3969e3fa5a288ad672e')) v(sig, want) loop
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
