## Customer erasure completes (qualification answers; branch `claude/fix-erase-customer-qualification`, 5 Dec 2026)

Built, not applied. On production `zella_erase_customer` sets `customers.qualification` (NOT NULL) to null, so every
customer erasure, and every erasure request, fails with a not-null violation and changes nothing (PRV-5).
`sql/zella_erase_customer_qualification.sql` sets the column's default `'{}'` instead. The owner approves applying it
(`NN-4`), with a backup of the function's definition before and its md5 after (the header names it).

1. Before applying, two read only checks on production, each needing the owner's approval. **Waiting for the owner;
   not done yet (5 Dec 2026).**
   - The nullability of `customers.qualification`: `select is_nullable from information_schema.columns where
     table_schema = 'public' and table_name = 'customers' and column_name = 'qualification'` (`NO` expected).
   - Erasure requests that failed and still wait: `select count(*), min(created_at) from public.data_rights_requests
     where kind = 'erase' and status = 'open'`. A failed erasure rolls back, so it stays `open`; the owner retries
     them once the file is applied.
2. If `sql/zella_erase_customer_resolution_note.sql` (#215), `sql/zella_erased_notes_cleanup.sql` (#231) or
   `sql/zella_customer_erasure_hold.sql` (#223) ship in the same deploy, apply them first, in the order of the section
   above. Their guards accept only the versions without this fix and refuse (`VERSION_MISMATCH`, nothing changes) after it.
3. `sql/zella_erase_customer_qualification.sql`, at read committed. It accepts production's version and each of
   those versions.
4. `sql/zella_erase_customer_lost_reason.sql` (owner decision D-135), right after step 3, at read committed: erasure
   also clears `customers.lost_reason`, and `zella_set_lead_stage` refuses an erased customer (`CUSTOMER_ERASED`). It
   accepts only step 3's versions and refuses (`VERSION_MISMATCH`) before it.
5. `sql/zella_erase_customer_everything.sql` (owner decision D-139), right after step 4, at read committed: erasure
   clears everything about the customer in 47 tables (`zella_erase_customer_records`). Keeps the consent and opt-out
   records (`contact_consents`, opt-ins included), the request record and money amounts. It accepts only step 4's
   versions, or those versions after #728 (`sql/zella_merge_keeps_opt_out.sql`), and refuses (`VERSION_MISMATCH`)
   before it. With #728: apply #728 first (it accepts step 4's versions today); the two files' edits of
   `zella_erase_customer` and `zella_receive_inbound_email` commute, and #728's merge lock stays before this file's
   customer row lock. If #728 is applied after this file instead, #728 must also accept these versions (old -> what
   #728's own edits make of them): `zella_erase_customer` `739c8cb28ece4783e2048bf53dc67b2b` ->
   `9dac5579d80c192714ec0284a8985207`, `68810614a965fd3270d863e66170431f` -> `40f24df75c483ade4edc19b9d1e17b71`,
   `93b5948fd34fcdf9bb288c5038f629a3` -> `dbbba4c11318d0391333a0b27d52ba75`, `972a3f6cad165091985dcca399d6e217` ->
   `12710692940f06df240ac99b6936c802`; `zella_receive_inbound_email` `d973c3497143a789fb12f26b3c9de270` ->
   `e57768c05626257a21cc961a2cf7db2b`, `d9ab498e48124d06b0f899c1959e1459` -> `a9e56fe215d8ddda76723dc4382a93c6`
   (and step 6's versions, listed there).
   It also changes `zella_fulfil_data_rights_request` so a fulfilled erasure keeps no note (production's version
   `ba75daee` only). In the deploy order (`docs/admin/deploy-order.d/`) it is the last line, after `zella_payment_stop_writes`, whose
   trigger lets an erasure through while a business is stopped for payment (it allows writes made inside
   `zella_erase_customer`).
   Late details are refused (D-232): the mark is the erasure's own `customer_erased` audit record (server-only); a new
   message or Meta reply on their conversation, or a row on one of 22 tables that links them, is refused
   (`CUSTOMER_ERASED`); a Meta reply claimed for sending is cancelled; an inbound email replying to their thread starts a
   new conversation. The customer row is locked before the erasure's first write. Its triggers wait at most 2 seconds
   for their tables (`lock_timeout`): on a timeout nothing changed, run it again. Verify:
   `select md5(pg_get_functiondef('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)'::regprocedure));`
   is `80c578ebe51f115fe37042140eaf88fc`.
5a. Then, with the owner's approval, deploy the Meta Sender workflow (`n8n/workflows/zella-meta-sender.json`): its
   "Get token" step calls `zella_meta_send_token` with the reply's id, so an erased customer's reply gets no token and
   is never sent. Until it is deployed, a reply claimed just before an erasure can still be sent (its report then
   cancels it).

Not erased by step 5 (follow-ups for the owner):

- Stored files: the customer's record files are marked removed, and the existing clean up (`zella_record_file_cleanup`, the record-files bucket) deletes the objects when it runs. Copies of the customer inside earlier business exports (`business_export_rows` and the `business-exports` bucket) are not touched.
- Provider copies: Vapi call recordings and transcripts are queued in `provider_deletions` (sent only while `vapi_deletion_live` is on). Not covered: Telnyx (text messages, call records), the email provider (sent emails and their events), Meta (Messenger, Instagram and WhatsApp threads), Google and Microsoft calendar events (the title change is queued for calendar sync; nothing else there is cleared), n8n run data, and database backups (they expire on rotation, PRV-5).
- Not cleared in this change: `calls.metadata`. The billing and usage triggers on `calls` read it (`zella_billing_call_trg`, `zella_calls_usage_trg`, `zella_call_integrity_trg`), so clearing it could charge a call again or mark it missed. It needs a list of keys that are safe to remove.
- Not linked to the customer row by a key, so not cleared: `audit_logs.old_data` and `new_data`, `notifications` and `staff_notifications` text, `automation_events`, `meta_events` and `workflow_executions` payloads, `usage_processing_issues.detail`, and `reviews` (public reviews).
- Other customers' rows that point to this customer: `customer_relationships.related_customer_id`, `customer_consents.given_by_customer_id`, `record_approvals.approver_customer_id`, and appointments of another customer on this customer's record. They are left as they are.
- Kept on purpose, owner to confirm: `contact_consents` untouched, opt-in records as well as opt-outs, with their number, email and `evidence` (NN-8; whether the opt-in records need keeping after an erasure is for counsel), and `spam_list_entries` (a blocked number stays blocked).
- Left open (D-232): a Meta token handed out just before an erasure began can still be used for that one send moments after it commits (the send is outside the database).
- Left open (lock order, third review): `zella_receive_inbound_email` can deadlock with an erasure when an email replies to an old thread of a customer who is being erased: it takes the thread's conversation (share) and then, linking the sender it matched, needs the customer, while the erasure holds the customer and waits for that conversation. PostgreSQL ends one of the two and nothing half done is kept (the provider retries the webhook). The fix later: `zella_receive_inbound_email` takes the matched customer's key share first (`zella_customer_erased`), before any conversation, as the voice-path writers now do (#690).
- Question for counsel: whether a law needs the requester's name and contact kept on `data_rights_requests`. They are cleared now (D-139).

Rollback: first put the Meta Sender workflow back (its "Get token" step on `zella_meta_token`), then
`sql/rollback/zella_erase_customer_everything_rollback.sql` (it restores step 4's version and production's
`zella_fulfil_data_rights_request` and `zella_meta_record_send` and the `zella_receive_inbound_email` it found, and
drops `zella_erase_customer_records` and the D-232 guards). It refuses (`ROLLBACK_BLOCKED`, naming the count, nothing
changed) while any erased customer exists (a `customer_erased` audit record): only step 5's guards keep their late
details out, so roll forward instead. It locks `customers` in exclusive mode for its short transaction (at most 2
seconds' wait): foreign key checks of writers that link a customer wait meanwhile, so run it at a quiet time.
The count includes customers erased before step 5 (production's erasure writes the same record), so the rollback may be
unavailable from the day step 5 is applied. Before deploying, check it read-only:
`select count(distinct entity_id) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased';`
More than 0 means the rollbacks of steps 5, 6 and 9 are refused from the start: deploy only if rolling forward is
acceptable. Then `sql/rollback/zella_erase_customer_lost_reason_rollback.sql` (it restores step 3's
version and production's `zella_set_lead_stage`), then
`sql/rollback/zella_erase_customer_qualification_rollback.sql`, before any rollback of #223, #215 or
`sql/zella_privacy_retention.sql`. It restores the function exactly, so erasures fail again; customers erased in
between stay erased.
