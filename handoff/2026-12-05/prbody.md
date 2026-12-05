## What

One log of every owner decision, so a decision is never lost when its PR is closed unmerged.

- **New `docs/DECISIONS.md`**: D-1 to D-205 in order, a short table plus one paragraph each: date, plain wording, the owner's own words where known, rule IDs, and the PR that records or builds it with its state (open, merged, closed). D-130 is marked "not used".
- **Needs a number or conflicts** section: D-37 and D-55 have no record on main or any remote branch; D-137 vs D-138 (paying early); D-63 vs D-142 (Stripe's charge window); D-76 decided only on #296; owner answers with no D-number; the lettered series (AA, AP, O, P, PL, PO, R, M).
- **Proposed rulebook updates (owner must approve)**: exact wording for BIL-6, COM-4, BIL-8, AI-19, TEN-9, TEN-13, PRV-5, PRV-3, COM-11, SEC-14, DB-4, AI-20, AI-5, QA-5, REL-4, AGT-9 and a new AGT-10. `ZELLA_VOICE_RULES.md` is not changed (owner only).
- `docs/ARCHITECTURE.md` and `docs/MEMORY.md`: one pointer line each, near the top, to keep conflicts with open PRs small.
- `docs/PRODUCT.md`: new section 19 listing decided behavior changes (D-85 to D-167) that no branch's PRODUCT.md describes yet.

## How it was checked

- Every remote branch's `docs/` and `ZELLA_VOICE_RULES.md` scanned for D-number rows; PR states read through the REST API.
- The owner's own messages in the working session read for their words.
- The new file has 205 decision sections, numbered 1 to 205 with no gaps; no long dashes, no AI model names.

## Impact and rollback

Docs only. No code, migration, workflow or live switch. Rollback: revert this commit.

Rules: `DEC-3`, `AGT-5`, `AGT-6`, `AGT-8`, `ARC-11`, `NN-11`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
