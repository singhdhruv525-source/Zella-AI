# Handoff, 5 Dec 2026 (main session notes)

These are working notes saved overnight at the owner's request. They are not product docs; the real decisions are in docs/DECISIONS.md (PR #723).

- `agent-conduct.md`: the rules every agent follows (points 1 to 35).
- `shared-fixes-later.md`: held items and owner decisions, oldest first.
- `authsweep/`: the entry-point auth sweep and the production grant comparison.
- `screen-team/`: the paused-for-payment review, design, words and backend check, plus the mock-up index and 56+ screenshots.
- Held commits saved on backup branches (not PRs):
  - `claude/backup-702-20261205`: #702 at 29126487
  - `claude/backup-683-20261205`: #683 at 17f1cabf
  - `claude/backup-708-20261205`: #708 at f20419dc
  - `claude/backup-fe4-page-states-20261205`: the page-states work at 3450a3b0

## Chain state at stop (payments lead 2)
- Heads: #671 fa142a92, #676 39643b1e, #679 4dc19c5d, #682 4fa918b0, #683 cf2acf0c, #691 d38733bc (still needs #683 merged in), #689 ef9af269, #699 4a08c0fb.
- Next steps:
  1. Merge #683 into #691, then run the seven payment_stop suites and security.
  2. Get the tenant specialist's pass on every changed head.
  3. Reply on the merge-ups.
  4. Send the final #691 head to engineers 4 (#702) and 8 (#703, #708 + f20419dc).
  5. main requests CodeAnt on all of them.
- #705 at c5883573 is with CodeAnt. Merge it together with #722 (4406db09). Then: the 4-argument hardening.
- #721 (09a5a05e) and #723 (e9a4d781) are with CodeAnt.
- Full detail: LEAD2-STATE.md.
