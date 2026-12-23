# 23 Dec 2026: the Stripe schedule fix, staff and manager permissions and the ID upload limit applied, and 3 edge functions deployed (owner approved)

Seven database files went into production in this order, all from main `86ba1ac44`:
1. `zella_review_brand_name` (#961, 20261223100754).
2. `zella_stripe_schedule_phases` (#949, audit S1), pasted by the owner with no migration log row.
3. `zella_fk_indexes_2` (#961, 20261223101043).
4. `zella_private_record_access` (#255, 20261223101120).
5. `zella_staff_own_work` (#255, 20261223101220).
6. `zella_permission_matrix` (#969, 20261223101338).
7. `zella_owner_identity_upload_limit` (#970, 20261223101356).

**Rehearsed first:**
- All 8 pending files together: rollbacks exact, security suite 101.
- The 7 without `zella_billing_stop_words`: it still applies cleanly after them, and stays held for `payment_stop_live`.

**Read only before:**
- Public functions 2222 `84309dd5`.
- 0 subscriptions, plan changes and renewal checkouts.
- 0 live businesses and 0 active managers.
- 0 staff assignments to private details.

**Read only after each file:** the functions equalled the isolated build at every step.

**Read only at the end:**
- Public functions 2243 `aa3ece1f`.
- `zella_stripe_schedule_phases` archived 21 functions, and no function uses `iterations` any more.
- `zella_permission_matrix` archived 38 functions.
- The fingerprint is 256 groups and 8,541 items, equal to the isolated build. `tests/lib/live_check.sh` passes.

**Edge functions:** the owner deployed 3 from `86ba1ac44` on 23 Dec 2026 at 10:33 UTC. A first attempt didn't land, and the rerun did. All files are md5-equal to git, and verify_jwt is unchanged:
- billing-api v17: the S1 refusals in words.
- owner-onboarding v15: calls `zella_owner_identity_upload_start`.
- owner-provision-business v42: catalog labels.

**Lifted:** S1, the hold on payments plan changes, is fixed on the database and billing-api side. The web summary lines ship with the first web build.

**Watch:** each of the last three edge deploys needed a second run before it landed. Always check versions after an owner says "done".
