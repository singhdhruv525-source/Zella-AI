-- Zella Voice: text alerts to a business's own team record a dry run while texting is off, and emergencies are never
-- texted (ARC-8, AUT-4; owner decisions, 4 Dec 2026).
-- Purpose:
--   Before: urgent notifications were marked 'pending' for a text even while the platform switch sms_live was off (or
--   no sender number was set). zella_claim_staff_sms returned nothing in that case and the dispatcher never woke the
--   worker, so the rows stayed pending and quietly expired after 6 hours: no dry run, no reason (breaks ARC-8, AUT-4).
--   Now:
--   1. staff_notifications.sms_status also allows 'dry_run'; a new column sms_reason says why a text alert was not sent
--      (sms_live_off, no_sender, business_inactive, hourly_limit, emergency_not_texted).
--   2. zella_staff_sms_off_reason() (server only): one place for the switch check. sms_live_off when sms_live is not
--      true, no_sender when sms_from_number is empty, otherwise null.
--   3. zella_mark_staff_sms (the insert trigger): an alert that would be marked for a text while the switch is off is
--      recorded at once as dry_run with the reason, so nothing waits for a worker that will not come. An emergency
--      (kind emergency_call) is never marked for a text, whatever zella.notify_via says (owner, 4 Dec 2026: an
--      emergency reaches the business by email from Zella Voice and the in-app pop-up only). Everything else is
--      exactly production's version: who is texted, which alerts, the notify_via choices.
--   4. zella_claim_staff_sms: with the switch off, each due alert (pending, or sending with a lost claim, within the
--      same 6 hours) is recorded as dry_run with the reason, at most p_limit per call, and nothing is handed out; an
--      emergency still waiting from before this file is skipped (emergency_not_texted) instead, never a dry run. With
--      it on: as today (who, what, the platform number as sender, the 5 per business per hour cap), and a skip now
--      keeps its reason (business_inactive, hourly_limit); a waiting emergency is skipped the same way, never texted.
--   5. zella_dispatch_n8n (the every minute database job): while the switch is off it still wakes no worker for team
--      texts, and now calls the claim itself (at most 25 a run, whatever n8n_dispatch_enabled says), so alerts that
--      were waiting when texting was switched off, and those waiting when this file is applied, are recorded on its
--      next runs instead of expiring unrecorded or being sent if texting comes back on within 6 hours. A failure
--      raises one grouped scheduler_failed alert and never stops the dispatcher. Everything else is production's.
--   Unchanged: the n8n Staff Texts workflow; texts still come from the Zella Voice platform number (owner, 4 Dec
--   2026). Not covered here: push notifications to phones (D-40) and the 15 minute re-alert
--   (sql/zella_emergency_ack.sql, built, not applied) are separate, later work. A text already handed to n8n before
--   this file commits can't be recalled by it: docs/admin/DEPLOY_ORDER.md lists the check to run first, and the order
--   with sql/zella_event_dispatch.sql (apply that one first; it accepts only production's dispatcher).
-- Dependencies: production's zella_mark_staff_sms (md5 31ec5d253aa8d8c1a4e48daf593a0f22), zella_claim_staff_sms
--   (md5 05a0f70f62564b8b033fec6d6637fd11) and zella_dispatch_n8n (md5 48ebbf41429852c7f5a04a35bd09ff4f, after
--   sql/zella_dispatch_response.sql), archived first. sql/zella_notify_via.sql and sql/zella_staff_sms.sql
--   (both not in sql/MANIFEST; their content is live through the baseline) must never be re-run after this file:
--   they would put the old trigger and claim back without a guard.
-- Who can do what after it: unchanged. The claim and the reason are server only; members can't call them.
-- Version guard (DB-3): the three functions must be production's versions or this file's, and the status check
--   production's or this file's, else VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Verify: tests/staff_sms_dry_run/run.sh. Rollback: sql/rollback/zella_staff_sms_dry_run_rollback.sql (exact).
-- Needs the owner's approval before production (NN-4). Nothing is sent by this file.
begin;

-- one schema change at a time: read committed, then the project's schema change lock, before the version check, so
-- the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record; d text; c text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.staff_notifications') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_mark_staff_sms()', '31ec5d253aa8d8c1a4e48daf593a0f22', '6edb21f836499808bafd4a5917f4d5ee'),
      ('public.zella_claim_staff_sms(integer)', '05a0f70f62564b8b033fec6d6637fd11', 'c9be0ca99b85c4472f70dcf8d68a4044'),
      ('public.zella_dispatch_n8n()', '48ebbf41429852c7f5a04a35bd09ff4f', '49cd9b0019e88305b523db2b32414c9f')) t(sig, prod, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(to_regprocedure(f.sig));
    if md5(d) = f.prod then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_staff_sms_dry_run', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> f.mine then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', f.sig;
    end if;
  end loop;
  select pg_get_constraintdef(oid) into c from pg_constraint where conrelid = 'public.staff_notifications'::regclass and conname = 'staff_notifications_sms_status_check';
  if c is distinct from 'CHECK ((sms_status = ANY (ARRAY[''pending''::text, ''sending''::text, ''done''::text, ''skipped''::text])))'
     and c is distinct from 'CHECK ((sms_status = ANY (ARRAY[''pending''::text, ''sending''::text, ''done''::text, ''skipped''::text, ''dry_run''::text])))' then
    raise exception 'VERSION_MISMATCH: staff_notifications_sms_status_check is not a version this file was written for';
  end if;
  if c not like '%dry_run%' then
    alter table public.staff_notifications drop constraint staff_notifications_sms_status_check;
    alter table public.staff_notifications add constraint staff_notifications_sms_status_check
      check (sms_status in ('pending', 'sending', 'done', 'skipped', 'dry_run'));
  end if;
end $$;

alter table public.staff_notifications add column if not exists sms_reason text;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.staff_notifications'::regclass and conname = 'staff_notifications_sms_reason_check') then
    alter table public.staff_notifications add constraint staff_notifications_sms_reason_check
      check (sms_reason in ('sms_live_off', 'no_sender', 'business_inactive', 'hourly_limit', 'emergency_not_texted'));
  end if;
end $$;
comment on column public.staff_notifications.sms_reason is 'Why a text alert was not sent: sms_live_off, no_sender, business_inactive, hourly_limit, emergency_not_texted (sql/zella_staff_sms_dry_run.sql).';

-- the one switch check for team text alerts: null when texts may go, otherwise the reason they don't
create or replace function public.zella_staff_sms_off_reason() returns text
language sql stable security definer set search_path = public as $$
  select case
    when not coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false) then 'sms_live_off'
    when nullif(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', '') is null then 'no_sender'
  end
$$;
revoke all on function public.zella_staff_sms_off_reason() from public, anon, authenticated;
grant execute on function public.zella_staff_sms_off_reason() to service_role;

CREATE OR REPLACE FUNCTION public.zella_mark_staff_sms()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_via text := coalesce(nullif(current_setting('zella.notify_via', true), ''), 'both'); v_ok boolean; v_off text;
begin
  -- an emergency reaches the business by email and the in-app pop-up, never by text (owner, 4 Dec 2026)
  if new.kind = 'emergency_call' then
    new.sms_status := null;
    return new;
  end if;
  select exists (select 1 from public.business_members m where m.business_id = new.business_id and m.status = 'active' and m.sms_alerts
                  and (new.user_id is null and m.role in ('owner', 'admin') or m.user_id = new.user_id)) into v_ok;
  if v_via = 'sms' then
    if v_ok then new.sms_status := 'pending'; new.delivery_status := 'skipped'; end if;
  elsif v_via = 'email' then
    new.sms_status := null;
  elsif (new.severity = 'urgent' or (new.kind = 'on_call_starting' and new.user_id is not null)) and v_ok then -- zella_on_call_text
    new.sms_status := 'pending';
  end if;
  -- texting is off: recorded as a dry run with the reason at once, never left waiting to expire (ARC-8, AUT-4)
  if new.sms_status = 'pending' then
    v_off := public.zella_staff_sms_off_reason();
    if v_off is not null then new.sms_status := 'dry_run'; new.sms_reason := v_off; end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_claim_staff_sms(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_off text := public.zella_staff_sms_off_reason();
  v_from text := nullif(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', '');
  n record; m record; v_out jsonb := '[]'::jsonb; v_to text; v_digits text; v_text text; v_msg uuid; v_sent integer; v_bn text;
begin
  if v_off is not null then
    -- texting is off: each due alert is recorded as a dry run with the reason, nothing is handed out (ARC-8, AUT-4);
    -- an emergency marked before this file is skipped as one, never a dry run (owner, 4 Dec 2026)
    update public.staff_notifications s
       set sms_status = case when s.kind = 'emergency_call' then 'skipped' else 'dry_run' end,
           sms_reason = case when s.kind = 'emergency_call' then 'emergency_not_texted' else v_off end
     where s.id in (select sn.id from public.staff_notifications sn
                     where (sn.sms_status = 'pending' or (sn.sms_status = 'sending' and sn.sms_claimed_at < now() - interval '15 minutes'))
                       and sn.created_at > now() - interval '6 hours'
                     order by sn.created_at limit greatest(1, least(coalesce(p_limit, 10), 25)) for update skip locked);
    return v_out;
  end if;
  for n in select sn.* from public.staff_notifications sn
            where (sn.sms_status = 'pending' or (sn.sms_status = 'sending' and sn.sms_claimed_at < now() - interval '15 minutes'))
              and sn.created_at > now() - interval '6 hours'
            order by sn.created_at limit greatest(1, least(coalesce(p_limit, 10), 25)) for update skip locked loop
    update public.staff_notifications set sms_status = 'sending', sms_claimed_at = now() where id = n.id;
    -- an emergency marked before sql/zella_staff_sms_dry_run.sql: never texted (owner, 4 Dec 2026)
    if n.kind = 'emergency_call' then update public.staff_notifications set sms_status = 'skipped', sms_reason = 'emergency_not_texted' where id = n.id; continue; end if;
    select b.name into v_bn from public.businesses b where b.id = n.business_id and b.suspended_at is null and b.cancelled_at is null;
    if v_bn is null then update public.staff_notifications set sms_status = 'skipped', sms_reason = 'business_inactive' where id = n.id; continue; end if;
    select count(*) into v_sent from public.sms_messages where business_id = n.business_id and metadata ->> 'staff_alert' = 'true' and created_at > now() - interval '1 hour';
    if v_sent >= 5 then update public.staff_notifications set sms_status = 'skipped', sms_reason = 'hourly_limit' where id = n.id; continue; end if;
    v_text := left(regexp_replace('Zella Voice: ' || n.title || coalesce('. ' || n.body, ''), '\s+', ' ', 'g'), 300);
    for m in select bm.user_id, p.phone from public.business_members bm join public.profiles p on p.id = bm.user_id
              where bm.business_id = n.business_id and bm.status = 'active' and bm.sms_alerts
                and ((n.user_id is null and bm.role in ('owner', 'admin')) or bm.user_id = n.user_id) loop
      v_digits := regexp_replace(coalesce(m.phone, ''), '\D', '', 'g');
      v_to := case when coalesce(m.phone, '') like '+%' and length(v_digits) between 8 and 15 then '+' || v_digits
                   when length(v_digits) = 10 then '+1' || v_digits
                   when length(v_digits) = 11 and left(v_digits, 1) = '1' then '+' || v_digits end;
      continue when v_to is null;
      insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, metadata)
      values (n.business_id, 'outbound', 'queued', v_from, v_to, v_text, jsonb_build_object('dedupe_key', 'staffsms:' || n.id || ':' || m.user_id, 'staff_alert', 'true'))
      on conflict (business_id, (metadata ->> 'dedupe_key')) where metadata ->> 'dedupe_key' is not null do nothing
      returning id into v_msg;
      continue when v_msg is null;
      v_out := v_out || jsonb_build_array(jsonb_build_object('message_id', v_msg, 'from', v_from, 'to', v_to, 'text', v_text));
    end loop;
    update public.staff_notifications set sms_status = 'done' where id = n.id;
  end loop;
  return v_out;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_dispatch_n8n()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_base text := nullif(trim(public.zella_setting('n8n_base_url', '""'::jsonb) #>> '{}'), '');
  v_on boolean := coalesce(public.zella_setting('n8n_dispatch_enabled', 'false'::jsonb) = 'true'::jsonb, false);
  v_secret text; w record; n integer; st public.n8n_dispatch_state; v_same integer; v_res jsonb := '{}'::jsonb; v_spam integer := 0; v_reconcile integer := 0; v_reviews integer := 0;
  v_req bigint; v_resp jsonb; v_code integer; prev record; v_written integer;
  v_text_kinds text[] := array['no_show_follow_up', 'post_appointment_follow_up', 'quote_follow_up', 'lead_reactivation', 'callback_sms', 'welcome_new_customer', 'feedback_request', 'cancellation_confirmation', 'record_status_update', 'service_due', 'no_response_follow_up', 'reschedule_confirmation', 'booking_follow_up', 'service_completed', 'lead_follow_up', 'lead_final_follow_up', 'reply_confirmed', 'reply_reschedule', 'reply_help', 'waitlist_offer', 'cross_sell'];
  v_email_kinds text[] := array['no_show_follow_up', 'post_appointment_follow_up', 'quote_follow_up', 'lead_reactivation', 'callback_sms', 'welcome_new_customer', 'feedback_request', 'cancellation_confirmation', 'record_status_update', 'service_due', 'no_response_follow_up', 'reschedule_confirmation', 'booking_follow_up', 'service_completed', 'lead_follow_up', 'lead_final_follow_up', 'cross_sell'];
begin
  -- team text alerts while texting is off (sms_live off or no sender): no worker is woken for them, so each due one is
  -- recorded here, by the database, as a dry run with its reason (an old emergency: skipped, never texted), at most 25
  -- a run, whatever n8n's own switch says. The claim does the recording (one place, ARC-7); a failure raises one
  -- grouped alert and never stops the dispatcher (ARC-5, ARC-8, AUT-4, AUT-5; sql/zella_staff_sms_dry_run.sql)
  if public.zella_staff_sms_off_reason() is not null then
    begin
      perform public.zella_claim_staff_sms(25);
    exception when others then
      perform public.zella_platform_alert('scheduler_failed', 'Scheduled job failed: staff text dry runs',
        'Recording team text alerts as dry runs while texting is off failed.', 'warning', null, 'staff_sms_dry_run', jsonb_build_object('sqlstate', sqlstate));
    end;
  end if;
  if not v_on then return jsonb_build_object('skipped', 'switched_off'); end if;
  if v_base is null then return jsonb_build_object('skipped', 'no_base_url'); end if;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_n8n_secret' limit 1;
  if v_secret is null or v_secret = '' then return jsonb_build_object('skipped', 'no_secret'); end if;
  if to_regprocedure('public.zella_spam_work_waiting()') is not null then
    begin execute 'select public.zella_spam_work_waiting()' into v_spam; exception when others then v_spam := 0; end;
  end if;
  if to_regprocedure('public.zella_call_reconcile_waiting()') is not null then
    begin execute 'select public.zella_call_reconcile_waiting()' into v_reconcile; exception when others then v_reconcile := 0; end;
  end if;

  if to_regprocedure('public.zella_review_work_waiting()') is not null then
    begin execute 'select public.zella_review_work_waiting()' into v_reviews; exception when others then v_reviews := 0; end;
  end if;

  -- n8n's answer to each workflow's previous hand over. pg_net fills net._http_response after the request is sent, so
  -- it is read here, on the next run, never waited for. 401 or 403 (wrong secret, one alert for all
  -- workflows) and 404 (that workflow isn't published) raise an alert; a later success resolves them. Columns are read through to_jsonb so any pg_net version works.
  if to_regclass('net._http_response') is not null then
    -- every request still waiting for its answer, oldest first: a run can send a new request before the previous one's
    -- answer exists, so no request id is dropped until its answer is read
    for prev in select st0.workflow, rid from public.n8n_dispatch_state st0, unnest(st0.pending_request_ids) with ordinality u(rid, ord)
                 where cardinality(st0.pending_request_ids) > 0 order by st0.workflow, u.ord loop
      begin
        execute 'select to_jsonb(r) from net._http_response r where r.id = $1' into v_resp using prev.rid;
      exception when others then v_resp := null;
      end;
      continue when v_resp is null;
      v_code := case when coalesce(v_resp ->> 'status_code', '') ~ '^[0-9]{1,3}$' then (v_resp ->> 'status_code')::integer end;
      update public.n8n_dispatch_state set response_request_id = prev.rid, last_status_code = v_code,
             last_response_at = coalesce(case when v_resp ->> 'created' is not null then (v_resp ->> 'created')::timestamptz end, now()),
             last_error = left(coalesce(nullif(v_resp ->> 'error_msg', ''), case when (v_resp ->> 'timed_out') = 'true' then 'Timed out' end), 200),
             pending_request_ids = array_remove(pending_request_ids, prev.rid)
       -- only an answer newer than the one recorded is written; the condition is checked by the write itself, so two
       -- overlapping runs can never put an older answer over a newer one
       where workflow = prev.workflow and (response_request_id is null or response_request_id < prev.rid);
      get diagnostics v_written = row_count;
      if v_written = 0 then
        -- an older answer only leaves the queue: no overwrite, no alert raised or resolved from it
        update public.n8n_dispatch_state set pending_request_ids = array_remove(pending_request_ids, prev.rid) where workflow = prev.workflow;
        continue;
      end if;
      if v_code in (401, 403, 404) then
        perform public.zella_platform_alert('n8n_dispatch_refused',
          case when v_code = 404 then 'n8n has no published workflow for ' || prev.workflow else 'n8n refused the dispatcher (wrong secret?)' end,
          'n8n answered ' || v_code || ' when the dispatcher handed over ' || prev.workflow || '.',
          case when v_code = 404 then 'warning' else 'urgent' end, null, case when v_code = 404 then prev.workflow else 'n8n_secret' end,
          jsonb_build_object('workflow', prev.workflow, 'status_code', v_code, 'request_id', prev.rid));
      elsif v_code between 200 and 299 then
        -- this workflow's own "not published" alert only; the shared secret alert is settled below
        update public.platform_alerts set status = 'resolved', resolved_at = now(), resolution_note = 'n8n answered ' || v_code
         where kind = 'n8n_dispatch_refused' and dedupe_key = prev.workflow and status <> 'resolved';
      end if;
    end loop;
    -- the secret alert is shared by every workflow: resolved only once no workflow's latest answer is a refusal and a
    -- success came after the refusal it records (request ids grow, so "after" is a higher id)
    if not exists (select 1 from public.n8n_dispatch_state where last_status_code in (401, 403)) then
      update public.platform_alerts a set status = 'resolved', resolved_at = now(), resolution_note = 'n8n accepts the dispatcher again'
       where a.kind = 'n8n_dispatch_refused' and a.dedupe_key = 'n8n_secret' and a.status <> 'resolved'
         and exists (select 1 from public.n8n_dispatch_state x where x.last_status_code between 200 and 299
                       and x.response_request_id > coalesce((a.meta ->> 'request_id')::bigint, 0));
    end if;
  end if;

  for w in select * from (values ('event-router'), ('sms-sender'), ('email-sender'), ('followup-texts'), ('followup-emails'), ('owner-emails'), ('outbound-calls'), ('knowledge-sync'), ('calendar-sync'), ('connection-tests'), ('meta-leads'), ('meta-sender'), ('meta-health'), ('website-crawl'), ('staff-sms'), ('call-intel'), ('admin-alerts'), ('spam-response'), ('call-reconcile'), ('review-replies')) as t(name) loop
    n := case w.name
      when 'event-router' then (select count(*) from public.automation_events
         where (status = 'received' and coalesce(next_attempt_at, now()) <= now()) or (status = 'processing' and claimed_at < now() - interval '10 minutes'))
      when 'sms-sender' then (select count(*) from public.appointment_reminders where status = 'pending' and channel = 'sms' and due_at <= now())
      when 'email-sender' then (select count(*) from public.appointment_reminders where status = 'pending' and channel = 'email' and due_at <= now())
      when 'followup-texts' then (select count(*) from public.followup_tasks where status = 'pending' and channel = 'sms' and due_at <= now() and kind = any (v_text_kinds))
      when 'followup-emails' then (select count(*) from public.followup_tasks where status = 'pending' and channel = 'email' and due_at <= now() and kind = any (v_email_kinds))
      when 'outbound-calls' then (select count(*) from public.followup_tasks where status = 'pending' and channel = 'call' and due_at <= now())
         + (select count(*) from public.callbacks where status in ('scheduled', 'retry_scheduled', 'due') and due_at <= now() and auto_call
              and (locked_at is null or locked_at < now() - interval '15 minutes'))
      when 'knowledge-sync' then (select count(*) from public.knowledge_items where status = 'processing')
         + case when coalesce(public.zella_setting('knowledge_ai_live', 'false'::jsonb) = 'true'::jsonb, false)
                then (select count(*) from public.knowledge_gaps where status = 'open' and suggested_at is null and suggestion_attempts < 3) else 0 end
      when 'call-intel' then case when coalesce(public.zella_setting('call_intel_live', 'false'::jsonb) = 'true'::jsonb, false)
         then (select count(*) from public.call_insights where (status = 'pending' and attempts < 3) or (status = 'processing' and claimed_at < now() - interval '15 minutes')) else 0 end
      when 'calendar-sync' then case when public.zella_calendar_live()
         then (select count(*) from public.calendar_sync_queue where status = 'pending' and due_at <= now())
            + (select count(*) from public.calendar_connections where status = 'active' and busy_refresh_due_at <= now()) else 0 end
      when 'connection-tests' then case when public.zella_provider_checks_live()
         then (select count(*) from unnest(array['telnyx', 'vapi', 'resend']) p where not exists (select 1 from public.provider_health h where h.provider = p
                 and (coalesce(h.checked_at, 'epoch') > now() - interval '3 hours' or coalesce(h.claimed_at, 'epoch') > now() - interval '10 minutes'))) else 0 end
      when 'meta-leads' then (select count(*) from public.meta_events where kind = 'lead'
         and ((status = 'pending' and next_try_at <= now()) or (status = 'processing' and claimed_at < now() - interval '10 minutes')))
      when 'meta-sender' then (select count(*) from public.meta_outbox where (status = 'queued' and next_try_at <= now()) or (status = 'sending' and claimed_at < now() - interval '10 minutes'))
      when 'meta-health' then (select count(*) from public.meta_connections where status in ('connected', 'error') and next_check_at <= now())
      when 'website-crawl' then case when public.zella_website_crawl_live()
         then (select count(*) from public.website_pages wp join public.website_sources ws on ws.id = wp.source_id and ws.status = 'active'
                where wp.status in ('approved', 'broken', 'missing') and wp.next_fetch_at <= now() and (wp.claimed_at is null or wp.claimed_at < now() - interval '10 minutes'))
            + (select count(*) from public.website_sources where status = 'active' and next_discovery_at <= now()) else 0 end
      when 'staff-sms' then case when coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false)
         then (select count(*) from public.staff_notifications where created_at > now() - interval '6 hours'
                 and (sms_status = 'pending' or (sms_status = 'sending' and sms_claimed_at < now() - interval '15 minutes'))) else 0 end
      when 'admin-alerts' then case when coalesce(public.zella_setting('email_live', 'false'::jsonb) = 'true'::jsonb, false)
                                     and nullif(trim(public.zella_setting('email_from_address', '""'::jsonb) #>> '{}'), '') is not null
         then (select count(*) from public.platform_alerts s where s.status = 'open' and (s.notified_at is null
                     or (s.meta ? 'email_claimed_at' and not s.meta ? 'emailed_at'
                         and s.notified_at < now() - interval '15 minutes'
                         and coalesce((s.meta ->> 'email_attempts')::int, 0) < 2))) else 0 end
      when 'spam-response' then coalesce(v_spam, 0)
      when 'call-reconcile' then coalesce(v_reconcile, 0)
      when 'review-replies' then coalesce(v_reviews, 0)
      when 'owner-emails (retired)' then (select count(*) from public.staff_notifications s join public.businesses b on b.id = s.business_id
         where b.suspended_at is null and b.cancelled_at is null
           and (s.delivery_status = 'pending' or (s.delivery_status = 'sending' and s.claimed_at < now() - interval '30 minutes')))
      else 0 end;
    if n = 0 then
      update public.n8n_dispatch_state set last_count = 0, consecutive_same = 0 where workflow = w.name;
      continue;
    end if;

    insert into public.n8n_dispatch_state (workflow) values (w.name) on conflict do nothing;
    select * into st from public.n8n_dispatch_state where workflow = w.name;
    if st.last_triggered_at > now() - interval '8 seconds' then continue; end if;
    v_same := case when n >= st.last_count and st.last_triggered_at > now() - interval '10 minutes' then st.consecutive_same + 1 else 0 end;
    if v_same >= 12 and st.last_triggered_at > now() - interval '15 minutes' then
      update public.n8n_dispatch_state set last_count = n, consecutive_same = v_same where workflow = w.name;
      v_res := v_res || jsonb_build_object(w.name, 'backed_off');
      continue;
    end if;

    v_req := net.http_post(url := v_base || '/webhook/zella/run/' || w.name,
                          headers := jsonb_build_object('Content-Type', 'application/json', 'X-Zella-Secret', v_secret),
                          body := '{}'::jsonb, timeout_milliseconds := 5000);
    update public.n8n_dispatch_state set last_triggered_at = now(), last_count = n, consecutive_same = v_same, triggers_total = triggers_total + 1,
           last_request_id = v_req,
           pending_request_ids = (pending_request_ids || v_req)[greatest(1, cardinality(pending_request_ids) - 18):]
     where workflow = w.name;
    v_res := v_res || jsonb_build_object(w.name, n);
  end loop;
  return v_res;
end $function$;

commit;
