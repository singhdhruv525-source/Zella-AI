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
--   2. Kept (D-139): keys, links, statuses and times; contact_consents untouched (the consent and opt-out records,
--      opt-ins included, with their number, email and evidence, NN-8; their retention basis is for counsel and the owner
--      to confirm, listed in docs/admin/DEPLOY_ORDER.md); the
--      request record (data_rights_requests without requester_name, requester_contact and note); money amounts,
--      currencies and invoice numbers (customer_charges, customer_charge_payments, record_approvals), with their
--      descriptions and notes removed; provider references (external_call_id, external_message_id, provider_ref) so
--      the provider copies can be found and deleted.
--   3. So nothing erased is sent later: pending message drafts become dismissed, pending contact changes rejected,
--      queued or failed Meta messages cancelled. The record's files become removed, so the existing clean up
--      (zella_record_file_cleanup) deletes the stored objects.
--   4. zella_erase_customer calls it just before clearing the customer row, after its role, approval and legal hold
--      checks. Nothing else in zella_erase_customer changes.
--   5. zella_erase_customer locks the customer row (FOR UPDATE) right after its role, approval and legal hold checks,
--      before its first write (found by review: it used to clear messages, calls, callbacks, appointments, tasks and
--      requests before the lock). So every row that named the customer before is committed and erased too, and a row
--      that names the customer while the erasure runs (an appointment booked, a call, message or task linked) waits for
--      it and is then refused: see 8. Lock order: the customer, then their rows. A writer that locks one of the
--      customer's rows first and the customer later can deadlock with an erasure (PostgreSQL then ends one of the two;
--      nothing half done is kept). The voice-path writers that do this take the customer first
--      (sql/zella_erase_customer_call_metadata.sql); any other such writer is a follow-up, never a data leak.
--   6. Also cleared (found by review): calls.failure_reason becomes '[removed]' (the text can hold what the caller said;
--      the marker keeps failed-call counts true), a callback outcome that is not one of the codes the database writes
--      (a fixed list in the function) becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
--      zella_update_callback a staff note), callback_attempts.error becomes null, customer_consents.scope (free text
--      from zella_record_consent) and meta_outbox.last_error (the provider's error text) become null.
--   7. zella_fulfil_data_rights_request no longer writes p_note back on a fulfilled erasure: for kind 'erase' the
--      request's note stays null, so the record kept is minimal (D-139). Export requests keep their note as before.
--   8. Late details for an erased customer are refused (owner decision D-232; CodeAnt on #686). The mark is the
--      erasure's own 'customer_erased' audit record (zella_erase_customer writes it; audit_logs is read-only to members,
--      so no member can set or clear it; the marker zella_set_lead_stage already reads). It used to be customers.metadata
--      {"erased": true}, which any active non-viewer member can change (found by review: a staff member cleared it, and
--      a late message and the rollback then went through), so the customer's metadata is now left empty, as #684 left
--      it. zella_erase_customer also cancels a Meta reply a worker has already claimed (status 'sending' -> 'cancelled',
--      last_error 'erased'). New server internals (no grants):
--      - zella_customer_erased(customer) takes the customer row FOR KEY SHARE, so it waits for an erasure under way
--        (which holds it FOR UPDATE), then looks for the audit record;
--      - zella_conversation_erased(conversation) share locks the conversation and says whether its customer has the
--        record; the erasure updates that conversation in the same transaction, so a caller that comes during an
--        erasure waits for it and then sees the record.
--      Two triggers refuse with CUSTOMER_ERASED, whoever writes (the app, a workflow, a function):
--      - zella_erased_customer_guard: a new message (conversation_messages) or Meta reply (meta_outbox) on an erased
--        customer's conversation;
--      - zella_erased_customer_link_guard (before insert, or an update of customer_id): a row that links an erased
--        customer, after waiting for an erasure under way (found by review: an appointment booked during an erasure was
--        kept after it). On appointments, call_messages, callbacks, calls, conversations, crm_records, crm_tasks,
--        customer_charges, customer_consents, customer_pending_changes, customer_relationships, customer_requests,
--        duplicate_reviews, email_messages, followup_tasks, message_drafts, meta_contacts, quotes, recurring_plans,
--        sms_messages, spam_incidents and waitlist_entries. Not on contact_consents or email_unsubscribe_tokens (an
--        opt-out is always recorded, NN-8) or data_rights_requests (the request record is kept, D-139). A row already
--        linked keeps its link (an update that leaves customer_id as it is passes).
--      The link guard returns at once for a customer of another business: the tenant checks (zz_tenant_links) answer
--      that exactly as for a live customer, so another business never learns whether a customer was erased.
--      Its triggers are made with the voice path's tables (call_messages, callbacks, calls) last, and the rollback drops
--      them last too: each trigger keeps its table lock until the commit, so those tables are held only at the end.
--      An inbound email that replies to an erased customer's conversation (zella_receive_inbound_email's In-Reply-To
--      lookup) starts a new conversation, as a stranger's email does, instead of being refused whole (found by review:
--      the webhook failed). One exact text change.
--   9. The Meta Sender (n8n/workflows/zella-meta-sender.json) gets its token from the new zella_meta_send_token(reply)
--      (server only) instead of zella_meta_token(page): the token only while the reply is still 'sending' and its
--      customer is not marked; for a marked customer it cancels the reply ('erased') and gives none, so nothing is sent.
--      zella_meta_record_send (production's fdc05765913a274029e84f0498b9aa21 -> 80c578ebe51f115fe37042140eaf88fc, one
--      exact text change) reads the reply's conversation under its lock first, then the reply under its row lock (the
--      erasure's order, so the two never deadlock): an erased customer's reply is never queued again and keeps no
--      provider text (a reply the provider took keeps only its id, so the copy can be found); a reply no longer
--      'sending' takes no late report. Left open: a token handed out just before the erasure began can still be used
--      for that one send moments after the erasure commits (the send itself is outside the database); the reply's row
--      is erased as usual, and its report then records only the provider's id.
-- NOT ERASED HERE (follow ups for the owner, listed in docs/admin/DEPLOY_ORDER.md): calls.metadata (billing and usage
-- triggers read it), provider copies (Vapi is queued already; Telnyx, the email provider, Meta, calendars), audit logs,
-- notifications, event payloads, other customers' rows that name this customer, backups.
-- VERSION GUARD (DB-3): zella_erase_customer must be one of PR #684's versions (sql/zella_erase_customer_lost_reason.sql),
-- or one of those after #728 (sql/zella_merge_keeps_opt_out.sql), found by md5, or this file's matching version;
-- zella_erase_customer_records must be absent or this file's version (c63e4a461987dc90c41edd5f0e09f75f);
-- zella_fulfil_data_rights_request must be production's version (ba75daeee40c586aa63d36f6a0ed57a6 ->
-- 1c641c8d8181871e4cbf6755f1c378c0) or this file's; zella_meta_record_send production's
-- (fdc05765913a274029e84f0498b9aa21 -> 80c578ebe51f115fe37042140eaf88fc) or this file's; zella_receive_inbound_email
-- one of the four below or this file's; zella_conversation_erased (f5d1c21b3e06066ed30955662f81940b), zella_customer_erased
-- (a26330aad53481e351ded44dd99ff0fb), zella_erased_customer_guard (1b73e0f517fa38103f6b362087017413), zella_erased_customer_link_guard
-- (7785935bceb1a106b93a402a9d4a4f26) and zella_meta_send_token (e3302a77e0cb66d5af86a45064a8c626) absent or this file's.
-- Otherwise VERSION_MISMATCH and nothing changes. zella_erase_customer:
--   #684 on production's version            10a0c8c72a742121f30d39cdeede5c35 -> 739c8cb28ece4783e2048bf53dc67b2b
--   #684 with #215                          2970037ddd43de9697b76db73e8f5d44 -> 68810614a965fd3270d863e66170431f
--   #684 with #223                          580c04d202388b9e9f4e1b01f8e0730c -> 93b5948fd34fcdf9bb288c5038f629a3
--   #684 with #215 and #223                 6448460379d947aa784efe481b965caa -> 972a3f6cad165091985dcca399d6e217
--   each of those after #728                200f4bc1b16c31dba0101a8eda00f6b0 -> 9dac5579d80c192714ec0284a8985207
--                                           518480900aeb90306250cd9e569e0ce4 -> 40f24df75c483ade4edc19b9d1e17b71
--                                           bcdbfecaa2d47d0e899a3b8f6335cdfa -> dbbba4c11318d0391333a0b27d52ba75
--                                           173b9f8328dd2509098020c691c4ba22 -> 12710692940f06df240ac99b6936c802
-- zella_receive_inbound_email:
--   production's                            1f3faa7e6a9fe868b8fd87c4cf22c880 -> d973c3497143a789fb12f26b3c9de270
--   after sql/zella_inbound_email_sender.sql 6a50df0218c690b415494d843fbacdcc -> d9ab498e48124d06b0f899c1959e1459
--   each of those after #728                acfa29914d10ac61f4bda3bfb8cd5f21 -> e57768c05626257a21cc961a2cf7db2b
--                                           dbadd571114e05e76bb6dcb08c351f0f -> a9e56fe215d8ddda76723dc4382a93c6
-- #728 AND THIS FILE: this file's edits and #728's commute (#728 then this file gives exactly the version this file then
-- #728 gives), and #728's customer-structure lock stays before this file's customer row lock in both orders (the merge
-- takes that lock, then customer rows), so an erasure never deadlocks with a merge. The order chosen is #728 first (it
-- accepts #684's versions today); if #728 goes after this file instead, it must also accept this file's versions above
-- (docs/admin/DEPLOY_ORDER.md lists them).
-- ORDER: right after sql/zella_erase_customer_lost_reason.sql (PR #684), and after #728 when #728 is applied.
-- SAFE TO RUN TWICE (DB-2): a second run finds the functions at this file's versions and changes nothing.
-- WHO CAN DO WHAT AFTER: unchanged. Business owners and admins erase a customer of their own business (with a second
-- person's approval where the business has two); managers, staff, viewers and other businesses are refused. Nobody can
-- call zella_erase_customer_records, zella_conversation_erased or zella_erased_customer_guard directly;
-- zella_meta_send_token is the server's only (service_role), as zella_meta_token is. Anyone who adds a message or a Meta
-- reply to an erased customer's conversation, or links a row to an erased customer, is refused (CUSTOMER_ERASED).
-- VERIFY: select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
--         -- 739c8cb28ece4783e2048bf53dc67b2b on production's version with #680 and #684
--         select md5(pg_get_functiondef('public.zella_fulfil_data_rights_request(uuid,text)'::regprocedure));
--         -- 1c641c8d8181871e4cbf6755f1c378c0
-- TESTS: tests/erase_customer_everything/run.sh (with late.sql, race.sh, meta_race.sh, rollback_race.sh), claim_test.sh (isolated local
-- test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_everything_rollback.sql restores #684's version (or #728's),
-- production's zella_fulfil_data_rights_request and zella_meta_record_send and the zella_receive_inbound_email it found
-- exactly, and drops the new functions and the triggers; run it before #684's rollback. It refuses (ROLLBACK_BLOCKED,
-- naming the count) while any erased customer exists (a 'customer_erased' audit record): their late details are kept
-- out only by this file's guards (D-232). Roll forward instead.
-- DEPLOY (with the owner's approval, NN-4): this file first, then the Meta Sender workflow (its "Get token" step calls
-- zella_meta_send_token). Until the workflow is deployed, a reply claimed before an erasure is still refused by
-- zella_meta_record_send's report but not before its send. Undo in the reverse order. Every lock waits at most 2 seconds
-- (lock_timeout, AI-12): the triggers lock their tables, some of them on the call path.
-- Rules: PRV-2, PRV-4, PRV-5, NN-3, NN-8, TEN-1, TEN-3, TEN-7, SEC-5, SEC-7, AI-12, DB-1 to DB-4, DB-7, DB-11, QA-3.
-- Owner decisions: D-139, D-232.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- every lock from here waits at most 2 seconds (AI-12): CREATE TRIGGER locks its table, and a pending lock would hold
-- every later reader up behind it; on a timeout nothing changes, run it again
set local lock_timeout = '2s';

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
               '200f4bc1b16c31dba0101a8eda00f6b0', '518480900aeb90306250cd9e569e0ce4', 'bcdbfecaa2d47d0e899a3b8f6335cdfa', '173b9f8328dd2509098020c691c4ba22',
               '739c8cb28ece4783e2048bf53dc67b2b', '68810614a965fd3270d863e66170431f', '93b5948fd34fcdf9bb288c5038f629a3', '972a3f6cad165091985dcca399d6e217',
               '9dac5579d80c192714ec0284a8985207', '40f24df75c483ade4edc19b9d1e17b71', 'dbbba4c11318d0391333a0b27d52ba75', '12710692940f06df240ac99b6936c802') then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer(uuid,uuid) is not a version this file was written for (apply sql/zella_erase_customer_lost_reason.sql first)';
  end if;
  if h is not null and md5(pg_get_functiondef(h)) <> 'c63e4a461987dc90c41edd5f0e09f75f' then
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
  -- the customer row is locked first: a new row that names this customer (an appointment booked, a call or message
  -- linked) takes a key share lock on it through its foreign key, so it waits until the erasure commits, and every
  -- row committed before is seen by the reads below (read committed)
  perform 1 from public.customers where id = p_customer_id and business_id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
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
  -- failure_reason keeps a marker, not the text: failed-call counts read "failure_reason is not null"
  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');
  update public.conversations set subject = null where id = any (v_convs) and business_id = p_business_id;
  update public.crm_records set title = '[removed]', data = '{}'::jsonb, unique_key = null where id = any (v_records) and business_id = p_business_id;
  update public.customer_charges set description = null where id = any (v_charges) and business_id = p_business_id;
  update public.customer_consents set evidence = null, revoke_reason = null, scope = null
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
  update public.meta_outbox set recipient = '[removed]', text_body = '[removed]', last_error = null,
         status = case when status in ('queued', 'failed') then 'cancelled' else status end
   where conversation_id = any (v_convs) and business_id = p_business_id;
  update public.social_flows set answers = '{}'::jsonb, offered = '[]'::jsonb where conversation_id = any (v_convs) and business_id = p_business_id;
  update public.call_insights set intent = null, summary = null, details = '{}'::jsonb, unresolved = '[]'::jsonb
   where call_id = any (v_calls) and business_id = p_business_id;
  update public.ai_answer_reports set what_was_wrong = '[removed]', correct_answer = null where call_id = any (v_calls) and business_id = p_business_id;
  update public.ai_response_samples set note = null where call_id = any (v_calls) and business_id = p_business_id;
  update public.store_lookup_guards set caller_number = null where provider_call_id = any (v_ext) and business_id = p_business_id;
  update public.callback_attempts set notes = null, error = null where callback_id = any (v_callbacks) and business_id = p_business_id;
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

-- zella_erase_customer: two exact text changes. The customer row is locked right after the approval check, before the
-- first write (5); then the records helper, the claimed Meta reply and the customer row (D-139, D-232). The customer's
-- metadata is cleared as before (the mark is the 'customer_erased' audit record the function already writes)
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  old_lock constant text := $o$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
$o$;
  new_lock constant text := $n$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
  -- zella_erase_customer_everything (D-139, D-232): the customer row is locked before the first write, so a row that
  -- names the customer while the erasure runs waits for it and is then refused (zella_erased_customer_link_guard)
  perform 1 from public.customers where id = p_customer_id and business_id = p_business_id for update;
$n$;
  old_text constant text := $o$  update public.customers set first_name = 'Deleted',$o$;
  new_text constant text := $n$  -- zella_erase_customer_everything (D-139): everything else about the customer, in every table
  perform public.zella_erase_customer_records(p_business_id, p_customer_id);
  -- a Meta reply a worker has already claimed (sending) is cancelled and marked: the worker's send is refused (D-232)
  update public.meta_outbox set status = 'cancelled', last_error = 'erased'
   where business_id = p_business_id and status = 'sending'
     and conversation_id in (select id from public.conversations where customer_id = p_customer_id and business_id = p_business_id);
  update public.customers set first_name = 'Deleted',$n$;
  -- #684's versions, then each of them after #728 -> this file's
  known constant jsonb := jsonb_build_object(
    '10a0c8c72a742121f30d39cdeede5c35', '739c8cb28ece4783e2048bf53dc67b2b',
    '2970037ddd43de9697b76db73e8f5d44', '68810614a965fd3270d863e66170431f',
    '580c04d202388b9e9f4e1b01f8e0730c', '93b5948fd34fcdf9bb288c5038f629a3',
    '6448460379d947aa784efe481b965caa', '972a3f6cad165091985dcca399d6e217',
    '200f4bc1b16c31dba0101a8eda00f6b0', '9dac5579d80c192714ec0284a8985207',
    '518480900aeb90306250cd9e569e0ce4', '40f24df75c483ade4edc19b9d1e17b71',
    'bcdbfecaa2d47d0e899a3b8f6335cdfa', 'dbbba4c11318d0391333a0b27d52ba75',
    '173b9f8328dd2509098020c691c4ba22', '12710692940f06df240ac99b6936c802');
  d text := pg_get_functiondef(f); v text := md5(d);
begin
  if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> 'c63e4a461987dc90c41edd5f0e09f75f' then
    raise exception 'VERSION_MISMATCH: unexpected zella_erase_customer_records definition';
  end if;
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if (length(d) - length(replace(d, old_lock, ''))) / length(old_lock) <> 1 then
    raise exception 'VERSION_MISMATCH: the approval check was not found exactly once';
  end if;
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the customers update was not found exactly once';
  end if;
  d := replace(replace(d, old_lock, new_lock), old_text, new_text);
  if md5(d) is distinct from known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_erase_customer definition (%)', md5(d); end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored definition differs after the change'; end if;
end $$;

-- zella_fulfil_data_rights_request: a fulfilled erasure keeps no free text. Its closing update wrote p_note back after
-- the erasure had cleared the request's note; for kind 'erase' the note is now left null (D-139). Export requests keep
-- their note as before.
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_fulfil_data_rights_request(uuid,text)');
  old_text constant text := $o$note = coalesce(left(p_note, 1000), note) where id = r.id;$o$;
  new_text constant text := $n$note = case when r.kind = 'erase' then null else coalesce(left(p_note, 1000), note) end where id = r.id;$n$;
  known constant jsonb := jsonb_build_object('ba75daeee40c586aa63d36f6a0ed57a6', '1c641c8d8181871e4cbf6755f1c378c0');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_fulfil_data_rights_request(uuid,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if not known ? v then
    raise exception 'VERSION_MISMATCH: public.zella_fulfil_data_rights_request(uuid,text) is not a version this file was written for';
  end if;
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the request note update was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_fulfil_data_rights_request definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored zella_fulfil_data_rights_request differs after the change'; end if;
end $$;

-- ---- late writers refuse an erased customer (D-232) -------------------------------------------------------------
-- the new functions: absent or exactly this file's versions; zella_meta_record_send and zella_receive_inbound_email one
-- of the versions this file was written for, or this file's
do $$
declare v text;
begin
  if to_regprocedure('public.zella_conversation_erased(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_conversation_erased(uuid)'))) <> 'f5d1c21b3e06066ed30955662f81940b' then
    raise exception 'VERSION_MISMATCH: public.zella_conversation_erased(uuid) exists with another definition';
  end if;
  if to_regprocedure('public.zella_customer_erased(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_erased(uuid)'))) <> 'a26330aad53481e351ded44dd99ff0fb' then
    raise exception 'VERSION_MISMATCH: public.zella_customer_erased(uuid) exists with another definition';
  end if;
  if to_regprocedure('public.zella_erased_customer_link_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_customer_link_guard()'))) <> '7785935bceb1a106b93a402a9d4a4f26' then
    raise exception 'VERSION_MISMATCH: public.zella_erased_customer_link_guard() exists with another definition';
  end if;
  if to_regprocedure('public.zella_receive_inbound_email(text,jsonb)') is null
     or md5(pg_get_functiondef('public.zella_receive_inbound_email(text,jsonb)'::regprocedure)) not in (
       '1f3faa7e6a9fe868b8fd87c4cf22c880', '6a50df0218c690b415494d843fbacdcc', 'acfa29914d10ac61f4bda3bfb8cd5f21', 'dbadd571114e05e76bb6dcb08c351f0f',
       'd973c3497143a789fb12f26b3c9de270', 'd9ab498e48124d06b0f899c1959e1459', 'e57768c05626257a21cc961a2cf7db2b', 'a9e56fe215d8ddda76723dc4382a93c6') then
    raise exception 'VERSION_MISMATCH: public.zella_receive_inbound_email(text,jsonb) is missing or not a version this file was written for';
  end if;
  if to_regprocedure('public.zella_erased_customer_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_customer_guard()'))) <> '1b73e0f517fa38103f6b362087017413' then
    raise exception 'VERSION_MISMATCH: public.zella_erased_customer_guard() exists with another definition';
  end if;
  if to_regprocedure('public.zella_meta_send_token(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_meta_send_token(uuid)'))) <> 'e3302a77e0cb66d5af86a45064a8c626' then
    raise exception 'VERSION_MISMATCH: public.zella_meta_send_token(uuid) exists with another definition';
  end if;
  if to_regprocedure('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)') is null then
    raise exception 'VERSION_MISMATCH: public.zella_meta_record_send is missing';
  end if;
  v := md5(pg_get_functiondef('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)'::regprocedure));
  if v not in ('fdc05765913a274029e84f0498b9aa21', '80c578ebe51f115fe37042140eaf88fc') then
    raise exception 'VERSION_MISMATCH: public.zella_meta_record_send is not a version this file was written for';
  end if;
end $$;

create or replace function public.zella_customer_erased(p_customer_id uuid)
 returns boolean
 language plpgsql
 set search_path to ''
as $function$
-- D-232: true when the customer was erased: zella_erase_customer's own 'customer_erased' audit record, which only the
-- server writes (members can't write audit_logs, so they can't set or clear it). The customer row is taken FOR KEY SHARE
-- first: an erasure under way holds it FOR UPDATE until it commits, so a caller that comes meanwhile waits for it and
-- then sees the record (read committed: the check is a statement of its own, after the wait). Server internal: no grants.
declare v_business uuid;
begin
  if p_customer_id is null then return false; end if;
  select business_id into v_business from public.customers where id = p_customer_id for key share;
  if not found then return false; end if;
  return exists (select 1 from public.audit_logs a where a.entity_type = 'customer' and a.entity_id = p_customer_id
                  and a.action = 'customer_erased' and a.business_id = v_business);
end
$function$;
revoke all on function public.zella_customer_erased(uuid) from public, anon, authenticated, service_role;

create or replace function public.zella_conversation_erased(p_conversation_id uuid)
 returns boolean
 language plpgsql
 set search_path to ''
as $function$
-- D-232: true when the conversation's customer was erased (the erasure's 'customer_erased' audit record, which only the
-- server writes). The conversation row is share locked first: the erasure updates it in the same transaction that
-- writes the record, so a caller that comes while an erasure runs waits for it and then sees the record (a statement of
-- its own, after the wait), and an erasure that comes after waits for the caller. The customer row is not locked here:
-- the erasure holds it before the conversation, so waiting for it while holding the conversation could deadlock.
-- Server internal: no grants.
declare v_customer uuid; v_business uuid;
begin
  if p_conversation_id is null then return false; end if;
  select customer_id, business_id into v_customer, v_business from public.conversations where id = p_conversation_id for share;
  if v_customer is null then return false; end if;
  return exists (select 1 from public.audit_logs a where a.entity_type = 'customer' and a.entity_id = v_customer
                  and a.action = 'customer_erased' and a.business_id = v_business);
end
$function$;
revoke all on function public.zella_conversation_erased(uuid) from public, anon, authenticated, service_role;

create or replace function public.zella_erased_customer_guard()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
-- D-232: nothing new is attached to an erased customer's conversation: a message (conversation_messages) or a Meta
-- reply (meta_outbox) for it is refused with CUSTOMER_ERASED, whoever writes it (the app, a workflow, a function).
begin
  if public.zella_conversation_erased(new.conversation_id) then raise exception 'CUSTOMER_ERASED'; end if;
  return new;
end
$function$;
revoke all on function public.zella_erased_customer_guard() from public, anon, authenticated, service_role;

create or replace function public.zella_erased_customer_link_guard()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
-- D-232: no row links an erased customer: a new row naming one, or a row moved to one, is refused with CUSTOMER_ERASED,
-- whoever writes it. zella_customer_erased waits for an erasure under way first (the customer row), so a row written
-- while the customer is being erased is refused once the erasure commits, never kept after it. A row already linked
-- keeps its link (an update that leaves customer_id as it is passes).
begin
  if new.customer_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.customer_id is not distinct from old.customer_id then return new; end if;
  -- another business's customer: answered by the tenant checks (zz_tenant_links), exactly as for a live customer, so
  -- whether another business's customer was erased is never told
  if not exists (select 1 from public.customers x where x.id = new.customer_id
                  and x.business_id = (to_jsonb(new) ->> 'business_id')::uuid) then return new; end if;
  if public.zella_customer_erased(new.customer_id) then raise exception 'CUSTOMER_ERASED'; end if;
  return new;
end
$function$;
revoke all on function public.zella_erased_customer_link_guard() from public, anon, authenticated, service_role;

-- zella_receive_inbound_email: a reply to an erased customer's conversation starts a new conversation instead of being
-- refused whole (one exact text change; #728's edits of this function commute with it)
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_receive_inbound_email(text,jsonb)');
  old_text constant text := $o$  v_conv := v_prev;
$o$;
  new_text constant text := $n$  -- zella_erase_customer_everything (D-232): a reply to an erased customer's conversation is never attached to it; it
  -- starts a new conversation, as a stranger's email does
  if v_prev is not null and public.zella_conversation_erased(v_prev) then v_prev := null; end if;
  v_conv := v_prev;
$n$;
  known constant jsonb := jsonb_build_object(
    '1f3faa7e6a9fe868b8fd87c4cf22c880', 'd973c3497143a789fb12f26b3c9de270',
    '6a50df0218c690b415494d843fbacdcc', 'd9ab498e48124d06b0f899c1959e1459',
    'acfa29914d10ac61f4bda3bfb8cd5f21', 'e57768c05626257a21cc961a2cf7db2b',
    'dbadd571114e05e76bb6dcb08c351f0f', 'a9e56fe215d8ddda76723dc4382a93c6');
  d text := pg_get_functiondef(f); v text := md5(d);
begin
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the conversation choice in zella_receive_inbound_email was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) is distinct from known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_receive_inbound_email definition (%)', md5(d); end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: the stored zella_receive_inbound_email differs after the change'; end if;
end $$;

create or replace function public.zella_meta_send_token(p_id uuid)
 returns text
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
-- The Meta Sender's step right before it sends one claimed reply (n8n/workflows/zella-meta-sender.json, "Get token"):
-- the page's token, only while the reply is still being sent and its customer was not erased (D-232). An erased
-- customer's reply is cancelled and marked here, so the send is refused; the worker's report then changes nothing.
-- The conversation is locked before the reply, the order the erasure takes them in.
declare v_conv uuid; o public.meta_outbox%rowtype;
begin
  select conversation_id into v_conv from public.meta_outbox where id = p_id;
  if not found then return null; end if;
  if public.zella_conversation_erased(v_conv) then
    update public.meta_outbox set status = 'cancelled', last_error = 'erased' where id = p_id and status <> 'sent';
    return null;
  end if;
  select * into o from public.meta_outbox where id = p_id for update;
  if o.status is distinct from 'sending' then return null; end if;
  return public.zella_meta_token(o.page_id);
end
$function$;
revoke all on function public.zella_meta_send_token(uuid) from public, anon, authenticated;
grant execute on function public.zella_meta_send_token(uuid) to service_role;

-- zella_meta_record_send: the worker's report is checked under the locks the erasure takes (conversation, then reply).
-- An erased customer's reply is never queued again and keeps no provider text; any reply no longer being sent takes no
-- late report (one exact text change of production's version)
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)');
  old_text constant text := $o$  select * into o from public.meta_outbox where id = p_id;
  if not found then return; end if;
$o$;
  new_text constant text := $n$  select * into o from public.meta_outbox where id = p_id;
  if not found then return; end if;
  -- zella_erase_customer_everything (D-232): the conversation first, under its lock, then the reply under its own
  if public.zella_conversation_erased(o.conversation_id) then
    update public.meta_outbox set status = case when p_ok then 'sent' else 'cancelled' end,
           external_id = case when p_ok then left(p_external_id, 200) else external_id end,
           last_error = case when p_ok then null else 'erased' end
     where id = p_id;
    return;
  end if;
  select * into o from public.meta_outbox where id = p_id for update;
  if o.status is distinct from 'sending' then return; end if;   -- a late or second report never queues a reply again
$n$;
  known constant jsonb := jsonb_build_object('fdc05765913a274029e84f0498b9aa21', '80c578ebe51f115fe37042140eaf88fc');
  d text := pg_get_functiondef(f); v text := md5(d);
begin
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already applied
  if (length(d) - length(replace(d, old_text, ''))) / length(old_text) <> 1 then
    raise exception 'VERSION_MISMATCH: the outbox read in zella_meta_record_send was not found exactly once';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) is distinct from known ->> v then raise exception 'VERSION_MISMATCH: unexpected patched zella_meta_record_send definition (%)', md5(d); end if;
  execute d;
end $$;

-- the guards: CREATE TRIGGER waits for writers of its table (at most 2 seconds, set above)
drop trigger if exists zella_erased_customer_guard on public.conversation_messages;
create trigger zella_erased_customer_guard before insert on public.conversation_messages
  for each row execute function public.zella_erased_customer_guard();
drop trigger if exists zella_erased_customer_guard on public.meta_outbox;
create trigger zella_erased_customer_guard before insert on public.meta_outbox
  for each row execute function public.zella_erased_customer_guard();
-- every table whose customer_id links a customer the erasure clears (see 8 in the header). The voice path's tables
-- (call_messages, callbacks, calls) come last: CREATE TRIGGER keeps its lock on a table until the commit, so taking
-- them last keeps calls and callbacks held only for the last moments of the file, not while the other tables wait
drop trigger if exists zella_erased_customer_link_guard on public.appointments;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.appointments
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.conversations;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.conversations
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.crm_records;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.crm_records
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.crm_tasks;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.crm_tasks
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.customer_charges;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.customer_charges
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.customer_consents;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.customer_consents
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.customer_pending_changes;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.customer_pending_changes
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.customer_relationships;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.customer_relationships
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.customer_requests;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.customer_requests
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.duplicate_reviews;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.duplicate_reviews
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.email_messages;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.email_messages
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.followup_tasks;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.followup_tasks
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.message_drafts;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.message_drafts
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.meta_contacts;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.meta_contacts
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.quotes;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.quotes
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.recurring_plans;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.recurring_plans
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.sms_messages;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.sms_messages
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.spam_incidents;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.spam_incidents
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.waitlist_entries;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.waitlist_entries
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.call_messages;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.call_messages
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.callbacks;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.callbacks
  for each row execute function public.zella_erased_customer_link_guard();
drop trigger if exists zella_erased_customer_link_guard on public.calls;
create trigger zella_erased_customer_link_guard before insert or update of customer_id on public.calls
  for each row execute function public.zella_erased_customer_link_guard();
commit;
