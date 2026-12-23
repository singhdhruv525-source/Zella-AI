-- Zella Voice: a follow-up text or a staff text whose provider gave no answer is held as unknown, never marked failed and
-- never sent again by itself (audit finding T3, 22 Dec 2026; ARC-4, NN-11). The same rule reminders have
-- (sql/zella_reminder_unknown.sql).
-- WHY: when Telnyx gives no answer the text may have gone out. Follow-up texts had no way to say so: the stopped run left
--   the task claimed, 30 minutes later the sweep put it back and it was then dropped without a word (or, had the answer
--   been read as a failure, sent twice). A staff text stayed "queued" for ever with nobody told.
-- WHAT IT ADDS (expand only; one index is widened):
--   1. followup_tasks.status accepts 'unknown'. The claims take only 'pending' and the sweeps free only 'in_progress', so
--      an unknown follow-up stays as it is until a person resolves it.
--   2. followup_tasks_one_per_appointment_idx covers 'unknown' too, so nothing queues a second one of that kind for the
--      booking meanwhile. zella_message_policy_trg counts an unknown check in as one the person may have had.
--   3. zella_hold_followup_task(task, business, claim token, reason): server only, with the work envelope's checks
--      (TENANT_MISMATCH, CLAIM_LOST), as zella_skip_followup_task's. The task becomes 'unknown', its claim is cleared, and
--      one urgent platform alert (followup_unknown, one per task) names it. zella_hold_followup_task(task, reason): the
--      same for a task claimed without an envelope; it refuses an enveloped one (CLAIM_TOKEN_REQUIRED).
--   4. zella_followup_reconcile(task, sent, note): the way out. A Zella Voice admin with comms.manage and two step sign in
--      (NOT_ALLOWED, MFA_REQUIRED), only for an unknown text or email (NOT_UNKNOWN, CHANNEL_NOT_SUPPORTED). Sent: the task
--      is done and its message sent. Not sent: its message is failed and the task goes out once more at the next allowed
--      contact time, with every check a claim makes (opt out, offer still open); one held for more than 7 days is no
--      longer timely and is skipped instead. One audit row (followup.reconciled) with no note text (TEN-9).
--   5. zella_hold_staff_text(message, reason): server only, a staff text still queued is marked as unknown (its metadata:
--      send_unknown), with one alert (staff_text_unknown). zella_staff_text_reconcile(message, sent, note): the way out,
--      same people; a staff text is never sent again (its news is old by then).
--   6. zella_staff_text_rate_limited(message, reason): server only. A staff text refused for the provider's rate limit goes
--      out again after 30 minutes, at most twice in all (as reminders and follow-ups do), then it is failed.
--      zella_claim_staff_sms hands the same message out again; one whose alert is no longer due is recorded as not sent
--      (zella_staff_texts_settle, with the index sms_messages_rate_limited_idx).
--   7. zella_admin_messaging_overview: its "waiting" counts gain followups_unknown and staff_texts_unknown (OBS-4).
-- VERSION GUARD (DB-3): the constraint, the index and each function replaced must be production's or this file's; each
--   function made must be absent or this file's. Otherwise VERSION_MISMATCH and nothing changes. Replaced functions are
--   kept in zella_function_archive. Read committed, under the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: only the service role holds; only a Zella Voice admin as above resolves. No screen shows the two
--   answers yet (an admin screen needs an approved mock-up, D-227): the alert and the counts do.
-- TESTS: tests/text_unknown/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_text_unknown_rollback.sql: refuses (UNKNOWN_TEXTS) while any is unknown or
--   a staff text waits for its second try; otherwise exact.
-- DEPLOY: with the owner's approval (NN-4), before the Follow-up Texts and Staff Texts workflows that call it.
-- Rules: ARC-4, TEN-13, AUT-4, NN-11, DB-1 to DB-4, SEC-7.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;   -- a second run says nothing about the index being there

do $$
declare f record; v_con text; v_idx text;
begin
  v_con := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = to_regclass('public.followup_tasks') and conname = 'followup_tasks_status_check');
  v_idx := pg_get_indexdef(to_regclass('public.followup_tasks_one_per_appointment_idx'));
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_admin_can(text)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null or to_regprocedure('public.zella_contact_class(text,text)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_skip_followup_task(uuid,uuid,text,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if v_con is null or v_con not in (
       'CHECK ((status = ANY (ARRAY[''pending''::text, ''in_progress''::text, ''done''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text])))',
       'CHECK ((status = ANY (ARRAY[''pending''::text, ''in_progress''::text, ''done''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text, ''unknown''::text])))') then
    raise exception 'VERSION_MISMATCH: followup_tasks_status_check is not production''s or this file''s (%)', v_con;
  end if;
  if v_idx is null or v_idx not in (
       $i$CREATE UNIQUE INDEX followup_tasks_one_per_appointment_idx ON public.followup_tasks USING btree (appointment_id, kind) WHERE ((appointment_id IS NOT NULL) AND (status = ANY (ARRAY['pending'::text, 'in_progress'::text])))$i$,
       $i$CREATE UNIQUE INDEX followup_tasks_one_per_appointment_idx ON public.followup_tasks USING btree (appointment_id, kind) WHERE ((appointment_id IS NOT NULL) AND (status = ANY (ARRAY['pending'::text, 'in_progress'::text, 'unknown'::text])))$i$) then
    raise exception 'VERSION_MISMATCH: followup_tasks_one_per_appointment_idx is not production''s or this file''s';
  end if;
  if to_regclass('public.sms_messages_rate_limited_idx') is not null and pg_get_indexdef(to_regclass('public.sms_messages_rate_limited_idx')) <>
       $i$CREATE INDEX sms_messages_rate_limited_idx ON public.sms_messages USING btree (created_at) WHERE ((status = 'queued'::text) AND ((metadata ->> 'rate_limited'::text) = 'true'::text))$i$ then
    raise exception 'VERSION_MISMATCH: sms_messages_rate_limited_idx is not this file''s';
  end if;
  for f in select * from (values
      ('public.zella_hold_followup_task(uuid,uuid,text,text)', '25fcc3c15a3d38c0a02bd566b04eea9c'), ('public.zella_hold_followup_task(uuid,text)', '73aef819ded0956a8aac89b998ae6ba6'),
      ('public.zella_followup_reconcile(uuid,boolean,text)', '83db0d3b723e73aeacc2d401ecf5a28e'), ('public.zella_hold_staff_text(uuid,text)', 'a98a387670f3288aeb4f398eb8473605'),
      ('public.zella_staff_text_reconcile(uuid,boolean,text)', '6a40b639d3c0649b2d8207ca2de8a5f1'),
      ('public.zella_staff_text_rate_limited(uuid,text)', '5e3432442af7832462094764af6be9b7'), ('public.zella_staff_texts_settle()', 'd56558a87ff3b64c4189e933d6d62170')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
end $$;

-- the check is widened: every existing row passes it
do $$ begin
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.followup_tasks'::regclass and conname = 'followup_tasks_status_check') not like '%''unknown''%' then
    alter table public.followup_tasks drop constraint followup_tasks_status_check;
    alter table public.followup_tasks add constraint followup_tasks_status_check
      check (status = any (array['pending', 'in_progress', 'done', 'failed', 'cancelled', 'skipped', 'unknown']));
  end if;
  if pg_get_indexdef('public.followup_tasks_one_per_appointment_idx'::regclass) not like '%''unknown''%' then
    drop index public.followup_tasks_one_per_appointment_idx;
    create unique index followup_tasks_one_per_appointment_idx on public.followup_tasks (appointment_id, kind)
      where appointment_id is not null and status in ('pending', 'in_progress', 'unknown');
  end if;
end $$;

create or replace function public.zella_hold_followup_task(p_task_id uuid, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare t record;
begin
  select * into t from public.followup_tasks where id = p_task_id for update;
  if not found then raise exception 'TASK_NOT_FOUND'; end if;
  if t.status <> 'in_progress' then return 'not_in_progress'; end if;
  if t.claim_token_hash is not null then raise exception 'CLAIM_TOKEN_REQUIRED: this follow-up is held with its work envelope'; end if;
  update public.followup_tasks set status = 'unknown', outcome = 'unknown', updated_at = now(),
         outcome_notes = left(coalesce(nullif(btrim(p_reason), ''), 'No answer from the provider.'), 300)
   where id = p_task_id;
  perform public.zella_platform_alert('followup_unknown', 'A follow up may or may not have been sent',
    'The provider gave no answer, so it may have gone out. It is held and will not be sent again: check the provider, then record whether it was sent.',
    'urgent', t.business_id, 'followup_unknown:' || t.id, jsonb_build_object('task_id', t.id, 'channel', t.channel, 'kind', t.kind));
  return 'unknown';
end $function$;

create or replace function public.zella_hold_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare t record;
begin
  select * into t from public.followup_tasks where id = p_task_id for update;
  if not found then raise exception 'TASK_NOT_FOUND'; end if;
  if p_business_id is null or t.business_id <> p_business_id then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the follow-up task does not belong to the business in the envelope';
  end if;
  if t.status <> 'in_progress' or t.claim_token_hash is null or p_claim_token is null
     or t.claim_token_hash <> encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') then
    return 'CLAIM_LOST';
  end if;
  update public.followup_tasks set claim_token_hash = null, claim_expires_at = null where id = p_task_id;
  return public.zella_hold_followup_task(p_task_id, p_reason);
end $function$;

create or replace function public.zella_followup_reconcile(p_task_id uuid, p_sent boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare t record; v_status text; v_outcome text;
begin
  if auth.uid() is null or not public.zella_admin_can('comms.manage') then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_sent is null then raise exception 'INVALID_INPUT'; end if;
  select * into t from public.followup_tasks where id = p_task_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if t.status <> 'unknown' then raise exception 'NOT_UNKNOWN: only a follow-up whose sending is unknown is resolved here'; end if;
  if t.channel not in ('sms', 'email') then raise exception 'CHANNEL_NOT_SUPPORTED: only a text or an email is resolved here'; end if;
  -- its logged message, still as it was when the answer was lost
  if t.channel = 'sms' then
    update public.sms_messages set status = case when p_sent then 'sent' else 'failed' end, updated_at = now(),
           sent_at = case when p_sent then coalesce(sent_at, now()) else sent_at end,
           metadata = case when p_sent then metadata else metadata || jsonb_build_object('error', 'Not sent (checked with the provider).') end
     where business_id = t.business_id and direction = 'outbound' and metadata ->> 'task_id' = t.id::text and status = 'queued';
  else
    update public.email_messages set status = case when p_sent then 'sent' else 'failed' end, updated_at = now(),
           sent_at = case when p_sent then coalesce(sent_at, now()) else sent_at end,
           metadata = case when p_sent then metadata else metadata || jsonb_build_object('error', 'Not sent (checked with the provider).') end
     where business_id = t.business_id and direction = 'outbound' and metadata ->> 'task_id' = t.id::text and status = 'queued';
  end if;
  if p_sent then
    v_status := 'done'; v_outcome := case t.channel when 'sms' then 'sms_sent' else 'email_sent' end;
    update public.followup_tasks set status = v_status, outcome = v_outcome, outcome_notes = null, completed_at = now(), updated_at = now() where id = t.id;
  elsif t.updated_at < now() - interval '7 days' then
    v_status := 'skipped';   -- as zella_admin_message_retry_check: no longer timely
    update public.followup_tasks set status = v_status, outcome = 'not_sent_too_late', outcome_notes = null, completed_at = now(), updated_at = now() where id = t.id;
  else
    v_status := 'pending';
    update public.followup_tasks set status = v_status, outcome = null, outcome_notes = 'Not sent (checked with the provider); going out once more.',
           claimed_at = null, completed_at = null, attempts = least(attempts, greatest(max_attempts - 1, 0)), updated_at = now(),
           due_at = coalesce(public.zella_contact_window(public.zella_contact_class(t.channel, t.kind), t.business_id, t.customer_id, now()), now())
     where id = t.id;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (t.business_id, auth.uid(), 'followup.reconciled', 'followup_task', t.id, jsonb_build_object('status', 'unknown'),
          jsonb_build_object('status', v_status, 'sent', p_sent, 'note_given', nullif(btrim(coalesce(p_note, '')), '') is not null));
  return jsonb_build_object('id', t.id, 'status', v_status);
end $function$;

create or replace function public.zella_hold_staff_text(p_message_id uuid, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare m record;
begin
  update public.sms_messages set updated_at = now(), metadata = metadata || jsonb_build_object('send_unknown', true,
           'error', left(coalesce(nullif(btrim(p_reason), ''), 'No answer from the provider.'), 300))
   where id = p_message_id and direction = 'outbound' and status = 'queued' and metadata ->> 'staff_alert' = 'true'
  returning * into m;
  if m.id is null then return 'not_waiting'; end if;
  /* undone while this waited for the rollback's lock: refused, nothing recorded without its way out */
  if to_regprocedure('public.zella_staff_text_reconcile(uuid,boolean,text)') is null then raise exception 'NOT_AVAILABLE: zella_text_unknown was rolled back'; end if;
  perform public.zella_platform_alert('staff_text_unknown', 'A text to a team member may or may not have been sent',
    'The provider gave no answer, so it may have gone out. It is never sent again. The alert it carried is still in the app.',
    'warning', m.business_id, 'staff_text_unknown:' || m.id, jsonb_build_object('message_id', m.id));
  return 'unknown';
end $function$;

-- a staff text the provider refused for its rate limit took nothing: the same text goes out again after 30 minutes, at most
-- twice in all, as a reminder does. Its alert is handed to the claim again then ('sending' with a claim that runs out at that
-- time: the claim and the dispatcher take a claim older than 15 minutes), within the alert's own 6 hours.
create or replace function public.zella_staff_text_rate_limited(p_message_id uuid, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare m public.sms_messages; n public.staff_notifications; v_again boolean; v_tries integer;
begin
  select s.* into n from public.sms_messages x join public.staff_notifications s
      on s.business_id = x.business_id and s.id::text = split_part(x.metadata ->> 'dedupe_key', ':', 2)
   where x.id = p_message_id and x.metadata ->> 'staff_alert' = 'true' for update of s;   -- the alert first, as the claim does
  select * into m from public.sms_messages where id = p_message_id and direction = 'outbound' and status = 'queued'
     and metadata ->> 'staff_alert' = 'true' and not metadata ? 'send_unknown' and not metadata ? 'rate_limited' for update;
  if m.id is null then return 'not_waiting'; end if;
  v_tries := coalesce((m.metadata ->> 'tries')::integer, 1);
  v_again := v_tries < 2 and n.id is not null and n.created_at > now() - interval '5 hours 15 minutes';
  if not v_again then
    perform public.zella_update_outbound_sms(m.id, 'failed', null, p_reason);
    return 'failed';
  end if;
  update public.staff_notifications set sms_status = 'sending', sms_claimed_at = now() + interval '15 minutes', sms_reason = null where id = n.id;
  update public.sms_messages set updated_at = now(), metadata = metadata || jsonb_build_object('rate_limited', true, 'tries', v_tries + 1,
         'error', left(coalesce(nullif(btrim(p_reason), ''), 'Rate limited.'), 300)) where id = m.id;
  /* undone while this waited for the rollback's lock: refused, nothing recorded without its way out */
  if to_regprocedure('public.zella_staff_texts_settle()') is null then raise exception 'NOT_AVAILABLE: zella_text_unknown was rolled back'; end if;
  return 'again';
end $function$;

-- a waiting text whose alert no longer goes out (texting switched off, the business stopped, the person's number or choice
-- changed, 6 hours gone) is recorded as not sent, never left waiting, however long the claims were stopped. Called at the
-- end of every claim, so the few waiting texts have an index of their own.
create index if not exists sms_messages_rate_limited_idx on public.sms_messages (created_at)
  where status = 'queued' and metadata ->> 'rate_limited' = 'true';
create or replace function public.zella_staff_texts_settle() returns void
language sql security definer set search_path = public as $function$
  update public.sms_messages m set status = 'failed', updated_at = now(),
         metadata = (m.metadata - 'rate_limited') || jsonb_build_object('error', 'Not sent: the provider was limiting texts, then the alert was no longer due.')
   where m.status = 'queued' and m.metadata ->> 'rate_limited' = 'true'
     and not exists (select 1 from public.staff_notifications s where s.business_id = m.business_id and s.id::text = split_part(m.metadata ->> 'dedupe_key', ':', 2)
                       and s.sms_status = 'sending' and s.created_at > now() - interval '6 hours')
$function$;

create or replace function public.zella_staff_text_reconcile(p_message_id uuid, p_sent boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare m record; v_status text := case when p_sent then 'sent' else 'failed' end;
begin
  if auth.uid() is null or not public.zella_admin_can('comms.manage') then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_sent is null then raise exception 'INVALID_INPUT'; end if;
  update public.sms_messages set status = v_status, updated_at = now(), sent_at = case when p_sent then coalesce(sent_at, now()) else sent_at end,
         metadata = (metadata - 'send_unknown' - 'error') || case when p_sent then '{}'::jsonb else jsonb_build_object('error', 'Not sent (checked with the provider).') end
   where id = p_message_id and status = 'queued' and metadata ->> 'send_unknown' = 'true'
  returning * into m;
  if m.id is null then raise exception 'NOT_UNKNOWN: only a staff text whose sending is unknown is resolved here'; end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (m.business_id, auth.uid(), 'staff_text.reconciled', 'sms_message', m.id, jsonb_build_object('status', 'unknown'),
          jsonb_build_object('status', v_status, 'sent', p_sent, 'note_given', nullif(btrim(coalesce(p_note, '')), '') is not null));
  return jsonb_build_object('id', m.id, 'status', v_status);
end $function$;

revoke all on function public.zella_hold_followup_task(uuid, uuid, text, text) from public, anon, authenticated;
revoke all on function public.zella_hold_followup_task(uuid, text) from public, anon, authenticated;
revoke all on function public.zella_hold_staff_text(uuid, text) from public, anon, authenticated;
revoke all on function public.zella_staff_text_rate_limited(uuid, text) from public, anon, authenticated;
revoke all on function public.zella_staff_texts_settle() from public, anon, authenticated, service_role;   -- the claim only
revoke all on function public.zella_followup_reconcile(uuid, boolean, text) from public, anon;
revoke all on function public.zella_staff_text_reconcile(uuid, boolean, text) from public, anon;
grant execute on function public.zella_hold_followup_task(uuid, uuid, text, text) to service_role;
grant execute on function public.zella_hold_followup_task(uuid, text) to service_role;
grant execute on function public.zella_hold_staff_text(uuid, text) to service_role;
grant execute on function public.zella_staff_text_rate_limited(uuid, text) to service_role;
grant execute on function public.zella_followup_reconcile(uuid, boolean, text) to authenticated, service_role;
grant execute on function public.zella_staff_text_reconcile(uuid, boolean, text) to authenticated, service_role;

-- the three functions replaced: exact text replacement of production's versions, archived first
do $$
declare e record; d text;
begin
  for e in select * from (values
    ('public.zella_admin_messaging_overview(timestamptz,timestamptz)', 'b9f11dc598915131f450eaaa2fc7a02a', '1c95136a826b726c103d4b3941507608',
     $o$      'reminders_unknown', (select count(*) from public.appointment_reminders where status = 'unknown'),   /* zella_reminder_unknown: ARC-4, OBS-4 */$o$,
     $n$      'reminders_unknown', (select count(*) from public.appointment_reminders where status = 'unknown'),   /* zella_reminder_unknown: ARC-4, OBS-4 */
      'followups_unknown', (select count(*) from public.followup_tasks where status = 'unknown'),   /* zella_text_unknown: ARC-4, OBS-4 */
      'staff_texts_unknown', (select count(*) from public.sms_messages where status = 'queued' and metadata ->> 'send_unknown' = 'true'),$n$),
    ('public.zella_message_policy_trg()', '9ac287b6881bfee997e0fd97eef428dc', '2674d2f58c42e96a38b9cae86f45e92a',
     $o$f.status in ('pending', 'in_progress', 'done')$o$,
     $n$f.status in ('pending', 'in_progress', 'done', 'unknown')$n$),
    ('public.zella_claim_staff_sms(integer)', 'c9be0ca99b85c4472f70dcf8d68a4044', 'd296c122b27a94cc2d11580f02186c7a',
     $o$limit greatest(1, least(coalesce(p_limit, 10), 25)) for update skip locked);
    return v_out;$o$,
     $n$limit greatest(1, least(coalesce(p_limit, 10), 25)) for update skip locked);
    perform public.zella_staff_texts_settle();   /* zella_text_unknown */
    return v_out;$n$),
    ('public.zella_claim_staff_sms(integer)', null, 'd296c122b27a94cc2d11580f02186c7a',
     $o$and created_at > now() - interval '1 hour';$o$,
     $n$and created_at > now() - interval '1 hour' and metadata ->> 'dedupe_key' not like 'staffsms:' || n.id || ':%';   /* zella_text_unknown: this alert's own texts aren't counted against it when it is tried again */$n$),
    ('public.zella_claim_staff_sms(integer)', null, 'd296c122b27a94cc2d11580f02186c7a',
     $o$      continue when v_msg is null;$o$,
     $n$      if v_msg is null then   /* zella_text_unknown: the same text again, once, after a rate limit */
        update public.sms_messages set from_number = v_from, updated_at = now(), metadata = metadata - 'rate_limited' - 'error'
         where business_id = n.business_id and metadata ->> 'dedupe_key' = 'staffsms:' || n.id || ':' || m.user_id
           and status = 'queued' and metadata ->> 'rate_limited' = 'true' and to_number = v_to and message_body = v_text returning id into v_msg;
      end if;
      continue when v_msg is null;$n$),
    ('public.zella_claim_staff_sms(integer)', null, 'd296c122b27a94cc2d11580f02186c7a',
     $o$  end loop;
  return v_out;$o$,
     $n$  end loop;
  perform public.zella_staff_texts_settle();   /* zella_text_unknown */
  return v_out;$n$)) v(sig, base, want, o, n) loop
    if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
    d := pg_get_functiondef(e.sig::regprocedure);
    if md5(d) = e.want then continue; end if;
    if e.base is not null then   -- a function's later rows go on from its first one
      if md5(d) <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, md5(d); end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_text_unknown', e.sig, d, md5(d))
      on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    end if;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    execute replace(d, e.o, e.n);
  end loop;
  for e in select * from (values
    ('public.zella_hold_followup_task(uuid,uuid,text,text)', '25fcc3c15a3d38c0a02bd566b04eea9c'), ('public.zella_hold_followup_task(uuid,text)', '73aef819ded0956a8aac89b998ae6ba6'),
    ('public.zella_followup_reconcile(uuid,boolean,text)', '83db0d3b723e73aeacc2d401ecf5a28e'), ('public.zella_hold_staff_text(uuid,text)', 'a98a387670f3288aeb4f398eb8473605'),
    ('public.zella_staff_text_reconcile(uuid,boolean,text)', '6a40b639d3c0649b2d8207ca2de8a5f1'),
    ('public.zella_admin_messaging_overview(timestamptz,timestamptz)', '1c95136a826b726c103d4b3941507608'), ('public.zella_message_policy_trg()', '2674d2f58c42e96a38b9cae86f45e92a'),
    ('public.zella_staff_text_rate_limited(uuid,text)', '5e3432442af7832462094764af6be9b7'), ('public.zella_staff_texts_settle()', 'd56558a87ff3b64c4189e933d6d62170'), ('public.zella_claim_staff_sms(integer)', 'd296c122b27a94cc2d11580f02186c7a')) v(sig, want) loop
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
