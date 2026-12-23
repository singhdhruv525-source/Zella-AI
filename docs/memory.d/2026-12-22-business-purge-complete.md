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
- **Owner decisions open:** how long billing records are kept after a deletion (until then a business with any can't be
  deleted: every paying one); phone number orders, with each try to buy, and offer history (kept without the business
  for now); proof of consent and
  opt-outs (deleted with the business today); a former member's own sign in account and profile (kept today).
- **Files:** nobody removes the files of an owner's own deletion request by itself: an alert now says so, and an approver
  finishes the run in Settings, Data and privacy. Export files wait for #700.
- **Lesson:** "delete the row, the links do the rest" holds only while every table has the link. Check it from the catalog.
