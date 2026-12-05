-- Zella Voice: erasing a customer erases everything about them (owner decision D-139, 5 Dec 2026; PRV-5).
--
-- PURPOSE: when a customer asks to be deleted, everything Zella Voice holds about them is erased (within the 30 days
-- PRV-5 allows; the erasure itself is immediate). zella_erase_customer cleared the customer's profile, messages, call
-- content and a few notes, but left staff notes, names, numbers, addresses, message metadata, AI and system copies in
-- the 47 tables listed below (pull request for D-135, #684).
-- WHAT:
--   1. New server internal function zella_erase_customer_records(business, customer): no grants, security invoker,
--      search_path pinned. It clears, only in that business, every free text, name, number, address and copied
--      message of the customer in: appointment_reminders, appointments, automation_runs, call_messages, calls,
--      conversations, crm_records, customer_charges, customer_consents, customer_pending_changes,
--      customer_relationships, customer_requests, data_rights_requests, duplicate_reviews, email_messages,
--      followup_tasks, knowledge_gaps, lead_submissions, message_drafts, meta_contacts, quotes, recurring_plans,
--      sms_messages, spam_incidents, waitlist_entries; and in their child rows: conversation_messages,
--      conversation_notes, meta_outbox, social_flows, call_insights, ai_answer_reports, ai_response_samples,
--      store_lookup_guards, callback_attempts, crm_record_events, crm_record_secrets (deleted), crm_record_files,
--      record_approvals, record_milestones, record_inspections, record_exceptions, record_credits, job_dispatch,
--      recurring_visits, customer_charge_payments, spam_incident_events, email_events. The column by column list is
--      the function itself. Text becomes null, or '[removed]' where the column needs a value; jsonb its empty default;
--      unique identifiers (meta_contacts.external_id, knowledge_gaps.question_key, spam_incidents.sender and
--      dedupe_key) become 'erased:<row id>'.
--   2. Kept (D-139): keys, links, statuses and times; contact_consents untouched (the opt-out record, NN-8); the
--      request record (data_rights_requests without requester_name, requester_contact and note); money amounts,
--      currencies and invoice numbers (customer_charges, customer_charge_payments, record_approvals), with their
--      descriptions and notes removed; provider references (external_call_id, external_message_id, provider_ref) so
--      the provider copies can be found and deleted.
--   3. So nothing erased is sent later: pending message drafts become dismissed, pending contact changes rejected,
--      queued or failed Meta messages cancelled. The record's files become removed, so the existing clean up
--      (zella_record_file_cleanup) deletes the stored objects.
--   4. zella_erase_customer calls it just before clearing the customer row, after its role, approval and legal hold
--      checks. Nothing else in zella_erase_customer changes.
-- NOT ERASED HERE (follow ups for the owner, listed in docs/admin/DEPLOY_ORDER.md): calls.metadata (billing and usage
-- triggers read it), provider copies (Vapi is queued already; Telnyx, the email provider, Meta, calendars), audit logs,
-- notifications, event payloads, other customers' rows that name this customer, backups.
-- VERSION GUARD (DB-3): zella_erase_customer must be one of PR #684's versions (sql/zella_erase_customer_lost_reason.sql),
-- found by md5, or this file's matching version; zella_erase_customer_records must be absent or this file's version
-- (b083380f8c395fb6af957e9adec28a81). Otherwise VERSION_MISMATCH and nothing changes:
--   #684 on production's version            10a0c8c72a742121f30d39cdeede5c35 -> 4c2171c8f9aeb3ed2d061b77330a9c4b
--   #684 with #215                          2970037ddd43de9697b76db73e8f5d44 -> d8df360673f0f71891abb644f8978822
--   #684 with #223                          580c04d202388b9e9f4e1b01f8e0730c -> b4583db643d9b12ffc44d8707043adcc
--   #684 with #215 and #223                 6448460379d947aa784efe481b965caa -> defe88289f27f44721f2f5ab531d6d70
-- ORDER: right after sql/zella_erase_customer_lost_reason.sql (PR #684).
-- SAFE TO RUN TWICE (DB-2): a second run finds both functions at this file's versions and changes nothing.
-- WHO CAN DO WHAT AFTER: unchanged. Business owners and admins erase a customer of their own business (with a second
-- person's approval where the business has two); managers, staff, viewers and other businesses are refused. Nobody can
-- call zella_erase_customer_records directly.
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
--         -- 4c2171c8f9aeb3ed2d061b77330a9c4b on production's version with #680 and #684
-- TESTS: tests/erase_customer_everything/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_everything_rollback.sql restores #684's version exactly and
-- drops the new function; run it before #684's rollback. Customers erased in between stay erased.
-- DEPLOY: database only, with the owner's approval (NN-4).
-- Rules: PRV-2, PRV-4, PRV-5, NN-8, TEN-1, TEN-3, TEN-7, SEC-5, SEC-7, DB-1 to DB-4, DB-7, DB-11, QA-3. Owner decision: D-139.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- both functions checked before anything changes
do $$
declare
  f regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  h regprocedure := to_regprocedure('public.zella_erase_customer_records(uuid,uuid)');
  v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef(f));
  if v not in ('10a0c8c72a742121f30d39cdeede5c35', '2970037ddd43de9697b76db73e8f5d44', '580c04d202388b9e9f4e1b01f8e0730c', '6448460379d947aa784efe481b965caa',
               '4c2171c8f9aeb3ed2d061b77330a9c4b', 'd8df360673f0f71891abb644f8978822', 'b4583db643d9b12ffc44d8707043adcc', 'defe88289f27f44721f2f5ab531d6d70') then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is not a version this file was written for (apply sql/zella_erase_customer_lost_reason.sql first)';
  end if;
  if h is not null and md5(pg_get_functiondef(h)) <> 'b083380f8c395fb6af957e9adec28a81' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) exists with another definition';
  end if;
end $$;

create or replace function public.zella_erase_customer_records(p_business_id uuid, p_customer_id uuid)
 returns void
 language plpgsql
 set search_path to ''
as $function$
-- D-139 (PRV-5): erases everything Zella Voice holds about one customer, across the customer's own rows and their
-- child rows, in one business. Called only by zella_erase_customer, after its role, approval and legal hold checks; no
-- grants. Keeps keys, links, statuses, times and amounts; keeps contact_consents (NN-8) and the request record
-- (data_rights_requests without the requester's name, contact or note). Every statement is limited to p_business_id.
declare
  v_calls uuid[]; v_ext text[]; v_convs uuid[]; v_appts uuid[]; v_records uuid[]; v_callbacks uuid[]; v_charges uuid[];
  v_spam uuid[]; v_emails uuid[]; v_plans uuid[];
begin
  if not exists (select 1 from public.customers where id = p_customer_id and business_id = p_business_id) then
    raise exception 'NOT_FOUND';
  end if;
  select coalesce(array_agg(id), '{}'), coalesce(array_agg(external_call_id) filter (where external_call_id is not null), '{}')
    into v_calls, v_ext from public.calls where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_convs from public.conversations where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_appts from public.appointments where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_records from public.crm_records where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_callbacks from public.callbacks where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_charges from public.customer_charges where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_spam from public.spam_incidents where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_emails from public.email_messages where customer_id = p_customer_id and business_id = p_business_id;
  select coalesce(array_agg(id), '{}') into v_plans from public.recurring_plans where customer_id = p_customer_id and business_id = p_business_id;

  -- the customer's own rows
  update public.appointment_reminders set reason = null, error = null where customer_id = p_customer_id and business_id = p_business_id;
  update public.appointments set title = '[removed]', location = null, meeting_url = null, internal_notes = null, cancel_reason = null,
         conflict_note = null, attendance_note = null, metadata = '{}'::jsonb
   where id = any (v_appts) and business_id = p_business_id;
  update public.automation_runs set trigger_data = '{}'::jsonb, execution_log = '[]'::jsonb, error_message = null
   where customer_id = p_customer_id and business_id = p_business_id;
  update public.call_messages set caller_name = null, caller_phone = null, message = '[removed]' where customer_id = p_customer_id and business_id = p_business_id;
  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null where id = any (v_calls) and business_id = p_business_id;
  update public.conversations set subject = null where id = any (v_convs) and business_id = p_business_id;
  update public.crm_records set title = '[removed]', data = '{}'::jsonb, unique_key = null where id = any (v_records) and business_id = p_business_id;
  update public.customer_charges set description = null where id = any (v_charges) and business_id = p_business_id;
  update public.customer_consents set evidence = null, revoke_reason = null
   where business_id = p_business_id and (customer_id = p_customer_id or record_id = any (v_records));
  update public.customer_pending_changes set new_value = '[removed]',
         status = case when status = 'pending' then 'rejected' else status end,
         decided_at = case when status = 'pending' then now() else decided_at end
   where customer_id = p_customer_id and business_id = p_business_id;
  update public.customer_relationships set note = null, revoke_reason = null
   where business_id = p_business_id and (customer_id = p_customer_id or record_id = any (v_records));
  update public.customer_requests set summary = '[removed]', resolution_note = case when resolution_note is null then null else '[removed]' end
   where customer_id = p_customer_id and business_id = p_business_id;
  update public.data_rights_requests set requester_name = null, requester_contact = null, note = null
   where customer_id = p_customer_id and business_id = p_business_id;
  update public.duplicate_reviews set incoming = '{}'::jsonb where customer_id = p_customer_id and business_id = p_business_id;
  update public.email_messages set from_email = null, to_email = null, cc = null, bcc = null, metadata = '{}'::jsonb
   where id = any (v_emails) and business_id = p_business_id;
  update public.followup_tasks set outcome_notes = null, vars = '{}'::jsonb where customer_id = p_customer_id and business_id = p_business_id;
  update public.knowledge_gaps set question = '[removed]', question_key = 'erased:' || id::text, suggested_title = null, suggested_answer = null
   where customer_id = p_customer_id and business_id = p_business_id;
  update public.lead_submissions set source = '{}'::jsonb, summary = null where customer_id = p_customer_id and business_id = p_business_id;
  update public.message_drafts set body = '[removed]', reason = null, status = case when status = 'pending' then 'dismissed' else status end
   where customer_id = p_customer_id and business_id = p_business_id;
  update public.meta_contacts set display_name = null, external_id = 'erased:' || id::text where customer_id = p_customer_id and business_id = p_business_id;
  update public.quotes set title = '[removed]' where customer_id = p_customer_id and business_id = p_business_id;
  update public.recurring_plans set title = '[removed]', notes = null where id = any (v_plans) and business_id = p_business_id;
  update public.sms_messages set from_number = null, to_number = null, metadata = '{}'::jsonb where customer_id = p_customer_id and business_id = p_business_id;
  update public.spam_incidents set sender = 'erased:' || id::text, sender_display = null, dedupe_key = 'erased:' || id::text, workflow_result = '{}'::jsonb
   where id = any (v_spam) and business_id = p_business_id;
  update public.waitlist_entries set title = null, notes = null, preferences = null where customer_id = p_customer_id and business_id = p_business_id;

  -- child rows of those
  update public.conversation_messages set content = null, metadata = '{}'::jsonb where conversation_id = any (v_convs) and business_id = p_business_id;
  update public.conversation_notes set body = '[removed]' where conversation_id = any (v_convs) and business_id = p_business_id;
  update public.meta_outbox set recipient = '[removed]', text_body = '[removed]',
         status = case when status in ('queued', 'failed') then 'cancelled' else status end
   where conversation_id = any (v_convs) and business_id = p_business_id;
  update public.social_flows set answers = '{}'::jsonb, offered = '[]'::jsonb where conversation_id = any (v_convs) and business_id = p_business_id;
  update public.call_insights set intent = null, summary = null, details = '{}'::jsonb, unresolved = '[]'::jsonb
   where call_id = any (v_calls) and business_id = p_business_id;
  update public.ai_answer_reports set what_was_wrong = '[removed]', correct_answer = null where call_id = any (v_calls) and business_id = p_business_id;
  update public.ai_response_samples set note = null where call_id = any (v_calls) and business_id = p_business_id;
  update public.store_lookup_guards set caller_number = null where provider_call_id = any (v_ext) and business_id = p_business_id;
  update public.callback_attempts set notes = null where callback_id = any (v_callbacks) and business_id = p_business_id;
  update public.crm_record_events set detail = null where record_id = any (v_records) and business_id = p_business_id;
  delete from public.crm_record_secrets where record_id = any (v_records) and business_id = p_business_id;
  -- files: removed here; the existing clean up (zella_record_file_cleanup) then deletes the stored objects
  update public.crm_record_files set file_name = '[removed]', caption = null,
         status = 'removed', removed_at = coalesce(removed_at, now()), removed_by = coalesce(removed_by, auth.uid())
   where record_id = any (v_records) and business_id = p_business_id;
  update public.record_approvals set title = '[removed]', note = null where record_id = any (v_records) and business_id = p_business_id;
  update public.record_milestones set title = '[removed]', note = null where record_id = any (v_records) and business_id = p_business_id;
  update public.record_inspections set title = '[removed]', items = (select jsonb_agg(e.i - 'note' order by e.n) from jsonb_array_elements(items) with ordinality e(i, n))
   where record_id = any (v_records) and business_id = p_business_id;
  update public.record_exceptions set detail = null, resolution = null where record_id = any (v_records) and business_id = p_business_id;
  update public.record_credits set note = null where record_id = any (v_records) and business_id = p_business_id;
  update public.job_dispatch set note = null where appointment_id = any (v_appts) and business_id = p_business_id;
  update public.recurring_visits set reason = null where plan_id = any (v_plans) and business_id = p_business_id;
  update public.customer_charge_payments set note = null where charge_id = any (v_charges) and business_id = p_business_id;
  update public.spam_incident_events set note = null, detail = '{}'::jsonb where incident_id = any (v_spam) and business_id = p_business_id;
  update public.email_events set to_email = null, detail = '{}'::jsonb where email_message_id = any (v_emails) and business_id = p_business_id;
end
$function$;

revoke all on function public.zella_erase_customer_records(uuid, uuid) from public, anon, authenticated, service_role;

do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  old_text constant text := $o$  update public.customers set first_name = 'Deleted',$o$;
  new_text constant text := $n$  -- zella_erase_customer_everything (D-139): everything else about the customer, in every table
  perform public.zella_erase_customer_records(p_business_id, p_customer_id);
  update public.customers set first_name = 'Deleted',$n$;
  known constant jsonb := jsonb_build_object(
    '10a0c8c72a742121f30d39cdeede5c35', '4c2171c8f9aeb3ed2d061b77330a9c4b',
    '2970037ddd43de9697b76db73e8f5d44', 'd8df360673f0f71891abb644f8978822',
    '580c04d202388b9e9f4e1b01f8e0730c', 'b4583db643d9b12ffc44d8707043adcc',
    '6448460379d947aa784efe481b965caa', 'defe88289f27f44721f2f5ab531d6d70');
  d text := pg_get_functiondef(f); v text := md5(d);
begin
  if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> 'b083380f8c395fb6af957e9adec28a81' then
    raise exception 'VERSION_MISMATCH: unexpected zella_erase_customer_records definition';
  end if;
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the customers update was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_erase_customer definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored definition differs after the change'; end if;
end $$;
commit;
