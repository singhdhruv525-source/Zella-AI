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

### reschedule-appointment: held (owner chose to wait)

The live v11 has no `attend_confirm` / `attend_cancel` actions, but production also has no `zella_reschedule_attend`
and nothing makes those links: `sql/zella_email_action_buttons.sql` is not applied
(`docs/admin/deploy-order.d/202612090004-zella_email_action_buttons.txt`). No customer tap is being lost today. The
owner chose to deploy reschedule-appointment together with that file later, and test the confirm and cancel flow
then. The live v11 files were backed up before the decision. Nothing changed.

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

### Still waiting for the owner's approval, one at a time

- Database: `sql/zella_same_business_links.sql` (#794) and `sql/zella_db_small_fixes.sql` (#795), both merged, not
  applied.
- `reschedule-appointment` together with `sql/zella_email_action_buttons.sql`.
- The other functions changed by #790, #791 and #796 (`continue-plan` needs `sql/zella_continue_plan_link.sql`
  first; `owner-provision-business` needs `N8N_WEBHOOK_SECRET` set, or its emails to n8n are reported as not sent).
