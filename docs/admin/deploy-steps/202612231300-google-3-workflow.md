# Google profile sign-in, part 3: the Review Replies workflow (D-87, D-90, D-267; #270)

After `202612231000-google-1-database.md` step 3 (the database functions it calls) and `202612231000-google-2-function.md`.
Each step needs the owner's approval (`NN-4`).

1. Apply `sql/zella_google_profile_token_kept.sql` at read committed (two new functions; nothing existing changes). The worker keeps a
   sign-in Google renews and reports a refused one through them.
2. Regenerate from source (`node n8n/src/build.mjs`).
3. **The owner** updates the live Review Replies workflow with only these changes (`AUT-7`), selects the Custom Auth credential "Zella
   Voice Google profile client" (the same Google Cloud client as `google-profile`) on "Get fetch token" and "Get post token", and removes
   the old shared Google OAuth2 credential. It keeps no execution data (a token passes through).
4. **Going live is two owner steps, in this order:** publish the Review Replies workflow, then turn on `reviews_live`; switching off is the reverse. The
   switch alone publishes nothing: while the workflow is unpublished, approved replies stay queued and nothing is fetched.

How it works, its limits and what is untested against Google: `n8n/GO-LIVE.md`, "Review Replies".

**Rollback:** turn `reviews_live` off, import the earlier version from the repository's history, then
`sql/rollback/zella_google_profile_token_kept_rollback.sql` (exact; before part 1's rollback).
