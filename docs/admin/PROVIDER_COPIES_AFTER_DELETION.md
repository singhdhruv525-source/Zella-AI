# Copies outside our database after a business is deleted (22 Dec 2026)

`sql/zella_business_purge_complete.sql` removes the business and its data from our database, except the rows its list keeps with a reason
(audit and security records) or leaves to the owner's decision. These four providers keep their own copies, and nothing here
is built to delete them. Periods are the provider's documentation as of 22 Dec 2026, not something we tested. The voice
provider isn't in this list: its copies are queued in `provider_deletions`.

| Provider | What stays there | For how long by default | What a deletion needs |
| --- | --- | --- | --- |
| **n8n** (run history) | The data a run worked on: names, numbers, message text. All 31 workflows in `n8n/workflows/` turn off saving of successful runs. Only 14 also turn off saving of failed runs, so a failed run of the other 17 is kept | n8n Cloud Starter, the plan in `docs/MEMORY.md`: 7 days and at most 2,500 runs (Pro: 30 days, 25,000) | Wait 7 days, or delete the failed runs one by one by their ID. n8n can't find runs by business. Turning off saving of failed runs in the 17 stops new copies |
| **Resend** (email) | Each email's address, subject and content, its events and logs; the business's sending domain if it has one | 30 days on Free, Pro and Scale; Enterprise is by agreement | Wait 30 days: no way to delete one sent email was found. The domain must be removed separately. Resend's support can turn off content storage for accounts that qualify (paid add-on) |
| **Telnyx** (texts and numbers) | Message records: both numbers, text, times, status, cost; the messaging profile; texting registration details | **Not confirmed.** A search summary of Telnyx's data handling page said message content 10 days, call records 90 days | A request to Telnyx's support. Redaction only hides the text and the last four digits when records are read; it doesn't delete, and support must turn it on first. The numbers are released first (the purge stops until then) |
| **Stripe** (billing) | Customer record, payments, invoices, events and logs | No period found | Today nothing: a business with any billing record isn't deleted (`BILLING_RECORDS_KEPT`, owner decision open). Otherwise: delete the customer, then run a redaction job (public preview, can't be undone). Payments qualify after 90 days, and a redacted payment can't be refunded and loses any dispute. **Invoices can't be redacted**, and Stripe may keep what the law requires |

## Not confirmed

- **n8n:** whether the live workflows have the same settings as the files. The one checked, the email sender (not published),
  does not: its settings on the instance don't turn off saving of either kind of run, though its file does. Nor whether any
  run was marked to be kept (those are never cleared).
- **Resend:** our plan; how long its list of bounced and complaining addresses is kept; received emails beyond the general
  30 days.
- **Telnyx:** both periods above (the page couldn't be opened from here); how long message records and registration details
  stay; whether redaction is on for us.
- **Stripe:** how long it keeps payments and invoices; whether the redaction preview is open to our account.

## Sources

- n8n: docs.n8n.io, Cloud data management and Configure workflow settings.
- Resend: resend.com/docs/knowledge-base/account-quotas-and-limits.
- Telnyx: developers.telnyx.com/docs/messaging/messages/message-redaction (read); telnyx.com/ai/data-handling.md (search
  summary only).
- Stripe: docs.stripe.com/privacy/deletion-requests and docs.stripe.com/privacy/redaction.
