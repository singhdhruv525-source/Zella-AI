# 21 Dec 2026: self sign-up mock-ups approved; part 1, the database, built (not applied)

- The owner approved the web sign-up mock-ups after rounds 2 to 4 (D-333): Teach Ava, the existing voice carousel,
  Stripe's Payment Element with Apple Pay and Google Pay (read from Stripe's own docs through the Stripe connector),
  one split sign-in design for everyone, smooth steps and warm wording, the industry as a dropdown.
- Built `sql/zella_self_signup.sql` (deploy key 202612211500), not applied: `signup_applications`, `businesses.origin`,
  the switch `self_signup_live` (off), the applicant steps up to Review, and the server-only email check.
- Read production first through the Supabase connection, read only (shapes only, no customer data):
  `zella_create_business_draft(jsonb,uuid)` is applied (md5 9a8eecb4…) and is used as is; industries carry `regulated`
  and `launch_state`, and the industry gate trigger refuses unlaunched industries; `businesses` is read by app users
  column by column (so the new column is granted); there is no `businesses.review` permission (admins read with
  `businesses.view`); price list v12 became current on production today (the isolated copy is still at v11; the plan
  step reads whichever is current).
- Owner decisions folded in during the build: an existing email is told so at once ("Sign in instead"), knowing it
  shows which emails are customers, kept narrow on the server; "Add another business" for owners and staff of other
  businesses, one open application at a time, roles separate; same details flagged for the reviewer only, both sides
  of a concurrent match; strict tenant isolation and many sign-ups at once.
- Lesson: the database can't check a bot-check token, so the email check is server only, behind an edge function that
  checks it, rather than callable by anonymous visitors.
- Load test on the isolated copy: 300 and 500 users at once plus 50 retries, no deadlock or duplicate; this proves the
  logic, not production capacity (the free plan's connection pool and Auth email limits are checked before launch).
- Supabase advisors on production (21 Dec): 3 security definer views (sms_message_log, email_message_log, calls_view),
  leaked password protection off, 592 security definer functions callable by signed in users (by design here: each
  checks its caller), 7 callable by anon; nothing new from this file, which grants its applicant functions to
  authenticated only and the rest to the server.

## Owner's answers later the same day (D-334)
- Review: "usually takes about 10 minutes", at any hour.
- Owners are offered two-step sign-in after approval; optional (D-337 replaced the "required" of D-334).
- The owner says counsel approved the call-handling consent, Terms and Privacy texts; the stored texts must match the
  approved wording before the switch goes on.
- The sign-in code email wording is recorded in D-334 and the deploy steps.

## Provisioning on approval (D-336)
- The owner wants everything to connect on its own after approval. Designed in ARCHITECTURE §10.21.6 as one job
  (`zella_signup_provision`) joining what exists: Stripe, Telnyx (number, messaging profile, 10DLC started), Vapi
  (receptionist with the Cartesia voice, number linked), n8n (plan automations), Resend (sender, Welcome) and the
  go-live checks. Most pieces exist and are applied; the plan automation rules are built, not applied; the job itself,
  the draft copy, the auto order at approval and the two-step sign-in check are new. Not verified: whether Vapi needs
  its own Cartesia credential.

- D-337: two-step sign-in optional; a Zella Voice admin picks the AI model for each business at approval.
- CodeAnt on #914 (21 Dec): duplicate checks take the value locks before the applicant's own row, website and email domain share one lock key, and a busy application is waited for, never skipped. self_signup 84/0, load 300 passed.
