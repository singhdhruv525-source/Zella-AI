# 23 Dec 2026: business delete clean-up, opt-out backfill, fallback numbers enforced, staff export access removed (owner approved, #958, #728, #681, #258)

The owner approved four items together ("approve all", for the business delete clean-up, the location fallback number, the business export and the opt-out backfill).

Four database files went into production, rehearsed on main `9600ace11`:
1. `zella_business_purge_complete` (#958), pasted by the owner with no migration log row.
2. `zella_merge_opt_out_backfill` (#728, D-261), migration log 20261223201140. The first attempt never ran because the session restarted during Supabase's approval prompt. Production was checked unchanged before the second attempt.
3. `zella_fallback_number_required` (#681), pasted by the owner with no migration log row.
4. `zella_location_fallback_number` (#681), migration log 20261223201637.

**Rehearsed first:**
- `tests/release_rehearsal/run.sh --keep-going`: 97 checks passed, 0 failed.
- The four alone on the isolated copy of production: each applied twice with the same result, and the rollbacks in reverse brought back production's state exactly.
- Every later file still applies after them, including `zella_billing_stop_words`, the Google files and `zella_fk_delete_order`.
- The owner-provision-business and business-export code tests from main passed locally: 663 checks. Each function's own `deno.json` is needed for the tests that import its index.

**Read only before (counts only):**
- Public functions 2322 `428ccd37`.
- 0 `customer.merged` audit rows and 0 consent rows with `merged_from`. The backfill had nothing to change, and the backup of the rows it can change was empty.
- 0 live businesses, so 0 without a valid fallback number.
- 0 locations whose fallback is a Zella Voice number.
- 0 exports that could still carry an old staff download link (#258 step 2: the cutoff is owner-provision-business v45, 18:39 UTC, which already had `export_download` removed).
- `retention_purge_enabled` off, and 0 deletion requests.

**Read only after each file:**
1. 2331 `fc35453c`, `zella_business_purge_unlisted()` 0 rows.
2. 2331 `fc35453c`, 0 rows marked or carried.
3. 2335 `37315937`, 5 guard triggers and 1 freeze marker.
4. 2337 `9f799797`, 2 location triggers.

Each equalled the isolated build. At the end, the fingerprint is 256 groups and 8,711 items (`4246b467`), and `tests/lib/live_check.sh` passes.

**Edge functions,** deployed by the owner from `9600ace11`:
- owner-provision-business v46 (the fallback checks of #681). Its new calls to `zella_fallback_number` and `zella_owner_invitation_give_back` exist only after file 3, so it went after it.
- business-export v14 (#258 step 4).

All 57 deployed files equal that commit, compared by md5 (read only).

No switch changed. The web parts (#681's Locations words, #258's export card, #958's screens) wait for the first web build.

**Still to do, each with its own approval:**
- #991: the receptionist's name, then support-assistant and voice-sample, with listened voice previews.
- #982: support identity hidden. The web goes before the SQL.
- #291: the receptionist's plain apology.
- The Google stack.
- `zella_unsubscribe_link_expiry` (web first).
- `zella_billing_stop_words` with `payment_stop_live`.
- The n8n content updates, kept unpublished.
- `zella_fk_delete_order` last.
