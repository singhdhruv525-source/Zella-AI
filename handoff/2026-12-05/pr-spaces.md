## Purpose

The admin Overview becomes the approved "industry spaces" design (direction F), and every industry gets its own colors and picture that admins can change. This is step 0 and page 1 of `docs/superpowers/specs/2026-12-01-admin-redesign-design.md` (on `claude/nice-cannon-7c0lcu`). It is stacked on `claude/admin-businesses`, so please merge that first.

## What changed

**Database (built, not applied to production):**

- `sql/zella_industry_identity.sql` adds `industries.identity`: tint, deep, ink and picture.
  - Validated by a check constraint.
  - Seeded for the 28 industries, each with a contrast ratio of at least 6.8.
  - Saved through `zella_admin_industry_identity_save`. It needs `platform.configure`, refuses text contrast under 4.5 and writes the audit record `industry.identity_updated` with the values before and after.
- `sql/zella_admin_industry_reads.sql` adds three reads:
  - `zella_admin_industry_summary`: per industry, the businesses, how many are live, how many need you, calls answered today in each business's own time zone, and up to 6 businesses.
  - `zella_admin_happening_now`: business lifecycle events, documents, and Zella Voice admins' actions (the actions only for `audit.view`).
  - `zella_admin_attention_by_business`: server only.
  - It also adds two partial indexes.
- Both files are md5 version guarded, safe to run twice, and have exact rollbacks that refuse on drift.

**Edge function:** `industries_list` also returns `identity`.

**Web:**

- The new Overview, from top to bottom:
  1. Greeting band with real counts and a celebration when a business goes live.
  2. The five key numbers, with their links kept.
  3. Needs you chips.
  4. Industry space cards, plus a "+N more" tile; a card opens `/businesses?industry=<id>`.
  5. Blocked from going live.
  6. Setups in progress.
  7. Upcoming cancellations.
  8. Happening now.
- Removed: the setup funnel, the recent businesses table and the old activity list.
- A "Colors and picture" card in Industry configuration, with a live preview and the contrast shown.
- Shared parts in `web/src/admin/spaces/`: 28 SVG scenes, the live light, the badge and the chips.

## Tests and results

- Web unit tests: 80 of 80 files pass. New files: `overviewSpaces`, `spacesParts`, `spacesIdentity` and `industryIdentityEditor`.
- `tests/industry_identity/run.sh`: 24 passed, 0 failed.
- `tests/admin_industry_reads/run.sh`: 0 failed. It covers role gates, time zones (including none and invalid), answered-only counts, only platform admins' actions, apply and rollback twice, and drift.
- `tests/admin_industry_reads/scale.sh`: 1,000 businesses, 300,000 calls, 450,000 audit rows (150,000 of them newer member rows).

  | Read | Time | Budget |
  | --- | --- | --- |
  | Attention | 6 ms | 50 ms |
  | Industry summary | 55 ms | 120 ms |
  | Happening now | 5 ms | 30 ms |

- `deno test` (owner-provision-business): 224 passed. `check.sh`: passed.
- `npm run lint`: passed, with 273 warnings (274 on the base). `npm run build`: passed.
- Browser, on the local stand-in with test data:
  - 1440, 768 and 375 px: no console errors and no sideways scroll.
  - The Glass theme.
  - Before the migrations: each panel says it needs the latest Zella Voice update and the rest of the page works.
  - A real colors save and revert: both audited with the values before and after.
- A fresh whole-branch review found five Important issues and two Minor ones that I promoted. All seven are fixed, each with a test that failed first:
  - false "Nothing is waiting";
  - missed calls counted as answered;
  - saving colors dropped unsaved form edits;
  - Happening now flooded at scale (48 ms, now 5 ms);
  - stale data unlabeled;
  - audit actions shown without `audit.view`;
  - helpers callable without sign in.
- Deferred minors: the editor's own error words; dead preview buttons; card and chip totals not explained; two comments; the default identity on re-run; a raw shadow value.

## Production impact

None until the owner approves each step. To go live, in this order (`NN-4`, `DB-14`):

1. Apply `sql/zella_industry_identity.sql`.
2. Apply `sql/zella_admin_industry_reads.sql`.
3. Deploy `owner-provision-business`. Deploy it before the web app: otherwise the editor shows the default identity and a save would overwrite the seed.
4. Deploy the web app.

Before the database step, the Overview's new panels say they need the update; nothing shows a false zero.

## Rollback

- `sql/rollback/zella_admin_industry_reads_rollback.sql` drops the three functions and both indexes.
- `sql/rollback/zella_industry_identity_rollback.sql` drops the column and its functions. It refuses while owner edits exist (`ROLLBACK_WOULD_LOSE_EDITS`).
- Web and edge: redeploy the previous build.

## Rule IDs

`TEN-3`, `SEC-5`, `SEC-6`, `SEC-9`, `DB-1`, `DB-2`, `DB-3`, `DB-4`, `DB-10`, `DB-13`, `DB-15`, `SCL-1`, `SCL-2`, `UX-1`, `UX-5`, `UX-13`, `UX-14`, `UX-16`, `UX-21`, `BIZ-5`, `NN-11`, `BRD-1`, `REL-5`

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
