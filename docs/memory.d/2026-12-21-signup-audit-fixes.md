# 21 Dec 2026: self sign-up conformance audit, fixed (built, not applied)

- A read only audit compared every sign-up page with ARCHITECTURE §10.21, the design system and the rulebook and found
  17 problems. All are fixed on the sign-up stack (the pending files changed in place: `sql/zella_self_signup.sql`,
  `sql/zella_signup_checkout.sql`, `sql/zella_signup_checklist.sql`; fingerprints, rollbacks and schema-status rows
  recomputed).
- Owner decisions the same day, recorded as D-339: after paying, the owner can still edit the business, Teach Ava, the
  receptionist and the consents until approval (later also in CRM Settings); the plan stays locked ("Your plan is paid.
  You can change it from Billing once you're live."); while submitted nothing changes (`UNDER_REVIEW`) unless Zella
  Voice asks for changes. The test call is the owner calling Ava from their own phone; no owner number is stored.
- Honesty: no sign-up page says an email was sent (the sign-up emails are build step 7). The receipt is "in Billing";
  the Waiting page shows the answer.
- Review's total now comes from the server (`zella_signup_checkout_preview`, open from plan chosen on). The browser's
  own sum was wrong for yearly add-ons (it counted one month, the server charges twelve) and is removed.
- Keep my number: a new phone company or forwarding choice now saves without typing the number again (`keep_number`;
  the browser never gets the stored number back, so it couldn't resend it).
- Cards only at sign-up (Apple Pay and Google Pay carry a card): D-329's approved words say "saved card", so the words
  stay and the session's `payment_method_types` is card.
- Contrast: the current step's number is white on midnight with a coral ring (white on coral is 3.3:1).
- The sign-in panel's example call plays once and offers Play again (WCAG 2.2.2), outside the hidden picture.
- Deferred: the Welcome page's voice sample. `voice-sample` needs a signed in person; opening it to visitors needs its
  own limits and bot check (build step 7).
- Lesson: when the browser can never read a value back (a stored phone number shown as its last four), every save that
  might keep it needs a server side "keep what you have" flag, or the screen silently drops the other changes.
