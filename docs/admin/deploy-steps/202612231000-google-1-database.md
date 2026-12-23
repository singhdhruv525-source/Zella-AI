# Google profile sign-in, part 1: the database (D-87, D-90; #267)

Built, not applied. Plan: `docs/archive/plans/2026-12-04-google-profile-sign-in.md`. Four parts, in order: this file, the `google-profile`
edge function (#268), the Review Replies workflow (#270), the Reviews page (#271). `reviews_live` stays off through all four; only the
owner turns it on, one business first. Each step needs the owner's approval (`NN-4`).

1. **Before, read only:** run `tests/google_profile/pre_apply_check.sql` on production. Its four values: old typed-in links (each becomes
   unverified and inert, and its owners get one alert), businesses whose typed-in location another business also typed in, approved Google
   replies not yet posted (they wait, and are marked "not posted" after 7 days unless the owner links the same profile), and whether
   `reviews_live` is on (it must be off). Confirm read only that the eleven functions have the md5s the file lists.
2. **Order:** `sql/zella_review_brand_name.sql` goes before this file (its guard refuses this file's `zella_review_ingest`), and
   so does `sql/zella_export_list.sql` (this file adds its two tables to the export's left out list).
3. **Apply** `sql/zella_google_profile_sign_in.sql` at read committed. It waits at most 2 seconds for each lock: held elsewhere, it stops
   with nothing changed; run it again. An owner alert that failed is sent by a second run (its audit row says `owner_told`).
4. **Check:** `select count(*) from public.zella_function_archive where migration = 'zella_google_profile_sign_in';` is 11, and
   `select count(*) from public.review_sources where verification = 'google_sign_in';` is 0.
5. **Until parts 2 to 4 ship:** the old "enter the two numbers" form answers with an error and saves nothing, and the old workflow's
   `zella_review_ingest` records nothing (`claim_required`). `reviews_live` is off, so nothing is fetched meanwhile.

**Rollback:** `sql/rollback/zella_google_profile_sign_in_rollback.sql` with `sql/rollback/run.sh`. It refuses while `reviews_live` is on or
when a function changed since, and restores `zella_review_ingest` as it found it (with or without the brand change). Once anyone
connected, connections and links are kept, and a connection deleted with its business still takes its Vault token with it.
