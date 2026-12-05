## What this is

Admin redesign, screen 3: the **Setup builder**. It is stacked on the Verification desk PR (`claude/admin-verification-desk`).

- **Grouped steps:** the 10 steps sit on the left, grouped by the business journey: Business, Owner, Phone number, AI receptionist, Before calls. Each step shows Done (a check), Not yet (grey) or Optional, from what the server saved.
- **Live preview** on the right:
  - the business card and its status;
  - "How a call will sound", built only from what was entered; anything missing says what to add;
  - the real go-live count.
- **Header:** a slim bar with "Saved …" or "Not saved", plus Save and exit.
- **Footer:** Save and continue is the only primary button. The footer stays in view and clears the phone's bottom bar.
- **Honest states:**
  - a draft that fails to load shows an error with Try again, never an empty form;
  - a failed save takes focus, marks the invalid fields, says nothing was lost and keeps the unsaved notice;
  - a step that isn't done is grey, never red;
  - progress reads "N of 10 done", and the rail and Review agree;
  - when Finish is disabled, the reasons are listed next to it.
- **Owner step:** verifying a document needs the same three checks as the Verification desk; rejecting needs a reason of 10 to 500 characters.

Merged into this branch:
- **Setup backend** (`claude/setup-builder-backend`):
  - the old `document_review` action is now guarded: it needs the checklist and the status the reviewer saw, and refuses STALE and REPLACED decisions;
  - the older Verification page sends the checklist too;
  - new read-only function `zella_admin_setup_state`, built but not applied;
  - `docs/admin/SETUP_BACKEND_MAP.md`.
- **Content pass** (`claude/setup-builder-content`): 43 strings, `docs/admin/SETUP_COPY_DECK.md` and the changelog.

## Tests

- **Web:** 601 of 601 pass. `npm run lint` passes, with 274 warnings, the same as before. `npm run build` passes.
- **Edge:** `deno test`, 243 of 243 pass, including 9 new `document_review` tests that failed first. `check.sh`: 20 of 20 functions ok.
- **Database:** `tests/admin_setup_state/run.sh`, 43 checks pass, on an isolated database.
  - 1,000-business scale: 18 to 24 ms per read.
- **Browser** (local stand-in, writes refused): 21 of 21 checks at 1440, 768 and 375 px.
  - no sideways scroll, no text under 12 px, one primary button, controls at least 44 px on a phone;
  - the load-error, save-failed and Try again flows.

## Owner decisions needed

1. **Greeting:** 9 industries' default greetings in the database say "I'm Zella". Fixing them takes a migration and your approval. The preview shows the greeting exactly as stored.
2. **Step order:** the rail follows the journey (Phone third), but Save and continue still follows the old order. Switching changes where drafts reopen and the Businesses list's next-step labels.

## Not in this PR

- Switching the screen to the new `zella_admin_setup_state` read. This follows once the migration is approved.
- Smaller polish items:
  - a confirm before changing industry;
  - time zone wording;
  - skeleton loading;
  - On and Off words beside switches.
- The setup items from the owner audit: knowledge as real items, the number as an order request with the plan limit, closed days, and the forwarding check and test call. These come with the after-setup controls the backend agent is building.

## Production

Nothing was applied or deployed.

**Deploy order:** the edge change to `document_review` refuses a verify without the checklist. It must deploy together with this web app (or after it), never before.

## Rollback

Revert this PR. The new SQL file has its own rollback in `sql/rollback/`.

## Update: journey order, greeting fix, CodeRabbit fixes

- **Step order (owner approved):** Save and continue now follows the journey order: Business, Owner, Phone, AI receptionist, Hours, Team, Automations, CRM, Plan, Review.
  - Each `setup_save_*` records its step in `setup_data.saved_steps`, so progress no longer comes from the old one-way status ladder.
  - A draft reopens at its first step not done, and the business card's next step agrees with it.
  - Older drafts with no `saved_steps` keep the ladder rule.
  - Known limit: the merge is a compare-and-set on `updated_at`, with 3 tries. A database function would close the race fully.
- **Greeting fix (owner approved to prepare):** `sql/zella_greeting_brand.sql` changes "I'm Zella" in 29 industries' default greetings. It changes only uncustomized defaults and unfinished setups; live businesses are left alone.
  - 23 checks pass; built, not applied.
  - Its audit actions are added to the catalog.
- **CodeRabbit fixes** from #163 to #166 are merged in.
- **Checks after the merge:**
  - web 613 of 613, lint 274 (baseline), build ok;
  - deno 251 of 251, `check.sh` 20 of 20;
  - browser 21 of 21.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
