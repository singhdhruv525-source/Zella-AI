## Texting registration: "Send it again" (owner decision D-93, 4 Dec 2026)

`sql/zella_texting_registration_send_again.sql` lets an owner or admin ask Zella Voice to send the business's texting
registration again after the carriers ask for a change (M10 "Fix the registration"). The team resubmits by hand; no
provider is called. Each step needs the owner's approval (`NN-4`):

1. Needs `sql/zella_texting_registration.sql` applied first.
2. Apply `sql/zella_texting_registration_send_again.sql` (read committed; it takes the schema change lock). Verify:
   `select count(*) from public.texting_registrations where fix_requested_at is not null;` is 0.
3. Deploy the web app (the Texting registration card on Messaging setup). It reads only the columns it shows: from step 2
   members can't read the request's note or who asked (owners and admins read them through
   `zella_texting_registration_fix_request`), and the card asks `zella_texting_customer_state` whether the business
   has an active number and texting is switched on, so the web app goes after the file.
4. Rollback if needed: the web app first, then `sql/rollback/zella_texting_registration_send_again_rollback.sql`
   (exact, the table's grants included: the file keeps its raw ACL in `zella_migration_values` and the rollback gives
   every role back what it held, in order; refused once a business has asked: roll forward).
5. Operations: a `texting_registration_send_again` alert means a business asked. Check its details, resubmit by hand in
   the carrier provider's dashboard (a live step the owner approves), then record `submitted` with the audited admin
   function.

It sets a 5 second lock timeout for its table lock (AI-12): if the table is busy it refuses, and is run again.
