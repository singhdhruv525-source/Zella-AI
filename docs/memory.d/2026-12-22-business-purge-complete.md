# Deleting a business removes all of its data (22 Dec 2026)

- **Fault (confirmed on a copy of production):** a deleted business left its leads and 11 other kinds of rows behind, its saved
  sign ins in the vault, and its copies at the voice provider when it was purged as a canceled business; and a location's,
  self sign-up's or billing rows made the whole daily job fail. Production had deleted nothing: the switch is off.
- **Fix:** `sql/zella_business_purge_complete.sql`, built, **not applied**; `owner-provision-business` (draft logo, words), not
  deployed. What goes, stays or stops a purge is one list, `zella_business_purge_rules()`, with a reason each.
- **Guard:** `tests/business_purge_complete/run.sh` writes a row in every table the catalog shows can hold a business's data and looks for what is left. A
  new business table must be linked (on delete cascade) or listed; any other new table goes in `platform_tables.txt`.
- **Pending branches (checked together, 22 Dec 2026):** `number_order_attempts` is listed and follows its number order;
  `quarantined_events` is kept (masked, swept after 90 days by its own file); `outbound_call_attempts` goes with the business
  and its calls are queued for deletion at the voice provider; `admin_alert_email_sends` names no business
  (`platform_tables.txt`, marked "not before" its file). A listed table that doesn't exist yet is passed over, so either
  file may be applied first.
- **Copies at n8n, Resend, Telnyx and Stripe** aren't deleted: `docs/admin/PROVIDER_COPIES_AFTER_DELETION.md`.
- **Account emails (23 Dec 2026):** `billing_email_intents` holds every account email, not only billing, so one "new admin" email
  stopped a purge for good. **Decided (D-364, owner, 23 Dec 2026):** the emails that are not about money go with the business;
  those about money still stop it. The list is `zella_business_purge_email_codes()`. About money: every billing notice (A to I), P2 (it
  holds the extra location's monthly price), M1 (retired; the amount due) and U1 to U4 (use of the plan's paid period). A new
  code must be placed there: the test fails, and a purge refuses (`EMAIL_CODE_UNCLASSIFIED`), until it is. An email the
  provider has at that moment makes the purge wait for the next run (`EMAIL_BEING_SENT`); one still queued is never sent.
- **Every other queue (23 Dec 2026):** texts, customer emails, calls, Messenger, Instagram and WhatsApp replies, review replies, calendar
  entries, a receptionist or texting profile being saved, an email domain being removed and a number being bought could each be deleted
  while a worker had it at the provider, and still go out. The purge now waits for them (`WORK_IN_PROGRESS`, `NUMBER_BEING_BOUGHT`;
  `zella_business_purge_sending()`). What is deleted is the same. A staff alert's email and text, a reminder and an AI reply only
  claimed need no wait: the worker's next step needs the business. A new queue must be placed, or the test fails.
- **Three more gaps closed (23 Dec 2026):** an order for a phone number approved earlier could still be placed after its business was deleted:
  refused now while the business is being deleted or closed, and cancelled (kept as a record) with it. An email domain still to be removed
  was lost with the business: the purge waits, at most a week, then an alert hands it to a person. A receptionist whose saving at the voice
  provider never got an answer could stay there unnoticed: an alert with our reference tells a person what to look for. The same
  for a call Vapi never answered about (`sql/zella_send_unknown.sql`). These alerts name no
  business, so they outlive it; nothing is deleted at a provider by itself.
- **Owner decisions open:** how long billing records are kept after a deletion (until then a business with any can't be
  deleted: every paying one); phone number orders, with each try to buy, and offer history (kept without the business
  for now); proof of consent and
  opt-outs (deleted with the business today); a former member's own sign in account and profile (kept today).
- **Files:** nobody removes the files of an owner's own deletion request by itself: an alert now says so, and an approver
  finishes the run in Settings, Data and privacy. Export files wait for #700.
- **Lesson:** "delete the row, the links do the rest" holds only while every table has the link. Check it from the catalog.
