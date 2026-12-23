-- Zella Voice: a call or a social reply whose provider gave no answer is never made or sent twice (audit finding N1,
-- 22 Dec 2026; ARC-4, COM-3, COM-4, NN-11). The same rule texts and emails have (sql/zella_text_unknown.sql).
-- WHY: when Vapi gave no answer to "place this call", the callback or follow-up was counted as failed (or put back after 30
--   minutes) and dialled again, so a customer could be phoned twice. So could one whose call was placed but whose report
--   never came back. A Facebook, Instagram or WhatsApp reply was sent again after no answer or a server error.
-- WHAT IT ADDS:
--   1. outbound_call_attempts: one row per call we ask Vapi for, written before the request (server only). Its id is ours: it
--      goes in the call's name, which Vapi returns in its list of calls.
--   2. zella_call_attempt_begin(source, id, assistant, number): server only, just before the request. Only for an item being
--      called now, and never while an earlier attempt of it is open. The item is parked: still in progress and its try
--      counted, but no sweep puts it back.
--   3. zella_call_attempt_result(attempt, outcome, provider id, error): placed; refused (a clear refusal, handled as a failed
--      try as before); or unknown.
--   4. zella_call_attempts_to_check(limit), zella_call_attempt_checked(attempt, status, found, complete, provider id, call
--      outcome): an attempt that is unknown, never reported on for 10 minutes, or placed with no result for 45 minutes, is
--      looked up at Vapi: 2 minutes later, then after 5, 15, 30, 60 and 120. Found and ended: its result is recorded. Found and
--      running: looked at again. Vapi's documentation promises no time by which a new call is listed, so "not found" never
--      means "not made": after the last look the item is held for a person. A callback goes to Needs review (the Callbacks
--      page, where staff mark it reached or plan it again), a follow-up is held as unknown (zella_hold_followup_task);
--      one alert each. Nothing here ever dials; a later try goes through the claim, with its hours and limits.
--   5. zella_followup_reconcile: takes a held call too (made: done; not made: due once more at the next allowed time).
--   6. meta_outbox.status accepts 'unknown'. zella_meta_send_unknown(id, reason): server only, holds a reply with one alert.
--      zella_meta_claim_outbox holds a reply left "sending" by a stopped run instead of sending it again.
--      zella_failed_work lists held replies (unknown: true) first, with their own limit of 50, and gives a failed follow-up's
--      reason (error); zella_retry_failed sends one again and
--      zella_social_mark_sent(business, id) records that it was sent: the business's owner, admin or manager, who can see its
--      own inbox at Facebook, Instagram or WhatsApp. Both audited.
--   7. zella_dispatch_n8n starts Outbound Calls while an attempt is due a look.
-- VERSION GUARD (DB-3): functions replaced must be production's (or the file before this one's) or this file's; those made
--   must be absent or this file's. Otherwise VERSION_MISMATCH and nothing changes. Replaced ones are kept in
--   zella_function_archive. Read committed, under the zella_schema_change lock. Safe to run twice (DB-2).
-- TESTS: tests/send_unknown/run.sh (isolated Postgres only) and n8n/test.mjs (a pretend Vapi that loses answers).
-- ROLLBACK: sql/rollback/zella_send_unknown_rollback.sql: refuses (SEND_UNKNOWN) while a call attempt is open or a reply is
--   unknown; keeps outbound_call_attempts while it has rows (DB-4); otherwise exact.
-- DEPLOY: after sql/zella_text_unknown.sql, with the owner's approval (NN-4), before the Outbound Calls and Meta Sender
--   workflows that call it.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record; v_con text; v_cols text;
begin
  if to_regprocedure('public.zella_hold_followup_task(uuid,text)') is null or to_regprocedure('public.zella_followup_reconcile(uuid,boolean,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_text_unknown.sql first (zella_hold_followup_task)';
  end if;
  if to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: zella_mfa_satisfied is missing (sql/zella_admin_mfa.sql)';
  end if;
  v_con := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = to_regclass('public.meta_outbox') and conname = 'meta_outbox_status_check');
  if v_con is null or v_con not in (
       'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text])))',
       'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''unknown''::text])))') then
    raise exception 'VERSION_MISMATCH: meta_outbox_status_check is not production''s or this file''s (%)', v_con;
  end if;
  for f in select * from (values
      ('public.zella_call_attempt_begin(text,uuid,text,text)', '2c63fe4aa7e96bf16ef2b46f59919f24'), ('public.zella_call_attempt_result(uuid,text,text,text)', '261b66041a1ab4b8f7be211de6472f79'),
      ('public.zella_call_attempts_to_check(integer)', '4b288de2330413bf6e5cc192341bff04'), ('public.zella_call_attempt_checked(uuid,integer,boolean,boolean,text,text,text)', 'de3f3c4d895c9ff7705274e624b30b5a'),
      ('public.zella_call_checks_due()', '69c13eb5c3a4f92b6ee21d736817a1db'), ('public.zella_meta_send_unknown(uuid,text)', '1c52fefd9e842046416276d749510d57'),
      ('public.zella_social_mark_sent(uuid,uuid)', '3f52f05fff00410fd2ab95cb3d0a26b7')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
  if to_regclass('public.outbound_call_attempts') is not null then
    select string_agg(column_name || ':' || data_type, ',' order by ordinal_position) into v_cols
      from information_schema.columns where table_schema = 'public' and table_name = 'outbound_call_attempts';
    if v_cols is distinct from 'id:uuid,business_id:uuid,source:text,source_id:uuid,assistant_id:text,phone_number_id:text,status:text,provider_call_id:text,checks:integer,started_at:timestamp with time zone,next_check_at:timestamp with time zone,finished_at:timestamp with time zone' then
      raise exception 'VERSION_MISMATCH: a different outbound_call_attempts table already exists';
    end if;
    if exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'outbound_call_attempts' and policyname = 'zella_mfa_required')
       and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'outbound_call_attempts' and policyname = 'zella_mfa_required'
         and permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}' and with_check is not distinct from qual
         and replace(qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)') then
      raise exception 'VERSION_MISMATCH: zella_mfa_required on outbound_call_attempts is not the known pattern';
    end if;
  end if;
end $$;

do $$ begin
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.meta_outbox'::regclass and conname = 'meta_outbox_status_check') not like '%''unknown''%' then
    alter table public.meta_outbox drop constraint meta_outbox_status_check;
    alter table public.meta_outbox add constraint meta_outbox_status_check
      check (status = any (array['queued', 'sending', 'sent', 'failed', 'cancelled', 'unknown']));
  end if;
end $$;

create table if not exists public.outbound_call_attempts (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  source text not null check (source in ('callback', 'task')),
  source_id uuid not null,
  assistant_id text,
  phone_number_id text,
  status text not null default 'placing' check (status in ('placing', 'placed', 'unknown', 'refused', 'finished', 'held')),
  provider_call_id text,
  checks integer not null default 0,
  started_at timestamptz not null default now(),
  next_check_at timestamptz not null default now() + interval '10 minutes',
  finished_at timestamptz
);
create unique index if not exists outbound_call_attempts_one_open_idx on public.outbound_call_attempts (source, source_id) where status in ('placing', 'placed', 'unknown');
create index if not exists outbound_call_attempts_check_idx on public.outbound_call_attempts (next_check_at) where status in ('placing', 'placed', 'unknown');
create index if not exists outbound_call_attempts_business_idx on public.outbound_call_attempts (business_id);
comment on table public.outbound_call_attempts is 'Each call asked of the voice provider, written before the request, so one with no answer is looked up and never dialled twice (sql/zella_send_unknown.sql): server only';
alter table public.outbound_call_attempts enable row level security;
revoke all on table public.outbound_call_attempts from public, anon, authenticated;
-- the two step sign in rule every table has (sql/zella_mfa_enforcement.sql): nobody signed in reaches this one, but a later grant would
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'outbound_call_attempts' and policyname = 'zella_mfa_required') then
    create policy zella_mfa_required on public.outbound_call_attempts as restrictive for all to authenticated
      using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
  end if;
end $$;

create or replace function public.zella_call_attempt_begin(p_source text, p_id uuid, p_assistant_id text, p_phone_number_id text)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare v_biz uuid; v_status text; v_claimed timestamptz; v_id uuid;
begin
  if p_source = 'task' then
    select business_id, status, claimed_at into v_biz, v_status, v_claimed from public.followup_tasks where id = p_id and channel = 'call' for update;
  elsif p_source = 'callback' then
    select business_id, status, locked_at into v_biz, v_status, v_claimed from public.callbacks where id = p_id for update;
  else raise exception 'BAD_SOURCE'; end if;
  if v_biz is null then raise exception 'NOT_FOUND'; end if;
  if v_status <> 'in_progress' then return jsonb_build_object('ok', false, 'why', 'not_in_progress'); end if;
  -- parked (no claim time): an attempt of it is still open, so no second call
  if v_claimed is null then return jsonb_build_object('ok', false, 'why', 'earlier_attempt_open'); end if;
  -- claimed afresh, which only happens once the item was settled: an attempt left open from before is over
  update public.outbound_call_attempts set status = 'finished', finished_at = now()
   where source = p_source and source_id = p_id and status in ('placing', 'placed', 'unknown');
  insert into public.outbound_call_attempts (business_id, source, source_id, assistant_id, phone_number_id)
  values (v_biz, p_source, p_id, left(p_assistant_id, 100), left(p_phone_number_id, 100)) returning id into v_id;
  /* undone while this waited for the rollback's lock: refused, nothing recorded without its way out */
  if to_regprocedure('public.zella_call_attempt_result(uuid,text,text,text)') is null then raise exception 'NOT_AVAILABLE: zella_send_unknown was rolled back'; end if;
  -- parked: in progress, and no sweep puts it back (they go by these times)
  if p_source = 'task' then update public.followup_tasks set claimed_at = null, updated_at = now() where id = p_id;
  else update public.callbacks set locked_at = null, updated_at = now() where id = p_id; end if;
  return jsonb_build_object('ok', true, 'attempt_id', v_id);
end $function$;

create or replace function public.zella_call_attempt_result(p_attempt uuid, p_outcome text, p_provider_call_id text default null, p_error text default null)
returns text language plpgsql security definer set search_path = public as $function$
declare a public.outbound_call_attempts; v_open boolean;
begin
  if p_outcome is null or p_outcome not in ('placed', 'refused', 'unknown') then raise exception 'BAD_OUTCOME'; end if;
  select * into a from public.outbound_call_attempts where id = p_attempt for update;
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  if a.status not in ('placing', 'unknown') then return 'already_' || a.status; end if;
  if p_outcome = 'placed' then
    update public.outbound_call_attempts set status = 'placed', provider_call_id = left(p_provider_call_id, 200), next_check_at = now() + interval '45 minutes' where id = a.id;
    if a.source = 'task' then perform public.zella_mark_call_placed('task', a.source_id, p_provider_call_id); end if;
    return 'placed';
  elsif p_outcome = 'unknown' then
    update public.outbound_call_attempts set status = 'unknown', next_check_at = now() + interval '2 minutes' where id = a.id;
    return 'unknown';
  end if;
  update public.outbound_call_attempts set status = 'refused', finished_at = now() where id = a.id;
  if a.source = 'callback' then
    select exists (select 1 from public.callbacks where id = a.source_id and status = 'in_progress') into v_open;
    if v_open then perform public.zella_record_callback_attempt(a.source_id, 'failed_connection', null, left(p_error, 300)); end if;
  else
    select exists (select 1 from public.followup_tasks where id = a.source_id and status = 'in_progress') into v_open;
    if v_open then perform public.zella_complete_followup_task(a.source_id, 'failed', left(p_error, 300), null::text, null::uuid, 120); end if;
  end if;
  return 'refused';
end $function$;

create or replace function public.zella_call_checks_due() returns bigint
language sql stable security definer set search_path = public as $function$
  select count(*) from public.outbound_call_attempts where status in ('placing', 'placed', 'unknown') and next_check_at <= now();
$function$;

create or replace function public.zella_call_attempts_to_check(p_limit integer default 10)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare a public.outbound_call_attempts; v_res jsonb := '[]'::jsonb; v_live boolean;
  v_wait constant integer[] := array[5, 15, 30, 60, 120];
begin
  for a in select * from public.outbound_call_attempts where status in ('placing', 'placed', 'unknown') and next_check_at <= now()
            order by next_check_at limit greatest(1, least(coalesce(p_limit, 10), 25)) for update skip locked loop
    v_live := case a.source when 'callback' then exists (select 1 from public.callbacks where id = a.source_id and status = 'in_progress')
                            else exists (select 1 from public.followup_tasks where id = a.source_id and status = 'in_progress') end;
    if not v_live then   -- its report came back, or a person settled it
      update public.outbound_call_attempts set status = 'finished', finished_at = now() where id = a.id; continue;
    end if;
    update public.outbound_call_attempts set status = 'unknown', checks = checks + 1,
           next_check_at = now() + make_interval(mins => v_wait[least(checks + 1, 5)]) where id = a.id;
    v_res := v_res || jsonb_build_array(jsonb_build_object('attempt_id', a.id, 'source', a.source, 'source_id', a.source_id, 'provider_call_id', a.provider_call_id,
      'assistant_id', a.assistant_id, 'phone_number_id', a.phone_number_id,
      'from', to_char((a.started_at - interval '2 minutes') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'to', to_char((a.started_at + interval '15 minutes') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')));
  end loop;
  return v_res;
end $function$;

create or replace function public.zella_call_attempt_checked(p_attempt uuid, p_status_code integer, p_found boolean, p_complete boolean, p_provider_call_id text default null, p_outcome text default null, p_notes text default null)
returns text language plpgsql security definer set search_path = public as $function$
declare a public.outbound_call_attempts; v_what text;
begin
  select * into a from public.outbound_call_attempts where id = p_attempt for update;
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  if a.status <> 'unknown' then return 'already_' || a.status; end if;
  if coalesce(p_status_code between 200 and 299, false) and coalesce(p_found, false) and coalesce(p_provider_call_id, '') <> '' then
    update public.outbound_call_attempts set provider_call_id = left(p_provider_call_id, 200) where id = a.id;
    if a.source = 'task' then perform public.zella_mark_call_placed('task', a.source_id, p_provider_call_id); end if;
    if p_outcome is not null then   -- ended: the result its report would have brought
      update public.outbound_call_attempts set status = 'finished', finished_at = now() where id = a.id;
      perform public.zella_record_call_result(a.source, a.source_id, p_outcome, p_provider_call_id, coalesce(p_notes, 'Read from the voice provider: its report never arrived.'));
      return 'recorded';
    end if;
  end if;
  if a.checks < 6 then return 'check_again'; end if;   -- p_complete false (a full page, an error) and "not found" alike: neither is proof
  update public.outbound_call_attempts set status = 'held', finished_at = now() where id = a.id;
  v_what := case when a.provider_call_id is not null or coalesce(p_found, false) then 'The call was made, but its result never arrived.'
                 when coalesce(p_complete, false) then 'The voice provider doesn''t list this call, but never answered whether it was made.'
                 else 'The voice provider couldn''t be asked whether this call was made.' end;
  if a.source = 'task' then
    perform public.zella_hold_followup_task(a.source_id, v_what);
  else
    update public.callbacks set status = 'needs_review', outcome = 'unknown', auto_call = false, updated_at = now() where id = a.source_id and status = 'in_progress';
    if found then
      perform public.zella_notify(a.business_id, 'callback_review', 'A callback needs a person', v_what || ' Zella Voice won''t call again by itself.', 'warning', 'callbacks', a.source_id);
      perform public.zella_platform_alert('call_unknown', 'A call may or may not have been made', v_what || ' It won''t be made again by itself; the business was told.', 'urgent',
        a.business_id, 'call_unknown:' || a.source_id, jsonb_build_object('callback_id', a.source_id, 'attempt_id', a.id));
    end if;
  end if;
  return 'held';
end $function$;

create or replace function public.zella_meta_send_unknown(p_id uuid, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare o public.meta_outbox;
begin
  update public.meta_outbox set status = 'unknown', last_error = left(coalesce(nullif(btrim(p_reason), ''), 'no_answer'), 200) where id = p_id and status = 'sending' returning * into o;
  if o.id is null then return 'not_sending'; end if;
  perform public.zella_platform_alert('meta_send_unknown', 'A Facebook, Instagram or WhatsApp reply may or may not have been sent',
    'The provider gave no clear answer. It won''t be sent again by itself; the business can see it on Sending failed.', 'warning', o.business_id, 'meta_send_unknown:' || o.id, jsonb_build_object('outbox_id', o.id, 'channel', o.channel));
  perform public.zella_notify_owners(o.business_id, 'social_reply_unknown', 'A reply may not have been sent',
    'Check the conversation in your Facebook, Instagram or WhatsApp inbox, then say on Sending failed whether it was sent.', 'warning', 'failed');
  return 'unknown';
end $function$;

create or replace function public.zella_social_mark_sent(p_business_id uuid, p_id uuid)
returns text language plpgsql security definer set search_path = public as $function$
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  update public.meta_outbox set status = 'sent', last_error = null where id = p_id and business_id = p_business_id and status = 'unknown';
  if not found then raise exception 'NOT_UNKNOWN'; end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, auth.uid(), 'social_reply.reconciled', 'social', p_id, jsonb_build_object('status', 'unknown'), jsonb_build_object('status', 'sent'));
  return 'sent';
end $function$;

do $$ declare f text; begin
  foreach f in array array['zella_call_attempt_begin(text,uuid,text,text)', 'zella_call_attempt_result(uuid,text,text,text)', 'zella_call_attempts_to_check(integer)',
      'zella_call_attempt_checked(uuid,integer,boolean,boolean,text,text,text)', 'zella_meta_send_unknown(uuid,text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
  revoke all on function public.zella_call_checks_due() from public, anon, authenticated, service_role;   -- the dispatcher only
  revoke all on function public.zella_social_mark_sent(uuid, uuid) from public, anon;
  grant execute on function public.zella_social_mark_sent(uuid, uuid) to authenticated, service_role;
end $$;

do $$
declare e record; d text;
begin
  for e in select * from (values
    ('public.zella_followup_reconcile(uuid,boolean,text)', '83db0d3b723e73aeacc2d401ecf5a28e', '32d26876e524ecee6be864e24aaf5941',
     $o$  if t.channel not in ('sms', 'email') then raise exception 'CHANNEL_NOT_SUPPORTED: only a text or an email is resolved here'; end if;$o$,
     $n$  /* zella_send_unknown: a call too; it has no logged message */$n$),
    ('public.zella_followup_reconcile(uuid,boolean,text)', null, '32d26876e524ecee6be864e24aaf5941',
     $o$case t.channel when 'sms' then 'sms_sent' else 'email_sent' end$o$, $n$case t.channel when 'sms' then 'sms_sent' when 'call' then 'call_made' else 'email_sent' end$n$),
    ('public.zella_meta_claim_outbox(integer)', 'fdacfd8900136bf224b172d82ee1e97f', '0ac41e31fa6e7f32eab3a8251805ff00',
     $o$    select * into c from public.meta_connections where page_id = o.page_id and business_id = o.business_id;
$o$,
     $n$    if o.status = 'sending' then   /* zella_send_unknown: a stopped run may have sent it (ARC-4) */
      perform public.zella_meta_send_unknown(o.id, 'no_answer'); continue;
    end if;
    select * into c from public.meta_connections where page_id = o.page_id and business_id = o.business_id;
$n$),
    ('public.zella_failed_work(uuid)', '405c08a02310544499d9d84f95cf6c9d', '757f9b58abc740f4609d27b812177f86',
     $o$    'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'channel', channel, 'outcome', outcome, 'at', updated_at) order by updated_at desc)
                         from (select * from public.followup_tasks where business_id = p_business_id and status = 'failed' and updated_at > now() - interval '7 days' limit 50) t), '[]'::jsonb),
    'reminders', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'channel', channel, 'error', error, 'due_at', due_at) order by due_at desc)
                         from (select * from public.appointment_reminders where business_id = p_business_id and status = 'failed' and due_at > now() - interval '7 days' limit 50) t), '[]'::jsonb),
    'social', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'channel', channel, 'error', last_error, 'at', created_at) order by created_at desc)
                         from (select * from public.meta_outbox where business_id = p_business_id and status = 'failed' and created_at > now() - interval '7 days' limit 50) t), '[]'::jsonb));$o$,
     $n$    /* zella_send_unknown: each list is the newest 50, and a follow up says why it failed */
    'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'channel', channel, 'outcome', outcome, 'error', outcome_notes, 'at', updated_at) order by updated_at desc)
                         from (select * from public.followup_tasks where business_id = p_business_id and status = 'failed' and updated_at > now() - interval '7 days' order by updated_at desc limit 50) t), '[]'::jsonb),
    'reminders', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'channel', channel, 'error', error, 'due_at', due_at) order by due_at desc)
                         from (select * from public.appointment_reminders where business_id = p_business_id and status = 'failed' and due_at > now() - interval '7 days' order by due_at desc limit 50) t), '[]'::jsonb),
    /* zella_send_unknown: a reply that may have been sent stays listed until someone says, first and with its own room: newer failures never hide it */
    'social', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'channel', channel, 'error', last_error, 'at', created_at, 'unknown', status = 'unknown') order by status = 'unknown' desc, created_at desc)
                         from ((select * from public.meta_outbox where business_id = p_business_id and status = 'unknown' order by created_at limit 50)
                               union all (select * from public.meta_outbox where business_id = p_business_id and status = 'failed' and created_at > now() - interval '7 days' order by created_at desc limit 50)) t), '[]'::jsonb));$n$),
    ('public.zella_retry_failed(uuid,text,uuid)', 'c561eae947474b14b90463d3898353ad', '8509ee5bd69794024f00b851e7ee2c5a',
     $o$last_error = null where id = p_id and business_id = p_business_id and status = 'failed';
  else raise$o$,
     $n$last_error = null where id = p_id and business_id = p_business_id and status in ('failed', 'unknown');   /* zella_send_unknown: a person saw it wasn't sent */
  else raise$n$),
    ('public.zella_dispatch_n8n()', '49cd9b0019e88305b523db2b32414c9f', '0dd15c8cd70e2c0c316402ac5d06cabb',
     $o$      when 'outbound-calls' then (select count(*)$o$,
     $n$      when 'outbound-calls' then public.zella_call_checks_due() /* zella_send_unknown */ + (select count(*)$n$)) v(sig, base, want, o, n) loop
    if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
    d := pg_get_functiondef(e.sig::regprocedure);
    if md5(d) = e.want then continue; end if;
    if e.base is not null then
      if md5(d) <> e.base then raise exception 'VERSION_MISMATCH: % is not the version this file was written for (md5 %)', e.sig, md5(d); end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_send_unknown', e.sig, d, md5(d))
      on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    end if;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    execute replace(d, e.o, e.n);
  end loop;
  for e in select * from (values
    ('public.zella_call_attempt_begin(text,uuid,text,text)', '2c63fe4aa7e96bf16ef2b46f59919f24'), ('public.zella_call_attempt_result(uuid,text,text,text)', '261b66041a1ab4b8f7be211de6472f79'),
    ('public.zella_call_attempts_to_check(integer)', '4b288de2330413bf6e5cc192341bff04'), ('public.zella_call_attempt_checked(uuid,integer,boolean,boolean,text,text,text)', 'de3f3c4d895c9ff7705274e624b30b5a'),
    ('public.zella_call_checks_due()', '69c13eb5c3a4f92b6ee21d736817a1db'), ('public.zella_meta_send_unknown(uuid,text)', '1c52fefd9e842046416276d749510d57'),
    ('public.zella_social_mark_sent(uuid,uuid)', '3f52f05fff00410fd2ab95cb3d0a26b7'), ('public.zella_followup_reconcile(uuid,boolean,text)', '32d26876e524ecee6be864e24aaf5941'),
    ('public.zella_meta_claim_outbox(integer)', '0ac41e31fa6e7f32eab3a8251805ff00'), ('public.zella_failed_work(uuid)', '757f9b58abc740f4609d27b812177f86'),
    ('public.zella_retry_failed(uuid,text,uuid)', '8509ee5bd69794024f00b851e7ee2c5a'), ('public.zella_dispatch_n8n()', '0dd15c8cd70e2c0c316402ac5d06cabb')) v(sig, want) loop
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
