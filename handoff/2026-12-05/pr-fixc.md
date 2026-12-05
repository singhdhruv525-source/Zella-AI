## What this is

Live risks #5, #6 and #9 in `docs/admin/ADMIN_GAPS.md`. Owner decisions C2, R1, R2, D2 and E4. Stacked on `claude/admin-verification-desk`.

- **New admins and access** (`sql/zella_admin_access_safety.sql`):
  - New admins start as read only, in the database default and on the invite screen. Super admin needs a typed reason, which is audited.
  - The owner marks approving admins (`can_approve`).
  - Making someone an owner, or changing the permission matrix, is a request approved by an owner or approving admin who is neither the requester nor the subject. The server key can't bypass it.
  - Platform roles has "Ask for approval" instead of Save.
- **Live switches** (`sql/zella_live_switches.sql`):
  - Turning a switch off, or putting one business in message only, is done by `platform.configure` or the new `platform.on_call`, with a typed OFF and a reason, audited (INC-1).
  - Turning on, or returning a business to full service, is a request plus a different approver typing ON (R2).
  - In message only, the receptionist answers and takes messages but books nothing; texts, emails, callbacks and follow-up calls stop, each with a reason.
  - One check is added to each of five production functions, archived first and md5-guarded.
  - The switch list becomes a Live switches panel.
- **AI model** (`sql/zella_ai_model_gate.sql`):
  - The free-text field is gone. The model comes from an owner-kept allowed list, starting with the value stored today.
  - A change is a request that applies only after owner approval and a recorded passing evaluation for that value (AI-15, AI-16). No evaluation runner exists yet, so every request shows "Needs a passing evaluation".

## Tests

- **Database:** `tests/admin_access_safety` 70, `tests/live_switches` 72, `tests/ai_model_gate` 52, on an isolated database. Apply and rollback were rehearsed together.
- **Edge:** deno passes in all 18 function folders (owner-provision-business 247); `check.sh` passes.
- **Web:** lint passes with 274 oxlint warnings, none added; catalog drift is clean; the build passes; node tests pass.
- **Changed test:** the spam page can no longer turn its alerts on alone (it's a request now), and its test changed to match the new rule.

## Merge note for the lead

This adds `can_approve` on admins. The plans and offers backend (#173 stack) adds `platform_admin_grants` with `approvals.decide` for the same owner decision (R1). They must become one approver flag when merged (ARC-7).

## Deploy order

`docs/admin/DEPLOY_ORDER.md`: the edge refuses admin access changes until the first migration is applied.

## Production

Nothing was applied, deployed or switched.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
