# Where the three working sessions stand (16 Dec 2026, about 17:40 UTC)

The owner runs three Claude sessions at once (owner, 15 Dec 2026: "let one session build and one session keep
deploying and one work on prs"). Each one reads this file first. Nothing below was applied, deployed or switched on
without the owner's approval of that exact step. Live switches, checked later than this snapshot (production, read only, on
20 Dec 2026): 16 of the 18 `*_live` keys are off; `payments_live` and `voice_samples_live` are on. Nothing turned them on in these sessions.

## The three sessions

| Session | Job | Where it stands now |
|---|---|---|
| Builder (`session_01MYG5NNCTuRqxhxJ1ae3HDX`) | Builds Create Business, two way texting and the live business edit screens | Fixing the newest CodeAnt findings on #851, #852, #856 and #857 (list below). Each push waits for the owner's OK |
| Deploy (`session_01MYG5NPy6YcWcHsrNQRkdQs`) | Applies approved files to production, one step at a time, and checks each against the tested copy | Group D (Create Business) in progress: files 1 and 2 of 12 are on production and match the tested copy (`zella_number_order_assign`, `zella_messaging_profiles`). File 3, `zella_photo_id_only.sql`, waits for the owner to paste it in the SQL editor. Then files 4 to 8 through MCP, the rest, then `owner-provision-business`, then the web app |
| Pull requests (`session_01MYG5NQqqzuDW5S9qj14eRN`) | Reviews, fixes CodeAnt findings, keeps branches up to date, merges clean PRs (owner: "merge them if codeant finished") | Watching 7 PRs (table below) |

## Restart points for 17 Dec 2026 (owner: start each session tomorrow exactly from here)

- **Deploy:** group D files 1 and 2 are applied and match the tested copy: `zella_number_order_assign` (migration log
  `20261216170339`) and `zella_messaging_profiles` (`20261216171110`). Next: file 3, `zella_photo_id_only.sql`, for the
  owner to paste in the SQL editor. Its starting state on production was checked and matched; check it again read only
  before the owner pastes. Nothing is half applied. File 3 is 31 KB, pasted by the owner exactly as on main
  `7d32781ec` (whole file md5 starting `e65dc5bb`). Then, in main's order: `setup_closures`, `us_places`,
  `owner_save_rules`, `phone_save_rules`, `receptionist_save_rules`, `number_orders_per_business` (44 KB, the owner
  pastes it), `setup_parts`, `texting_details`, `team_save_rules`; then `owner-provision-business`, then the web app
  (not hosted yet). Read only checks before pasting file 3: (a) no migration log newer than `20261216171110`; (b) the 4
  functions it replaces (`zella_admin_documents_page(jsonb)`, `zella_admin_setup_state(uuid)`,
  `zella_onboarding_document_rejected_trg()`, `zella_onboarding_identity(uuid)`) still give the combined check
  `4|2672aab7...` (count and md5 of the lines `f <signature> <md5(pg_get_functiondef)>`, sorted collate C, joined by
  newline); (c) `business_verification_documents` still has 0 rows. If any differs, stop and recheck. The per-file
  before and after checks lived in that session's scratchpad; if lost, rebuild them from main (production equals
  `sql/MANIFEST` on `claude/dates-applied-docs`, `9c4baa2ae`, plus the 2 group D files). When the group is done, its
  record (with a memory.d entry) is a PR of its own.
- **Builder (17:50 UTC):** every CodeAnt fix is done locally; **nothing is pushed yet** (each push waits for the
  owner's OK; a reclaimed container loses them). Every local head is a fast forward of its origin.
  - #851 `claude/two-way-texting`: local `4d190a15e` (origin `60aa54592`). Thread 4949631634 fixed (lease 4 minutes,
    one text per run, one run per waiting text up to 10); 4949639389 fixed (the new text isn't repeated); 4949623458
    no change (its caller is the Automations texting card in #848; reply ready). md5: `zella_ai_text_claim`
    `1150f7c8`, `zella_dispatch_ai_text_replies` `e5f262bd`.
  - #852 `claude/setup-hours-services`: local `c8fd6fa83` (origin `1ac65ff3d`). All 3 fixed (null booking choice
    refused; saved answer kept; booking as a string, array or number refused) and merged with its new base
    `claude/setup-step2-plan` (`16eaa48d6`). Save md5 `6d265d47`.
  - #854 `claude/setup-crm`: local `fa77e7934` (merge of #852 only). #855 `claude/setup-addons`: local `5818374e6`
    (merge of #854 only).
  - #856 `claude/setup-review`: local `a0163d61b`. Both threads fixed (any answer finishSetup would refuse now blocks
    Finish) and the conflict with `claude/setup-addons` cleared.
  - #857 `claude/live-business-edit`: local `549e77b58`. Fields are locked while saving.
  - **New, never pushed:** a Providers page (its own admin sidebar item; owner, 14 and 16 Dec 2026) on
    `claude/providers-page` (`7185104d9`): 17 outside services, keys added or not, health checks, counts, n8n
    workflows, history, alerts, balances, budgets and costs; two new migrations, `zella_provider_checks_more` and
    `zella_provider_budgets`; it moves the old Providers view from AI and phone into it. Needs a PR once pushed.
  - Next, on the owner's OK: push all 7 branches, post the ready replies, resolve the 9 threads, send the heads to the
    PR session.
- **Pull requests:** nothing unpushed. Next: when the builder's heads are pushed, request CodeAnt re-review on each;
  check #758 (`4f0773cfb`) for its assessment; merge clean ones in chain order. After #861 merges, open the callbacks
  record PR, then the dates record PR.

## What is live (on top of `docs/HANDOFF.md` section 2)

- Deploy batches 3 and 4 are applied and recorded (`docs/memory.d/2026-12-16-deploy-batch-3-applied.md`, `-batch-4-`).
- The callback files and the date files are applied; their records are on `claude/callbacks-applied-docs` and
  `claude/dates-applied-docs`. Each record gets its PR once the one before it merges (the batch 4 record, #859, merged
  today). Before opening each: merge main in, and switch its suites from `pending_until` to the state before their file
  (`tests/lib/state_before.sh`, `LOC_BASE=before:<name>` or `zclaim_build --until`), as #859 did.
- Group D files 1 and 2 (above).
- The web app is **not hosted anywhere**. Cloudflare Pages is planned (`app.zellavoice.com`, `admin.zellavoice.com`;
  `web/public/_headers` and `_redirects` are ready) but no account, project or deploy step exists. Setting it up is
  its own owner decision, separate from group D.

## Merged today (16 Dec 2026)

#853 (batch 3 record), #858 (calendar shows dates in the device's time zone; the calendar date lint failure on main is
gone), #859 (batch 4 record), #860 (two stale test setups: `photo_id_only` now names a reviewer, `us_places` uses
plumbing and `Asia/Kolkata`), #849 (into `claude/setup-step2-plan`, its stack parent; #852 now targets that branch).

## Open pull requests the PR session is watching

| PR | Head | State |
|---|---|---|
| #758 price list v12 and owner spend cap | `4f0773cfb` | Three CodeAnt threads fixed and resolved; re-review requested, not yet assessed. No owner held thread left (D-315 answered them) |
| #851 two way AI texting | `60aa54592` | 3 CodeAnt threads with the builder: wizard never calls the AI texting load/save actions; two 60 second AI calls can outlast the 2 minute claim lease; the new SMS is repeated in the prompt. Goes live together with #758 (D-315) |
| #852 hours and services | `1ac65ff3d` | 3 threads with the builder (null booking value, booking as a string or array, a design note) |
| #854 CRM step, #855 add ons | `f069a97c2`, `85b124727` | Clean, Low risk, 0 threads. Merge in chain order after #852 |
| #856 review step | `19ae84a43` | Conflicts with `claude/setup-addons`; 2 threads (Finish stays enabled when the database check fails) with the builder |
| #857 live business edit | `78bb31d1e` | 1 thread (controls editable while saving) with the builder. Merges after #816 |
| #816 admin business sections on the kit | `e58e70d4c` | 2 owner held threads (support tab loads one ticket at a time; contact details in audit summaries) |
| #774 Nova web CRM | `c368066b1` | D-78 now answered (D-315 point 4: the CRM closes at the next page load); its thread can be closed with that |
| #846, #848 automations stack | | #846 conflicts with main; #848 holds #849 now |

Chain order: #846 → #848 → #852 → #854 → #855 → #856. #857 after #816. Whichever of #816 and #854 merges second drops
`edit("crm")` on the Terminology card in `web/src/business/ConfigurationTab.jsx` and keeps #854's
`businessPageManage.test.mjs` change.

## Owner decisions today

- **D-313:** two way AI texting is in price list v12: Apex includes it; Core and Nova add it for $19 a month (at most
  one); Custom decides per business; its texts count against the plan's allowance.
- **D-314:** two way texting replies any time, night included; a number that isn't a customer gets a reply and is added
  as a lead; "AI answers all", with STOP, HELP and carrier keywords handled first by the compliance path; undo keeps all
  texts.
- **D-315** (recorded in `docs/DECISIONS.md` on #758):
  1. A business paused for a failed payment can still raise or lower its spending cap; service stays stopped until the
     payment goes through. Built in #758: `zella_owner_spend_cap_set` allows suspension reason `Payment overdue` only.
  2. A lower cap lowers auto reload limits; a cap below the auto reload pack's price turns that auto reload off. Built
     in #758.
  3. #758 and #851 go live together.
  4. After a move down to Core, the web CRM closes at the next page load.
  5. The spending cap is set by the business owner in the CRM, not by the Zella Voice owner.

## Still open for the owner

- Add on names with dashes ("Follow-up Plus", "Win-back", "Toll-free"): rename or keep.
- #816: the support tab loading one ticket at a time, and hiding contact details in audit summaries.
- Web app hosting (Cloudflare Pages): when, and who sets up the account.
- Group D: paste file 3 in the SQL editor when the deploy session asks.

## Known failures (not caused by open work)

- Web test "the wizard's steps follow the journey order" fails on main; #849's stack fixes it.
- `billing_migration_order`: the `zella_platform_approvers` rollback (ROLLBACK_NOT_APPROVED).
- Release rehearsal: an `audit_logs` row count after the second apply.
- `zella_payment_stop_writes` will need `business_messaging_profiles` and `texting_registration_details` classified,
  now that group D adds them (it refuses with VERSION_MISMATCH otherwise).

## Lessons from today

- A suite that builds today's production must start from the state before its own file once that file is applied,
  or its "fails before" and "rollback restores" checks can never pass.
- Never put a `node_modules` link inside a worktree that already has its own `node_modules`: two copies of React make
  kit render tests fail with "Cannot read properties of null (reading 'useCallback')".
- The isolated test Postgres runs as a background task with a two hour limit. Restart it when it stops (command in
  `docs/HANDOFF.md` section 1) and rerun any suite that was cut off.
- A function fingerprint can be computed without a full build: create only that function in an empty scratch
  database on the test server and take `md5(pg_get_functiondef(...))`; the old fingerprint reproduced exactly.
