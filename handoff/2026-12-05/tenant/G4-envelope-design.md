# G4 work envelope (finding F-06): design for the owner

Status: design only, nothing built. Tenant isolation specialist, 5 Dec 2026. Rules: TEN-13, ARC-4, AUT-2, AUT-3, ARCHITECTURE §6.9.

## The gap

25 claim functions hand work to n8n and edge function workers; only `zella_claim_platform_emails` returns a claim token,
and only `zella_finish_platform_email` requires one. The other 24 completions (`zella_complete_reminder`,
`zella_complete_followup_task`, `zella_record_callback_attempt`, `zella_log_outbound_sms` callers, and so on) act on an
item ID alone. Anyone holding the service credential, or a worker replaying an old message, can complete, skip or fail
another business's item, and a late worker can overwrite the result of a newer claim. Vapi call results
(`zella_record_call_result`) find the item by the ID we put in call metadata and do not check that the provider call ID
is the call placed for it. Proof: `tests/tenant_isolation/proof_test.sql` F-06.

## Target (ARCHITECTURE §6.9)

Every claim returns an envelope: `business_id`, `work_item_id`, `kind`, `subject_id`, `idempotency_key`,
`claim_token` (random, stored hashed on the item with `claimed_at` and `claim_expires_at`). Every completion requires
the token and the business, and the database checks: the token matches the current claim, the claim has not expired,
the business is the item's business. Otherwise `CLAIM_LOST` (stale or replayed worker; nothing changes, the item stays
with its current claim) or `TENANT_MISMATCH` (logged by REC). A call result must also match the provider call ID
recorded when the call was placed.

## Options

| | What | Cost | Risk |
|---|---|---|---|
| A. All at once | New token columns on every queue table, new signatures for 25 claims and 24 completions, every n8n source updated, one rebuild | one large PR, one n8n rebuild | a mistake stops every worker at once (AUT-8) |
| B. One queue at a time, old and new side by side (recommended) | Per queue: add the token columns; the claim returns the token in its existing rows (an extra field the old workers ignore); a new completion signature takes the token; the old signature keeps working but logs a `legacy_completion` count. Workers move queue by queue (n8n rebuild per queue). When every worker sends tokens, the old signatures are revoked (expand, then contract, DB-6). | 6 to 8 small PRs | low: each step can be rolled back alone |
| C. Token only for outbound sends | Only reminders, follow up texts and emails, callbacks and call results | 3 PRs | leaves admin, calendar and knowledge queues open |

Order for B: reminders and follow up texts first (they reach customers), then callbacks and call results, then emails,
then the internal queues (calendar, knowledge, insights, alerts).

## Questions for the owner

1. DECIDED (owner, 5 Dec 2026): option B.
2. DECIDED (owner, 5 Dec 2026): option B; for a queue already moved, a completion without a token is refused at once.
