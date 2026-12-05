## What this is

Live risk #2 in `docs/admin/ADMIN_GAPS.md`:
- every customer text went out from one shared platform number (`sms_from_number`), not each business's own (COM-11);
- a STOP sent to it couldn't be tied to one business (NN-8).

Owner decisions D1 and D8 (`docs/admin/OWNER_DECISIONS.md`). Stacked on `claude/admin-verification-desk`.

## Changes (four migrations, built, not applied, applied in order)

- **`zella_texting_registration.sql`:** texting registration (10DLC) per business: not started, submitted, approved or rejected, with dates.
  - Members read it under row security; admins read it too.
  - An audited admin update needs a reason.
  - It only records; no provider calls.
- **`zella_texting_sender.sql`:** `zella_prepare_sms` sends from the business's own active number, and only once its registration is approved.
  - Otherwise the text is skipped with the reason `no_own_number` or `texting_registration_not_approved`, kept visible (AUT-4).
  - `zella_log_outbound_sms` checks again just before the provider.
  - Texts to the business's own team keep the shared number (D1).
- **`zella_texting_range_guard.sql`:** the 21st text to one area code and exchange within 10 minutes pauses that range, with an urgent alert (D8).
  - Held texts wait with the reason.
  - Only an audited admin action with a reason lifts the pause.
- **`zella_texting_inbound.sql`:** an inbound text belongs to the business that owns the number it was sent to.
  - A STOP to the old shared number opts the person out of every business that actually texted them in the last 90 days, with an alert. Every business used that number until now, and an opt-out must win.
  - START opts nobody back in. Unknown numbers are quarantined.

Each migration has an md5 version guard, is safe to run twice and has an exact rollback.

## Tests

- `tests/texting_sender/run.sh`: 58 of 58, on an isolated database.
- n8n tests: 435 passed. No n8n or edge code changed.

## What changes live when this is applied (owner must know)

- **Customer texts stop by default.** From the second migration on, every business's customer texts are skipped until it has an active own number and an admin records its registration as approved. The registration table starts empty, so on day one that is every business.
- **No real text stops today:** `sms_live` is off in production, so dry-run records become skips with the reason.
- **Staff and owner alerts are unchanged.**

## Not in this PR

- The admin screens for registration and range pauses.
- The Telnyx inbound adapter, which is a separate approval.
- Two-person approval for recording "approved".
- Admin alerts that still read `sms_from_number`.

## Production

Nothing was applied, deployed or sent.

## Rollback

Revert this PR. Each migration has an exact rollback, run in reverse order.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
