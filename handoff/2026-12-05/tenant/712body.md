## **User description**
## Purpose

Tenant isolation audit finding **F-13** (group REC, PR #709): every same-business guard refuses by raising `TENANT_MISMATCH`, and that error rolled back any record of the refusal, so nothing was kept for investigation (owner direction, 5 Dec 2026: "stop and record an error for investigation"). This PR adds one shared mismatch record. G1, G3 and G6 build on it.

New file `sql/zella_tenant_mismatch_log.sql` (**built, not applied**). It adds new objects only and changes no existing function or table:

| Object | What it does |
|---|---|
| `tenant_mismatches` | Append only. Updates are refused, and rows are deleted only after 7 years (`PRV-4`). Server only: row security on, `zella_mfa_required`, select for `service_role` only. A platform security record that names businesses (`TEN-10`): the trusted business is `trusted_business_id` and the other one `other_business_id`. There is **no `business_id` column on purpose**, so the whole business export (`zella_export_tables`) and other per business sweeps never pick it up (`TEN-8`). It stores the function, reason code, actor kind, the trusted business, the business that owns the foreign record, and **record or provider IDs only** (any other value is stored as `redacted`, `PRV-7`). A value is kept only when it is a UUID, the format of every record ID and of every provider ID the callers pass (Telnyx event and message IDs, Vapi call IDs). Anything else, a name with a number on the end such as `Alice-1` included, or a phone number however split, is redacted. A key that is not a known ID name (`customer_id`, `call_id`, `provider_call_id` and the like) is stored as `other_<n>`, so a key can't carry personal data either. The function and the reason are kept only as known codes (a real database function, which an n8n or edge adapter names when it posts a refusal; `<thing>_id`, `<thing>_other_business` or a general code), else `unknown` and `unspecified`. The apply guard, the rollback and the pre-apply check compare the whole table (columns, constraints, indexes, policies, grants, trigger, row security); the rollback waits at most 5 seconds for its lock (`LOCK_BUSY`). Side effect: a provider ID in another format (for example Stripe `evt_1N...` or a Telnyx `v3:` call control ID) is stored as `redacted` too, so an investigator loses it. This is the safe direction for `PRV-7`. A new format is added only as an exact shape with a test, when a caller needs it. No FK to `businesses` on purpose: a security record outlives a deleted business. |
| `zella_record_tenant_mismatch(jsonb)` | Service role only. Writes one row and raises **one grouped urgent alert** `tenant_mismatch` (no business, one dedupe key; later refusals add to `occurrences`). Because it is urgent, an alert rule can't switch it off or lower it. |
| `zella_refuse_tenant_mismatch(jsonb)` | An optional helper for guards. It raises the existing convention, `TENANT_MISMATCH: <reason>` with errcode 23514 (no new SQLSTATE), and puts the sanitized jsonb in DETAIL. **It writes nothing**: only `zella_record_tenant_mismatch` writes, so a refusal can't create rows or alerts. For a signed in person the DETAIL leaves out the other business and the IDs (`SEC-14`). Service role only (`SEC-6`). Guard triggers are security definer functions and call it as their owner. No caller that is not a definer function exists, so `authenticated` gets no grant. |
| `zella_tenant_mismatch_clean(jsonb)` | The one sanitizer (`ARC-7`). |

**How a record survives the refusal.** The codebase has no autonomous transaction (no dblink or pg_background), and this PR adds no extension (`ARC-10`). There are two ways:
- **(a)** An entry function that can answer with a code runs the guarded work in a subtransaction. A `TENANT_MISMATCH` refusal rolls that work back, the function calls `zella_record_tenant_mismatch` with the context it gave to the refusal (never the error's detail, which a signed in member's error keeps without the other business and the record IDs, `SEC-14`), and it answers with a refusal. The record commits. This is the Stripe pipeline's `BINDING` pattern.
- **(b)** A refusal that reaches n8n or an edge function (a PostgREST error whose message starts with `TENANT_MISMATCH`) is posted by that adapter to `zella_record_tenant_mismatch` in a new request.

**Named gaps (not in this PR):**
- A signed in member's direct table write that a guard trigger refuses is refused but **not recorded**: the browser is not trusted to report it.
- There is no audited admin read of the log yet (`TEN-6`). The alert is the signal until then.
- The table is not partitioned. Refusals are rare by design; it's indexed on `occurred_at` for a later monthly split (`SCL-3`).

## Tests (isolated Postgres only, never production)

- `tests/tenant_mismatch_log/run.sh`: **15/15 PASS** (`ALL PASSED (15 checks)`).
  - Red first: the cases fail on production's structure.
  - Read committed is required, and the schema change lock is taken (file and rollback).
  - `VERSION_MISMATCH` on a foreign function or table.
  - Applies twice.
  - 6 cases:
    - path (a): the refused write is gone, the record is under A with B named, phone, digits, email and free text are redacted, and there is one urgent alert;
    - path (b): the escaped refusal keeps nothing, and the adapter's new request records it; one alert, occurrences 2;
    - junk input is normalized, and a switched off rule does not silence the alert;
    - grants and row security;
    - append only, deletion after 7 years;
    - a business export never includes the log or any table with an `other_business_id` column. This case was red before the rename (review finding, TEN-8).
  - Rollback refuses `ROWS_PRESENT`, `IN_USE` and `ROLLBACK_DRIFT`; run twice it restores the catalog exactly; the file reapplies.
- `tests/security/tenant_mismatch_test.sql` (three businesses, `TEN-15`): **PASS**. A's worker with B's customer is refused, rolled back and recorded under A naming B, and C is untouched. Members of A, B and C can't read the log or run its functions. A member's refusal through a definer guard writes nothing and names neither B nor B's customer. Run in my own restore (baseline plus the suite's migrations plus this file), together with `isolation_test.sql` (4 PASS) and `platform_alerts_test.sql` (1 PASS).
- **Not run: the full `tests/security/run.sh`.** It drops and recreates fixed shared database names (`zsec_*`), which other agents use on the same test server.

## Production impact

**Not applied. Owner approval is needed (`NN-4`).** Order and the read only pre-apply check are in `docs/admin/DEPLOY_ORDER.md`. It comes before any file that calls these functions. Nothing calls them yet, so applying it changes no behavior.

## Rollback

`sql/rollback/run.sh sql/rollback/zella_tenant_mismatch_log_rollback.sql ...`. It's exact (drops only what the file added) and safe to run twice. It refuses on `IN_USE` (callers first), `ROWS_PRESENT` (export first; then the owner can discard them with `set zella.discard_tenant_mismatches = 'yes'`) and `ROLLBACK_DRIFT`. Alerts already raised stay.

## Docs

ARCHITECTURE §6.9 (refusals are recorded), SCHEMA_STATUS, MEMORY, DEPLOY_ORDER. F-13's status on #709 is set by the tenant isolation specialist.

Rules: TEN-1, TEN-10, TEN-12, TEN-13, TEN-15, PRV-4, PRV-7, SEC-5 to SEC-9, SEC-14, DB-1 to DB-4, DB-12, ARC-7, ARC-10, OBS-2, QA-3.

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN


___

## **CodeAnt-AI Description**
Add a secure audit log for refused cross-business requests

### What Changed
- Adds a server-only log for cross-business refusals reported after the rejected work is rolled back.
- Stores sanitized IDs and business context, excludes the log from business exports, and prevents signed-in users from reading it or seeing another business’s details in refusal errors.
- Groups reported refusals into one urgent platform alert.
- The migration is built but not applied, and existing guards are not connected by this change; production behavior remains unchanged until deployment and caller integration.

### Impact
`✅ Cross-business refusals can be recorded for investigation`
`✅ Personal details are redacted from refusal records`
`✅ Repeated refusals share one urgent alert`
<details><summary><strong>💡 Usage Guide</strong></summary>

### Checking Your Pull Request
Every time you make a pull request, our system automatically looks through it. We check for security issues, mistakes in how you're setting up your infrastructure, and common code problems. We do this to make sure your changes are solid and won't cause any trouble later.

### Talking to CodeAnt AI
Got a question or need a hand with something in your pull request? You can easily get in touch with CodeAnt AI right here. Just type the following in a comment on your pull request, and replace "Your question here" with whatever you want to ask:
<pre>
<code>@codeant-ai ask: Your question here</code>
</pre>
This lets you have a chat with CodeAnt AI about your pull request, making it easier to understand and improve your code.

#### Example
<pre>
<code>@codeant-ai ask: Can you suggest a safer alternative to storing this secret?</code>
</pre>

### Preserve Org Learnings with CodeAnt
You can record team preferences so CodeAnt AI applies them in future reviews. Reply directly to the specific CodeAnt AI suggestion (in the same thread) and replace "Your feedback here" with your input:
<pre>
<code>@codeant-ai: Your feedback here</code>
</pre>
This helps CodeAnt AI learn and adapt to your team's coding style and standards.

#### Example
<pre>
<code>@codeant-ai: Do not flag unused imports.</code>
</pre>

### Retrigger review
Ask CodeAnt AI to review the PR again, by typing:
<pre>
<code>@codeant-ai: review</code>
</pre>

### Check Your Repository Health
To analyze the health of your code repository, visit our dashboard at [https://app.codeant.ai](https://app.codeant.ai). This tool helps you identify potential issues and areas for improvement in your codebase, ensuring your repository maintains high standards of code health.

</details>


---
_Generated by [Claude Code](https://claude.ai/code)_
