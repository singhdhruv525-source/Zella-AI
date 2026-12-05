## What and why

The owner deleted the CodeRabbit organization and bought CodeAnt AI as the pull request reviewer (owner, 5 Dec 2026, **D-122**). This PR moves our review rules to CodeAnt AI and records the vendor decision. It is also the test that CodeAnt AI is connected: it should review this PR on its own.

## Changes

- **`.codeant/review.json`** (new): 19 rules, each scoped with file globs, carried over from `.coderabbit.yaml` and the owner decisions in `docs/ARCHITECTURE.md` §23:
  - all files: tenant isolation, no secrets, no real-world actions with the owner-approved test-database exception for live flags (#237), no card data, "Zella Voice" in full and no AI model names, docs kept true;
  - `docs/BACKEND_SCHEMA.md` regenerated only when a migration is applied (owner, 4 Dec 2026);
  - SQL: idempotent, read committed check, `zella_schema_change` lock (`zella_billing_chain` for the billing chain), md5 version guards, header, never edit an applied file, RLS and SECURITY DEFINER rules; rollbacks exact;
  - legal hold: a hold always wins, D-111 (accepted window, no retry after release) and D-118 (only the two owners retry a stuck deletion, fresh two-step code, refused on hold, audited);
  - edge functions authenticate first; n8n generated from source; UI truthful states and design tokens; tests isolated; legal drafts; rulebook owner-only.
- **`docs/admin/CODEANT_ASSESSMENT.md`** (new): the `VEN-6` assessment: what it does, data it receives (code and PR text only, never customer data or secrets), region (not known), cost (the owner's plan, no price recorded), the `PRV-10` training check for the owner, failure modes, how to leave.
- **`docs/ARCHITECTURE.md`**: §23.1g with D-122; CodeAnt AI added to the §39 sub-processor list; the two 25 Nov CodeRabbit rows note the new reviewer.
- **`CLAUDE.md`, `docs/PRODUCT.md`, `docs/MEMORY.md`**: name CodeAnt AI as the reviewer; MEMORY §5 records that CodeAnt replaced CodeRabbit on 5 Dec 2026. Older CodeRabbit entries are kept as history.
- **`.coderabbit.yaml`**: kept, unchanged and unused, until the owner asks to remove it.

## What is verified and what is not

- `.codeant/review.json` parses as JSON (19 rules). The shape `{"rules":[{"id","description","files"}]}` comes from search results describing CodeAnt's docs; docs.codeant.ai itself could not be opened from this session. Whether CodeAnt accepts the `id` field in a repository file, and whether it reviews drafts, are **unverified**.
- The review command `@codeant-ai: review` is the form CodeAnt's docs give per search results; **unverified** until used.
- No code, SQL, tests or workflows changed, so no test suites were run. Nothing touched production (`NN-3`, `NN-4`).

## For the owner

- Check CodeAnt AI's training and retention setting and its own sub-processors (`PRV-10`), then record them in the assessment.
- `ZELLA_VOICE_RULES.md` does not name CodeRabbit, so no rulebook change is proposed.
- The public sub-processor list in `legal-drafts/` was not changed: CodeAnt AI receives no customer data, and legal text is for the owner with counsel.

Rules: `VEN-6`, `PRV-8`, `PRV-10`, `ARC-11`, `NN-5`, `AGT-8`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
