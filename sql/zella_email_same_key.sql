-- Zella Voice: an email whose provider gave no answer is tried again as exactly the same email under the same key, so the
-- customer gets one, and is held for a person once that is no longer safe (audit finding R1, 22 Dec 2026; ARC-4, AUT-4).
-- WHY: the Email Sender, Follow-up Emails and Admin Alerts sent through Resend with no Idempotency-Key. When the answer was
--   lost the run stopped, the sweep put the item back and it was dropped without a word, or sent a second time.
-- WHAT RESEND PROMISES (resend.com/docs, "Idempotency keys" and "Errors", read 22 Dec 2026): an Idempotency-Key (at most 256
--   characters) is kept 24 hours; the same key again answers with the first successful answer and sends nothing; a failed
--   request isn't stored; 409 invalid_idempotent_request = the same key with a different body; 409
--   concurrent_idempotent_requests = the first is still running, safe to ask again later.
-- WHAT IT ADDS:
--   1. zella_email_send_begin(message, request): server only, called just before Resend. The first time it freezes the
--      email: a random key and the time go on the logged message (metadata.send), with the few parts its row has no
--      column for (sender name, reply address, unsubscribe header). Every later try gets the same request and key back,
--      whatever the worker brings, so the body is identical. More than 20 hours after the first try (a safe margin under
--      24) it answers hold instead. again: true says an earlier try was never answered, so the worker reads no refusal of the
--      repeat as proof that nothing was sent. So does a message whose lost try went through the business's own mailbox (no key there).
--   2. zella_email_unsure(item, id, message, hold, reason, wait, business, claim token): server only, how the worker reports
--      no clear answer. Inside the 20 hours and not told to hold: the reminder or follow-up is due again after the wait,
--      without using up a try; its message stays queued. Otherwise it is held as unknown with one alert
--      (zella_hold_reminder, zella_hold_followup_task). A reminder needs its work envelope (TENANT_MISMATCH, CLAIM_LOST).
--   3. zella_log_outbound_email: a message clearly refused and sent again starts afresh (metadata.send is dropped: a new
--      key, the email as it is now). zella_reminder_reconcile: an unknown email reminder can be resolved too.
--   4. admin_alert_email_sends: one row per digest to the Zella Voice admins (server only; the addresses and text are
--      erased when it is answered, or given up after 20 hours with no clear answer).
--      zella_admin_alert_email_begin freezes the digest and its key;
--      zella_claim_admin_alert_email hands an unanswered one back first (admin_alert_email_resume);
--      zella_admin_alert_email_unsure asks for another try, or gives up with one alert (admin_alert_email_unknown).
-- VERSION GUARD (DB-3): functions replaced must be production's or this file's, functions and the table made must be absent
--   or this file's. Otherwise VERSION_MISMATCH and nothing changes. Replaced ones are kept in zella_function_archive. Read
--   committed, under the zella_schema_change lock. Safe to run twice (DB-2).
-- TESTS: tests/email_same_key/run.sh (isolated Postgres only) and n8n/test.mjs (a pretend Resend that loses answers).
-- ROLLBACK: sql/rollback/zella_email_same_key_rollback.sql: refuses (EMAIL_UNSURE) while an email is between tries;
--   otherwise exact.
-- DEPLOY: after sql/zella_text_unknown.sql, with the owner's approval (NN-4), before the four email workflows.
-- Rules: ARC-4, AUT-4, TEN-13, NN-11, PRV-3, DB-1 to DB-4, SEC-7.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record; v_cols text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_hold_reminder(uuid,uuid,text,text)') is null
     or to_regprocedure('public.zella_contact_class(text,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: zella_mfa_satisfied is missing (sql/zella_admin_mfa.sql)';
  end if;
  if to_regprocedure('public.zella_hold_followup_task(uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_text_unknown.sql first (zella_hold_followup_task)';
  end if;
  for f in select * from (values
      ('public.zella_email_send_begin(uuid,jsonb)', '238773a803e6c5aad5e14b08830b1898'),
      ('public.zella_email_unsure(text,uuid,uuid,boolean,text,integer,uuid,text)', '6d346a7c8646fa32860fd22430ed30f3'),
      ('public.zella_admin_alert_email_begin(uuid[],jsonb,uuid)', '099585076771f38668d74d44083276fd'),
      ('public.zella_admin_alert_email_resume()', 'c43e02aa95c6702903dda1b7af0ad874'),
      ('public.zella_admin_alert_email_unsure(uuid,boolean,text,integer)', 'b71352be47953ba2837ac167002bfb47')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
  if to_regclass('public.admin_alert_email_sends') is not null then
    select string_agg(column_name || ':' || data_type, ',' order by ordinal_position) into v_cols
      from information_schema.columns where table_schema = 'public' and table_name = 'admin_alert_email_sends';
    if v_cols is distinct from 'id:uuid,alert_ids:ARRAY,request:jsonb,status:text,first_sent_at:timestamp with time zone,next_try_at:timestamp with time zone,finished_at:timestamp with time zone' then
      raise exception 'VERSION_MISMATCH: a different admin_alert_email_sends table already exists';
    end if;
    if exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'admin_alert_email_sends' and policyname = 'zella_mfa_required')
       and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'admin_alert_email_sends' and policyname = 'zella_mfa_required'
         and permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}' and with_check is not distinct from qual
         and replace(qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)') then
      raise exception 'VERSION_MISMATCH: zella_mfa_required on admin_alert_email_sends is not the known pattern';
    end if;
  end if;
end $$;

create table if not exists public.admin_alert_email_sends (
  id uuid primary key default gen_random_uuid(),
  alert_ids uuid[] not null,
  request jsonb,
  status text not null default 'sending' check (status in ('sending', 'sent', 'failed', 'unknown')),
  first_sent_at timestamptz not null default now(),
  next_try_at timestamptz not null default now() + interval '15 minutes',
  finished_at timestamptz,
  check ((status = 'sending') = (request is not null))
);
create index if not exists admin_alert_email_sends_open_idx on public.admin_alert_email_sends (next_try_at) where status = 'sending';
comment on table public.admin_alert_email_sends is 'Each alert digest emailed to the Zella Voice admins, frozen until it is answered (sql/zella_email_same_key.sql): server only';
alter table public.admin_alert_email_sends enable row level security;
revoke all on table public.admin_alert_email_sends from public, anon, authenticated;
-- the two step sign in rule every table has (sql/zella_mfa_enforcement.sql): nobody signed in reaches this one, but a later grant would
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'admin_alert_email_sends' and policyname = 'zella_mfa_required') then
    create policy zella_mfa_required on public.admin_alert_email_sends as restrictive for all to authenticated
      using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
  end if;
end $$;

create or replace function public.zella_email_send_begin(p_message_id uuid, p_request jsonb)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare m public.email_messages; s jsonb; v_full jsonb; v_again boolean;
begin
  select * into m from public.email_messages where id = p_message_id and direction = 'outbound' for update;
  if m.id is null then raise exception 'NOT_FOUND'; end if;
  if m.status <> 'queued' then return jsonb_build_object('state', 'not_queued'); end if;
  s := m.metadata -> 'send'; v_again := s is not null;
  if s is null then
    if coalesce(m.metadata ->> 'transport', 'resend') in ('gmail', 'outlook') then
      return jsonb_build_object('state', 'hold', 'reason', 'An earlier try through the business''s mailbox was never answered; the email may have been sent.');
    end if;
    if jsonb_typeof(p_request) is distinct from 'object' or coalesce(p_request ->> 'from', '') = '' or coalesce(p_request ->> 'subject', '') = ''
       or p_request -> 'to' is distinct from jsonb_build_array(m.to_email) then
      raise exception 'INVALID_REQUEST';   -- only ever to the address the message was logged for (TEN-3)
    end if;
    -- what is sent is what the row says; a part that didn't fit its column, or has none, is kept beside the key
    update public.email_messages set subject = left(p_request ->> 'subject', 300), body_text = left(p_request ->> 'text', 20000),
           body_html = left(p_request ->> 'html', 40000) where id = m.id returning * into m;
    s := jsonb_build_object('key', gen_random_uuid(), 'at', now(), 'request', p_request - 'to'
           - (case when m.subject is not distinct from p_request ->> 'subject' then 'subject' else '' end)
           - (case when m.body_text is not distinct from p_request ->> 'text' then 'text' else '' end)
           - (case when m.body_html is not distinct from p_request ->> 'html' then 'html' else '' end));
    update public.email_messages set metadata = metadata || jsonb_build_object('send', s), updated_at = now() where id = m.id;
    /* undone while this waited for the rollback's lock: refused, nothing recorded without its way out */
    if to_regprocedure('public.zella_email_unsure(text,uuid,uuid,boolean,text,integer,uuid,text)') is null then raise exception 'NOT_AVAILABLE: zella_email_same_key was rolled back'; end if;
  elsif (s ->> 'at')::timestamptz < now() - interval '20 hours' then
    return jsonb_build_object('state', 'hold', 'reason', 'The email provider never gave a clear answer; the email may have been sent.');
  end if;
  v_full := jsonb_strip_nulls(jsonb_build_object('to', jsonb_build_array(m.to_email), 'subject', m.subject, 'text', m.body_text, 'html', m.body_html))
            || (s -> 'request');
  return jsonb_build_object('state', 'send', 'key', s ->> 'key', 'request', v_full, 'again', v_again);
end $function$;

create or replace function public.zella_email_unsure(p_item text, p_id uuid, p_message_id uuid, p_hold boolean, p_reason text,
  p_retry_in_minutes integer default 15, p_business_id uuid default null, p_claim_token text default null)
returns text language plpgsql security definer set search_path = public as $function$
declare m record; r record; t record; v_biz uuid; v_due timestamptz; v_wait interval := make_interval(mins => least(greatest(coalesce(p_retry_in_minutes, 15), 5), 60));
  v_hold boolean; v_reason text := left(coalesce(nullif(btrim(p_reason), ''), 'No answer from the email provider; the email may have been sent.'), 300);
begin
  if p_item is null or p_item not in ('reminder', 'task') then raise exception 'BAD_ITEM'; end if;
  -- the item first, then its message: the order every finish takes them in
  if p_item = 'reminder' then
    select * into r from public.appointment_reminders where id = p_id for update;
    if not found then raise exception 'NOT_FOUND'; end if;
    if p_business_id is null or r.business_id <> p_business_id then
      raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the reminder does not belong to the business in the envelope';
    end if;
    if r.status <> 'sending' or r.claim_token_hash is null or p_claim_token is null
       or r.claim_token_hash <> encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') then
      return 'CLAIM_LOST';
    end if;
    v_biz := r.business_id;
  else
    select * into t from public.followup_tasks where id = p_id for update;
    if not found then raise exception 'NOT_FOUND'; end if;
    if t.status <> 'in_progress' then return 'not_in_progress'; end if;
    if t.claim_token_hash is not null then raise exception 'CLAIM_TOKEN_REQUIRED: this follow-up is finished with its work envelope'; end if;
    v_biz := t.business_id;
  end if;
  select id, metadata, created_at into m from public.email_messages
   where id = p_message_id and direction = 'outbound' and status = 'queued'
     and business_id = v_biz
     and metadata ->> (case when p_item = 'reminder' then 'reminder_id' else 'task_id' end) = p_id::text for update;
  if m.id is null then raise exception 'MESSAGE_MISMATCH: that is not this item''s waiting email'; end if;
  -- 20 hours from the first try with this key; from when it was logged if it never got as far as a key
  v_hold := coalesce(p_hold, true) or coalesce((m.metadata -> 'send' ->> 'at')::timestamptz, m.created_at) < now() + v_wait - interval '20 hours';
  if p_item = 'reminder' then
    if v_hold then return public.zella_hold_reminder(p_id, p_business_id, p_claim_token, v_reason); end if;
    update public.appointment_reminders set claim_token_hash = null where id = p_id;
    update public.appointment_reminders set status = 'pending', due_at = now() + v_wait, attempts = greatest(attempts - 1, 0),
           error = 'No clear answer from the email provider; the same email is tried again.' where id = p_id;
  else
    if v_hold then return public.zella_hold_followup_task(p_id, v_reason); end if;
    v_due := coalesce(public.zella_contact_window(public.zella_contact_class(t.channel, t.kind), t.business_id, t.customer_id, now() + v_wait), now() + v_wait);
    update public.followup_tasks set status = 'pending', due_at = v_due, attempts = greatest(attempts - 1, 0), claimed_at = null, updated_at = now(),
           outcome_notes = 'No clear answer from the email provider; the same email is tried again.' where id = p_id;
  end if;
  return 'same_email_again';
end $function$;

create or replace function public.zella_admin_alert_email_begin(p_ids uuid[], p_request jsonb, p_id uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare a public.admin_alert_email_sends;
begin
  if p_id is not null then   -- one handed back by the claim: as it was
    select * into a from public.admin_alert_email_sends where id = p_id and status = 'sending';
    if a.id is null then raise exception 'NOT_FOUND'; end if;
  else
    if coalesce(cardinality(p_ids), 0) = 0 or jsonb_typeof(p_request) is distinct from 'object' then raise exception 'INVALID_REQUEST'; end if;
    insert into public.admin_alert_email_sends (alert_ids, request) values (p_ids, p_request) returning * into a;
    /* undone while this waited for the rollback's lock: refused, nothing recorded without its way out */
    if to_regprocedure('public.zella_admin_alert_email_unsure(uuid,boolean,text,integer)') is null then raise exception 'NOT_AVAILABLE: zella_email_same_key was rolled back'; end if;
    -- this row answers for these alerts now: the claim's own 15 minute second look never puts them in another digest
    update public.platform_alerts set meta = meta - 'email_claimed_at' where id = any (p_ids);
  end if;
  return jsonb_build_object('id', a.id, 'key', a.id, 'ids', to_jsonb(a.alert_ids), 'request', a.request);
end $function$;

create or replace function public.zella_admin_alert_email_resume()
returns jsonb language plpgsql security definer set search_path = public as $function$
declare a public.admin_alert_email_sends;
begin
  for a in update public.admin_alert_email_sends set status = 'unknown', request = null, finished_at = now()
            where status = 'sending' and next_try_at <= now() and first_sent_at < now() - interval '20 hours' returning * loop
    perform public.zella_platform_alert('admin_alert_email_unknown', 'An alert email to the Zella Voice admins may not have arrived',
      'The email provider never gave a clear answer. The alerts it listed are in the admin dashboard.', 'warning', null, 'admin_alert_email_unknown');
  end loop;
  update public.admin_alert_email_sends set next_try_at = now() + interval '15 minutes'
   where id = (select x.id from public.admin_alert_email_sends x where x.status = 'sending' and x.next_try_at <= now() order by x.first_sent_at limit 1 for update skip locked)
  returning * into a;
  if a.id is null then return null; end if;
  return jsonb_build_object('id', a.id, 'ids', to_jsonb(a.alert_ids));
end $function$;

create or replace function public.zella_admin_alert_email_unsure(p_id uuid, p_hold boolean, p_reason text, p_retry_in_minutes integer default 15)
returns text language plpgsql security definer set search_path = public as $function$
begin
  if coalesce(p_hold, true) then
    update public.admin_alert_email_sends set status = 'unknown', request = null, finished_at = now() where id = p_id and status = 'sending';
    if not found then return 'not_sending'; end if;
    perform public.zella_platform_alert('admin_alert_email_unknown', 'An alert email to the Zella Voice admins may not have arrived',
      left(coalesce(p_reason, 'No clear answer.'), 200) || ' The alerts it listed are in the admin dashboard.', 'warning', null, 'admin_alert_email_unknown');
    return 'unknown';
  end if;
  update public.admin_alert_email_sends set next_try_at = now() + make_interval(mins => least(greatest(coalesce(p_retry_in_minutes, 15), 5), 60))
   where id = p_id and status = 'sending';
  if not found then return 'not_sending'; end if;
  return 'same_email_again';
end $function$;

do $$ declare f text; begin
  foreach f in array array['zella_email_send_begin(uuid,jsonb)', 'zella_email_unsure(text,uuid,uuid,boolean,text,integer,uuid,text)',
      'zella_admin_alert_email_begin(uuid[],jsonb,uuid)', 'zella_admin_alert_email_unsure(uuid,boolean,text,integer)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
  revoke all on function public.zella_admin_alert_email_resume() from public, anon, authenticated, service_role;   -- called by the claim only
end $$;

-- the functions replaced: exact text replacement of production's versions, archived first
do $$
declare e record; d text; v_new text;
begin
  for e in select * from (values
    ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', '3f878d87e3a4c13ee234b912b12f9e87', 'f87599969aa2f6d731eabceb3712707a',
     $o$           metadata = metadata || coalesce(p_meta, '{}'::jsonb)$o$,
     $n$           metadata = (metadata - 'send') /* zella_email_same_key: refused before, so a new key */ || coalesce(p_meta, '{}'::jsonb)$n$),
    ('public.zella_reminder_reconcile(uuid,boolean,text)', '87d1fed406bbe36449f643aa1652fef5', '77fc56a6de09db27ae4197ca2af19191',
     $o$  -- texts only: an email reminder's log is email_messages, and only the SMS Sender holds a reminder as unknown today
  if r.channel <> 'sms' then raise exception 'CHANNEL_NOT_SUPPORTED: only a text reminder is reconciled here'; end if;
  v_key := 'reminder:' || r.id;   -- the key the reminder's text message was logged under (sql/zella_envelope_reminders.sql)
$o$,
     $n$  if r.channel not in ('sms', 'email') then raise exception 'CHANNEL_NOT_SUPPORTED: only a text or email reminder is reconciled here'; end if;
  v_key := 'reminder:' || r.id;   -- the key the reminder's message was logged under (sql/zella_envelope_reminders.sql)
  /* zella_email_same_key: an email reminder's log is email_messages */
  update public.email_messages set status = case when p_sent then 'sent' else 'failed' end, updated_at = now(),
         sent_at = case when p_sent then coalesce(sent_at, now()) else sent_at end,
         metadata = case when p_sent then metadata else metadata || jsonb_build_object('error', 'Not sent (checked with the provider).') end
   where r.channel = 'email' and business_id = r.business_id and direction = 'outbound' and metadata ->> 'dedupe_key' = v_key and status = 'queued';
$n$),
    ('public.zella_claim_admin_alert_email(integer)', '60b4fb93165486abed9b1aca95356308', '224ecd27748d6316b3902750ef74b8f6',
     $o$  -- the alert rules (sql/zella_alert_rules.sql): bell only kinds are handled without an email; urgent alerts always email
$o$,
     $n$  /* zella_email_same_key: a digest the provider never answered goes first, the same email under the same key */
  v_group_to := public.zella_admin_alert_email_resume();
  if v_group_to is not null then
    return jsonb_build_object('alerts', '[]'::jsonb, 'to', '[]'::jsonb, 'live', true, 'from', v_from, 'resume', v_group_to);
  end if;
  -- the alert rules (sql/zella_alert_rules.sql): bell only kinds are handled without an email; urgent alerts always email
$n$),
    ('public.zella_finish_admin_alert_email(uuid[],boolean,text)', 'c7efc744412179636665dbf45ff1587c', 'ee9d36367f59fd7e7d69b78efd98b74f',
     $o$begin
  if p_ok then$o$,
     $n$begin
  /* zella_email_same_key: the frozen digest is answered; its addresses and text are erased */
  update public.admin_alert_email_sends set status = case when p_ok then 'sent' else 'failed' end, request = null, finished_at = now()
   where status = 'sending' and alert_ids = p_ids;
  if p_ok then$n$)) v(sig, base, want, o, n) loop
    if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
    d := pg_get_functiondef(e.sig::regprocedure);
    if md5(d) = e.want then continue; end if;
    if md5(d) <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, md5(d); end if;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_email_same_key', e.sig, d, md5(d))
    on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    v_new := replace(d, e.o, e.n);
    execute v_new;
  end loop;
  for e in select * from (values
    ('public.zella_email_send_begin(uuid,jsonb)', '238773a803e6c5aad5e14b08830b1898'),
    ('public.zella_email_unsure(text,uuid,uuid,boolean,text,integer,uuid,text)', '6d346a7c8646fa32860fd22430ed30f3'),
    ('public.zella_admin_alert_email_begin(uuid[],jsonb,uuid)', '099585076771f38668d74d44083276fd'),
    ('public.zella_admin_alert_email_resume()', 'c43e02aa95c6702903dda1b7af0ad874'),
    ('public.zella_admin_alert_email_unsure(uuid,boolean,text,integer)', 'b71352be47953ba2837ac167002bfb47'),
    ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', 'f87599969aa2f6d731eabceb3712707a'),
    ('public.zella_reminder_reconcile(uuid,boolean,text)', '77fc56a6de09db27ae4197ca2af19191'),
    ('public.zella_claim_admin_alert_email(integer)', '224ecd27748d6316b3902750ef74b8f6'),
    ('public.zella_finish_admin_alert_email(uuid[],boolean,text)', 'ee9d36367f59fd7e7d69b78efd98b74f')) v(sig, want) loop
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
