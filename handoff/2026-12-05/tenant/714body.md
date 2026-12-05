## **User description**
## Purpose

Owner decision D-178 (5 Dec 2026, `NN-8`): a STOP sent to the shared Zella Voice texting number stops texts from every business that texted that person from it. Today an inbound text reaches the database only through the n8n Event Router, which handles it for the one business the event names. A STOP meant for another business that texted the person was not recorded.

## What changes

- **`sql/zella_shared_number_stop.sql`** (new objects only, nothing replaced):
  - `zella_sms_stop_keyword(text)`: the one STOP word list (STOP, STOPALL, UNSUBSCRIBE, CANCEL, END, QUIT).
  - `zella_sms_e164(text)` and `zella_shared_sms_number()`: number helpers.
  - `zella_shared_number_stop(from, keyword, provider_message_id)`: the rule, moved from `sql/zella_texting_inbound.sql`. It opts the sender out of **texts only** (service and marketing) for every business that texted the whole +E.164 number **from the shared number** in the last 90 days. A text with no sender recorded counts as sent from the shared number, so the opt-out never misses a business (`NN-8`). A business that texted only from its own number is not touched. Dry runs, blocked texts and team alerts don't count. No switch, module, plan or business status is checked, so suspended and cancelled businesses still record the opt-out. It raises one alert holding only the last 4 digits (`PRV-7`).
  - `inbound_sms_routes` plus `zella_route_inbound_sms_event(p_event_id)`: the Event Router's new handler. It takes the stored event id only. It runs today's `zella_handle_inbound_sms_keyword` for the event's own business, unchanged. When the text went to the shared number and is a STOP word, it also runs the rule. It handles each event once: a second call returns the first result with `repeated: true` (`AUT-3`).
  - Server only (service_role). The new table has row security and no access for signed-in users.
  - md5 version guards, read committed, the `zella_schema_change` lock.
- **`sql/zella_texting_inbound.sql`** (built, not applied): calls the rule instead of keeping its own copy (`ARC-7`). Its guard now requires the new file's exact versions, and its self md5 is updated in the file and its rollback.
- **n8n** (`n8n/src/router-route.js`, then rebuilt): `message.received` texts call `zella_route_inbound_sms_event` with `{ p_event_id }` only. The rebuilt `zella-event-router.json` diff is that one Code node (`AUT-8`).
- **Docs**: ARCHITECTURE (REQ-COM-ISO-07 and a §23.1f row for D-178), SCHEMA_STATUS, MEMORY, DEPLOY_ORDER, TEXTING_SENDER.

## Tests (isolated Postgres only, databases `zt6b_*`, each dropped by exact name)

- `tests/shared_number_stop/run.sh`: **23/23 PASS**. It builds its own database (`zt6b_sns_<pid>`) and drops it on exit. Covers:
  - the gap before the fix, then apply twice;
  - a shared-number STOP opts out A, B (suspended), D (cancelled) and G (no sender recorded), but not C (91 days, or a dry run), E (a team alert) or H (texted only from its own number);
  - texts only; one alert with only the last 4 digits;
  - a second call for the same event changes nothing;
  - an own-number STOP works as today;
  - START, HELP and a normal text give the same result and rows as today's handler;
  - with no "to", or no shared number set, only today's handling runs;
  - bad events are refused, and the rule refuses anything but a STOP word;
  - one STOP list, which today's handler matches word for word;
  - grants and row security;
  - the rollback: IN_USE, twice, keeps opt-outs and routing rows, applies again, drift checks both ways, and removes the table when it is empty.
- `tests/texting_sender/run.sh` with the new file in its chain: **70/70 PASS**. This includes the shared-number STOP cases through `zella_receive_inbound_sms`, which now calls the moved rule.
- `tests/tenant_isolation/suite.sh` (`TEN-15`): **ALL PASSED**. The new `shared_number_stop_test.sql`, routed for Business A, opts out A and B (both texted in 90 days) but never C. Members of any business can't run the router or read its rows. `suite.sh` and `suite/fixture.sql` are byte-identical to #711 and the G4 branch.
- `node n8n/test.mjs`: **479 passed, 0 failed**.
- Not run: the full `tests/security/run.sh` (it uses shared database names). No new UI.

## Production impact

**Not applied. The owner's approval is needed for each step (`NN-4`).** The order is in DEPLOY_ORDER:
1. Apply the SQL file.
2. Then deploy the Event Router.

If the router is deployed first, every inbound text dead-letters.

## Rollback

1. Put the router back.
2. Run `sql/rollback/zella_texting_inbound_rollback.sql`, if that file was applied.
3. Run `sql/rollback/zella_shared_number_stop_rollback.sql`. It refuses with `IN_USE` while another function calls the rule, and with `ROLLBACK_DRIFT` on drift.

Recorded opt-outs are never undone (`NN-8`).

## Known limits (for the reviewer)

- **Fail-safe until F-07:** the event's "to" number still comes from the n8n gateway's request body, behind the shared gateway secret. For a STOP this can only add opt-outs, never remove one. F-07 binds "to" from the provider mapping.
- **One STOP list:** `zella_handle_inbound_sms_keyword` keeps its own copy of the words. Replacing that function is outside this PR (`AGT-3`). A test proves its words match `zella_sms_stop_keyword` exactly.
- **Two opt-out rows for the event's business:** the event's own business gets one opt-out row from today's handler and one from the rule (marked `via: shared_number`). Its state is the same, and both rows are kept as consent history (`PRV-6`).
- **TEN-5:** `inbound_sms_routes.business_id` is copied from the event inside the function. `automation_events` has no `(id, business_id)` key for a composite foreign key.

Rules: `NN-8`, `TEN-3`, `TEN-15`, `ARC-7`, `AUT-3`, `AUT-6`, `AUT-8`, `DB-1` to `DB-4`, `SEC-5` to `SEC-7`, `PRV-7`.

---
_Generated by [Claude Code](https://claude.ai/code)_


___

## **CodeAnt-AI Description**
**Honor shared-number STOPs across businesses**

### What Changed
- A STOP sent to the shared texting number now opts the sender out of service and marketing texts from every business that texted them in the past 90 days. Dry runs, blocked texts, and team alerts do not count.
- The opt-out applies even when a business is suspended or cancelled, and does not affect email or calls. Alerts show only the sender’s last four digits.
- Each inbound event is handled once. STOPs sent to a business’s own number and other messages keep their existing behavior.

### Impact
`✅ Stops texts from every recent business at once`
`✅ Honors STOPs for suspended and cancelled businesses`
`✅ Hides full phone numbers in alerts`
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

