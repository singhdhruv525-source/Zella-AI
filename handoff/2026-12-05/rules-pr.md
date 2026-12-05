## Purpose

Writes the owner's decisions of 2 Dec 2026 into the rulebook and the architecture (`AGT-9`). Only the owner changes the rules, so this pull request is a proposal for the owner to review and merge.

## What changes

**Who "the owner" is** (`ZELLA_VOICE_RULES.md`, new paragraph after "Ownership of this file")
- "The owner" means the Zella Voice owner **or the owner's partner**. Either one can give any approval the rulebook reserves for the owner.
- Turning a live switch on needs **both** of them: one asks, the other approves.
- No other platform admin can approve a live switch, a number order, a discount above 10%, or anything that costs money.
- Business owners and their roles (`TEN-9`) don't change.

**Part 3 decision table**
- The row for turning on a live channel, scheduler or AI feature now reads "Owner and partner, both".

**`ARC-6`, architecture §6.11, new REQ-LOC-09**
- Settings now resolve platform → industry → business → **location** → record.
- A location uses the business's setting unless that setting was changed for the location.
- A change at one location never changes another location.

**Decision log**
- Architecture §23.1e and `docs/MEMORY.md` §5 record both decisions with their date.

## Tests

- `node web/scripts/check-dashes.mjs`: 0 found.
- Docs only, so no code, database or workflow changed.

## Production impact

None. Nothing is deployed or applied.

## Follow-up

The admin screens in PRs #176 and #177 still let any approver admin approve. When they merge, only the owner and the partner will hold that approval permission. The screens will say so.

## Rollback

Revert this commit.

Rule IDs: `ARC-6`, `NN-3`, `NN-4`, Part 3, `AGT-9`, `ARC-11`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
