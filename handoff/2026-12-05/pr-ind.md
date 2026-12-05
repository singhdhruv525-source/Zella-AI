## What this is

Admin redesign, page 4: **Industries**. It is stacked on the Verification desk PR (`claude/admin-verification-desk`).

Five agents worked on it at once: UX and content, dashboard design, owner controls, backend and builder. The lead reviewed, merged and tested their work.

## Screens

- **List beside detail:** a slim head ("28 industries") with no primary button. "Add an industry" is secondary and goes through the unsaved-changes guard.
  - **Chips:** a radiogroup with arrow keys, including launch-state filters.
  - **List:** one tab stop; Up and Down move through it. Each row shows the badge, the name, businesses and live count from the server, the version, launch state in words, a Regulated tag, "Draft waiting" and "N updates waiting".
  - **Detail:** beside the list at 1100 px and wider. On phones it is its own view with Back, and focus moves to the title and back to the row.
- **Eight tabs** replace the 4,207 px page: Overview, Identity, Modules and terms, Records, Services, Automations, Safety lines, AI receptionist.
- **Overview:**
  - businesses using the industry;
  - an honest "How changes apply" note: direct-save tabs still change every business at once, while safety lines and versions don't;
  - a **Ready to sell** checklist: the eval set and journey test show "Not built yet", never passed;
  - an owner-only **Change launch state**, with a reason;
  - **Versions:** businesses per version, what a draft changes by section (with the businesses that would lose a module), and Publish. Publish is off until the AI evaluation for that draft passes. It records "update waiting" and changes no business.
- **Safety lines:** only the owner edits them, inside a draft, with a reason; a regulated industry also needs legal review confirmed.
  - The editor starts from the lines in force and never blank.
  - A stale save is refused (STALE) and nothing is written.
- **Fixes from the reviews:**
  - the unsaved bar stays in view;
  - leaving the page asks first, and record types and safety lines count as unsaved;
  - no "All changes saved" while a tab is unsaved;
  - 44 px switches;
  - selection uses `aria-current` plus a border;
  - one honest record types state;
  - "Hide transcripts from staff";
  - badge initials skip "&".

## Backend (`sql/zella_admin_industries.sql`, built, not applied)

- **Industry versions (owner decision E3):**
  - draft, review (the diff and businesses affected) and publish;
  - each save is one transaction with an audit row holding the before and after values;
  - publishing creates "update available" records and changes no business.
- **Eval gate:** publishing is refused with EVAL_REQUIRED or EVAL_FAILED unless the evaluation for that draft passed. The recording function isn't wired to a real evaluation yet.
- **Stable industry key:** a copied industry keeps its message policy (tested with Dental).
- **Launch state and regulated flag:** owner only, audited.
- **Safety lines (E5):** owner-only edits, a read of the lines in force, and STALE checks.
- **Edge actions** run as the caller: `industry_page`, `industry_draft_diff`, `industry_draft_save`, `industry_safety_lines`, `industry_safety_lines_save`, `industry_publish`, `industry_status_set`. The old `industry_save` keeps working (DB-6).

## Tests

- **Database:** `tests/admin_industries/run.sh`, 105 of 105, on an isolated database. Scale at 1,000 businesses: 1.8 to 4.1 ms.
- **Edge:** deno 244 of 244; `check.sh` 20 of 20.
- **Web:** 593 of 593. `npm run lint` passes with 273 warnings, one fewer than before. The build passes.
- **Browser:** 95 of 95 checks at 1440, 768 and 375 px. The new actions were faked in the browser; every save was refused, so nothing was written.

## Owner decisions needed

- **Industry questions:**
  - Who accepts an industry update for a business?
  - Should there be an "apply to all now" path for safety fixes?
  - How long may a business stay on an old version?
  - Which industries are regulated?
- **Pilot color:** Pilot shows grey, like Not launched. Should it be amber?
- **Next tasks, not in this PR:**
  - a business accepting an update, with undo;
  - per-business effective configuration;
  - the real evaluation set and the industry journey test;
  - the launch gate;
  - moving Today cards and KPIs into configuration (BIZ-10).
- **Side menu label:** it still says "Industry configuration". Renaming it is a separate change.

## Production

Nothing was applied or deployed.

## Rollback

Revert this PR. `sql/rollback/zella_admin_industries_rollback.sql` restores `zella_industry_key_for` exactly and keeps any rows people created.

## Update: owner decisions I1 to I5 (approved 1 Dec 2026)

- **I1, accept and undo:**
  - the business's owner (`zella_business_industry_update_accept` and `_undo`), or a Zella Voice admin with a 10 to 500 character reason (`industry_update_accept` and `industry_update_undo`);
  - the business keeps its own words and module switches;
  - 30 day undo (`UNDO_EXPIRED` after), STALE checks, and an audit row with the effective configuration before and after;
  - `business_industry` reads a business's version, updates, reminders and effective configuration.
  - **Not yet in effect:** the AI receptionist and the app still read the shared live tables. An accepted version is recorded but doesn't yet change what the business runs, except safety lines applied to all. Moving those readers over is the next task. No screen claims otherwise.
- **I2:** `industry_safety_apply_all` is owner only, for safety lines only, and needs a reason, the typed APPLY TO ALL and the current version. It is audited.
- **I3:** `zella_industry_updates_due_batch` writes reminder records at 30, 14 and 3 days (never messages) and applies the update after 90 days, keeping the business's own changes. The pg_cron job `zella_industry_updates_due` (hourly, batches of 200) is created switched off; turning it on is a separate approval.
- **I4:** regulated is set for healthcare, dental, legal, financial services, insurance and childcare, by stable key. The rollback restores it exactly.
- **I5:** Pilot shows grey.
- **Checks:**
  - `tests/admin_industries/run.sh` 145 of 145; `scale.sh` 7 of 7 (reads 0.9 to 4.3 ms; the job applies 200 updates in 178.5 ms);
  - deno 246 of 246;
  - web 593 of 593, lint ok.
  - **Process note:** these tests went in with the code, not strictly before it.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
