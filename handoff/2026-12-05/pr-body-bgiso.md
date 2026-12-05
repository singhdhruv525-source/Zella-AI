## Purpose

The owner's requirement of 5 Dec 2026 (D-109): every Zella Voice automation, workflow, scheduled job, webhook and background task must verify the business tied to each event from the trusted stored record, never the payload; make sure every record it reads or changes, and every external action, belongs to that business; and refuse, record, alert and never guess on a mismatch.

Until now §6.9 covered this for n8n automations only, with no diagram.

## What changed (docs only: `docs/ARCHITECTURE.md`)

- §6.9 renamed to "Background work isolation: automations, workflows, scheduled jobs, webhooks and background tasks".
  - REQ-AUT-ISO-01 to 04 kept word for word. The work envelope table is kept.
  - New REQ-AUT-ISO-05 to 10:
    - 05: scheduled jobs (business from the stored row, `ARC-5`);
    - 06: webhooks (signature first, then the verified provider mapping; unmapped or ambiguous events quarantined, `TEN-12`);
    - 07: every record read or changed belongs to the bound business;
    - 08: every external action re-checked at the dispatch boundary;
    - 09: reject, record, alert, dead-letter;
    - 10: applies to every background path, now and later.
  - Diagram (a): a flowchart from each trigger (inbound webhook, scheduler, database trigger or event, n8n worker claim, voice tool call) to the trusted business binding, the per-record check, the dispatch check and the external action. Every reject path ends in refuse, record, alert and dead letter, or in quarantine.
  - Diagram (b): a sequence diagram of one worker run: claim, envelope verified, prepare returns the destinations from stored records, send or dry run, report, with the mismatch branch.
  - A "How this is tested" line citing the three-business suite (`TEN-15`).
  - A status note: whether each existing job, webhook, trigger and workflow meets this is being audited now (the isolation audit). Nothing here claims it is all built (`NN-11`).
- §6.12: one new three-business test row. §6.13: the worker acceptance row now covers every background path.
- §23.2: new row D-109. §23.1f: new row "Background isolation (5 Dec, D-109)".

## D-number

D-109. Before pushing I checked `docs/ARCHITECTURE.md` on the 120 most recently updated remote branches and found D-100 to D-106 in use. I was told D-103 to D-108 may be taken by other agents, so I used D-109.

## Tests and checks

- Both new mermaid diagrams render with mermaid CLI 11.4.2 (headless Chrome). There are no syntax errors, and I checked the PNG output by eye.
- The code fences are balanced across the file.
- No code, SQL, workflow or test files changed, so no suites were run. Nothing touched production or a live switch.

## Production impact and rollback

None. This changes docs only. To undo it, revert this commit.

## Proposal for the owner (not applied: the rulebook is owner-only)

`TEN-13` covers only background work that carries an envelope. A possible wording that matches §6.9:

> `TEN-13` **Every background path verifies its business.** Automations, workflows, scheduled jobs, database triggers, webhooks and other background tasks take the business only from a trusted stored record, a verified provider mapping or a verified envelope (business, automation, event, work item, subject, idempotency key, claim token), never from a payload. The database re-checks that every record read or changed, and the destination and sender of every external action, belong to that business, at each step and again at the dispatch boundary. A mismatched or unverifiable business is refused, recorded with a reason, alerted and dead-lettered or quarantined, never guessed. Retries re-use and re-check the same envelope (§6.9).

`ZELLA_VOICE_RULES.md` is not changed in this pull request.

Rule IDs: `TEN-3`, `TEN-4`, `TEN-11` to `TEN-15`, `ARC-1` to `ARC-5`, `AUT-2`, `NN-11`, `AGT-8`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
