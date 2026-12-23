## 13 Dec 2026: voice-rules v17 deployed, dashboard steps (owner approved each)

From the backend check of 13 Dec 2026 (`docs/BACKEND_CHECK_2026-12-13.pdf`). Each step below had the owner's approval
for that step alone (NN-4, DEC-1).

### voice-rules v16 → v17 (owner: "deploy")

- **Before:** live v16 (last deployed 24 Nov 2026) was older than `main`. It accepted a booking `start` with no time zone
  offset (read as UTC, so the wrong hour), formatted order dates in UTC, and called the database for every request,
  junk included.
- **Backup:** the 6 live v16 files were saved before the deploy. To undo, redeploy those files, or deploy `voice-rules`
  from the `main` commit before #790 (it changes only `index.ts`, `orders.ts`, `_shared/body.ts` and
  `_shared/vapi-brain-tools.js`, and adds `gate.ts` and `_shared/client_ip.ts`).
- **Checked before:**
  - the new filter's credential headers (`x-signature` with `x-timestamp`, or `authorization`) are exactly the ones
    production's `zella_vapi_authenticate` reads, so it can't refuse a real Vapi call;
  - production's available times are `timestamptz` and reach the assistant with an offset
    (`2026-12-14T15:00:00+00:00`), so offered times still pass the new offset rule;
  - no new database function is needed;
  - `deno test` in `voice-rules`: 57 passed.
- **Deployed:** 9 files from `main` `6dce506d5`, `verify_jwt` off as before. Supabase reports version 17,
  `ezbr_sha256` `f3d19924904e577ef0f200dc5dac8c6f48058cb30be21f656bf4c0efe2339820`.
- **Verified after:**
  - all 9 live files read back and compared byte for byte with `main`: the same;
  - one harmless request from the database (`net.http_post`, empty body, no credential) answered **401** in 1 ms,
    logged as `refused_no_credential`, with no database call;
  - the function booted in 25 ms with no errors.
  - Not yet seen: a real call on v17 (none came in after the deploy). Check the first one's log line (`voice: tools` or
    `assistant`, status 200).

### Email buttons go live in the database, and reschedule-appointment v11 → v12 (owner: "aply", "apply", "apply")

`sql/zella_email_action_buttons.sql` needed `sql/zella_business_email_send.sql`, and both were written for older versions
of `zella_business_email_sender` and `zella_prepare_email` than production's, so both refused (`VERSION_MISMATCH`).
#799 made each accept production's versions (read through the Supabase connector) with an exact expected result, and
added `tests/email_buttons_live/run.sh` (on an isolated copy of production: ALL PASSED, 12). Then, one at a time:

1. **`sql/zella_business_email_send.sql`**, migration log `20261213140540`. Before: `zella_prepare_email` `7e84a439`,
   sender `4869cab9`, `zella_log_outbound_email` `d524ef78`, nothing archived. After: `93b6991a`, `4869cab9`
   (unchanged), `3f878d87`; both originals in `zella_function_archive` (row security on, no app grants). No errors.
2. **`sql/zella_email_action_buttons.sql`**, migration log `20261213140654`. After: `zella_prepare_email` `4e9eeb46`
   (`93b6991a` archived); `zella_reschedule_attend` `531b1268` and `zella_email_action_buttons` `f21a1a5b`, both
   executable by `service_role` only. No errors.
3. **`reschedule-appointment` v12**, from `main` `b5ca7fbb9` (7 files, `verify_jwt` off as before). Before it, all 7
   database functions it calls existed on production; `deno test`: 11 passed. Read back after the deploy: the same
   7 files. A harmless request from the database (`net.http_post`, a token that isn't a link) answered 200
   `{"ok":false,"reason":"invalid"}`, touching nothing. The v11 files were saved before the deploy; to undo, redeploy them.

After all three, production's fingerprint is `a6c69442` (7,089 items), the same as an isolated build with these files
applied; `tests/lib/live_check.sh`: PASS, 256 of 256.

Still needed before customers see the buttons: the n8n Email Sender workflow from `n8n/src` (it asks for the buttons,
`action_buttons: 'true'`) deployed to the live n8n (the owner signs in to n8n first), and `email_live`, which is off.

### reschedule-appointment: held earlier the same day (superseded: v12 deployed, see above)

Earlier on 13 Dec 2026, before the email-button files were applied: the live v11 had no `attend_confirm` / `attend_cancel` actions, but production also has no `zella_reschedule_attend`
and nothing made those links, because `sql/zella_email_action_buttons.sql` was not applied yet. No customer tap was being lost. The
owner chose to deploy reschedule-appointment together with that file later, and test the confirm and cancel flow
then, which happened later that day (above). The live v11 files were backed up before the decision.

### Dashboard (done by the owner, checked read only afterwards)

- **Old functions deleted:** `smart-action` (shown in the dashboard as "zella-admin-check") and `zella-admin-check-v2`.
  Neither had source in the repository and nothing called them. Afterwards 22 functions remain, each at the same
  version as before.
- **Names:** the project (was "Zella Ai- Your ai receptionist") and the organization (was "Zella Ai") are both
  "Zella Voice" (NN-12). The project ID and address are unchanged.
- **Admin two-step sign-in:** the owner's admin account has a verified authenticator since 24 Nov 2026. The other
  active `zella_owner` admin (created 24 Oct 2026, last sign-in 25 Oct 2026) has none: waiting for the owner to say
  whether that admin still needs access.
- **Passwords:** the owner set the minimum length to 12 with all character types required (not readable from here;
  as reported by the owner). Leaked password protection and session limits need the Pro plan (Supabase docs:
  "available on the Pro Plan and above"); the organization is on the free plan, so they wait with item 6.

### Database: two files applied (owner: "yes apply it", then "apply")

Both from `main` `6dce506d5`, through the migration tool, one at a time, each checked before and after. Before the
first, production's fingerprint equalled `sql/live/production.fingerprint` (6,841 items), so the isolated build of the
repository equals production in everything the fingerprint covers (functions, columns, triggers, policies, indexes). It
does not cover grants, which differ (below).

1. **`sql/zella_same_business_links.sql`** (#794), migration log `20261213120139`.
   - Before: fingerprint `6b0d0fb1`, 436 foreign keys, 915 indexes, 0 rows linking two businesses.
   - After: 130 composite same-business keys and 32 parent indexes recorded in `public.zella_same_business_links`;
     566 foreign keys, 948 indexes; every added key validated; the record table has row security on and no grants.
   - Checked: the added keys' definitions (md5 `bc897382`) and the whole fingerprint (`7e23443a`, 6,878 items) equal
     an isolated copy of production with only this file applied.
   - Note: it ran before the 47 still pending files, not after them as its deploy-order note planned. It covers the
     links that exist now. Links that pending files add later get no same-business key until it runs again; it is
     safe to run twice and covers only what is missing. Run it again after those files.
2. **`sql/zella_db_small_fixes.sql`** (#795), migration log `20261213133744`.
   - Found before applying: on production the 8 helpers the file treats as "on Postgres's built-in default" have
     their own grants (`{=X/postgres,postgres=X/postgres,service_role=X/postgres}`), unlike the isolated build, so the
     file changes all 23 helpers, not 15. Checked read only before asking the owner again: nothing anonymous callers
     reach uses any of the 23 (no anon-executable invoker function, no policy for public or anon, no anon-readable
     view, no column default or check). Re-tested on a copy with production's 8 grants: 23 recorded, none left to
     anon, none lost for authenticated or service_role, the rollback restores every function's grant list in order,
     security suite 68 passed and the same 10 failed as on a plain copy of production. The owner approved the
     23-helper scope. The file's header comment still says 15; corrected in its docs, not in the applied file (DB-7).
   - After: recorded `acl 23, function 1, index 205, policy 6, search_path 1, view_barrier 1`; anonymous callers can
     run 7 public functions (30 before); `zella_module_on` guarded; `calls_view` has `security_barrier`; the six
     policies call `(select auth.uid())`; 0 foreign keys without a leading index.
   - Checked: the fingerprint (`0914de09`, 7,087 items) equals the tested copy. No Postgres errors or permission
     denials in the 15 minutes after.

Other things the checks found:
- The isolated build doesn't reproduce production's grants exactly. `service_role` can execute 1,730 public
  functions on production and 1,440 on the build (production's default privileges; D-203), and the 8 helpers above
  differ. `sql/live/fingerprint.sql` doesn't include grants, so it can't see this. A grants fingerprint is a follow-up.
- `tests/security/run.sh` fails 10 tests on a plain copy of production (fixtures out of date: admin email
  confirmation, industries not launched, and others). Not caused by these files; a follow-up.

Undo, if ever needed: `sql/rollback/zella_db_small_fixes_rollback.sql` first, then
`sql/rollback/zella_same_business_links_rollback.sql` (both tested on copies of production; neither deletes data).

### Still waiting for the owner's approval, one at a time

- The n8n Email Sender workflow update (needs the owner signed in to n8n).
- The other functions changed by #790, #791 and #796 (`continue-plan` needs `sql/zella_continue_plan_link.sql`
  first; `owner-provision-business` needs `N8N_WEBHOOK_SECRET` set, or its emails to n8n are reported as not sent).
