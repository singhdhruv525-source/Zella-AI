## What this is

Five live risks from `docs/admin/ADMIN_GAPS.md` (#1, #3, #7, #8, #10). Each test failed on today's code (`BEFORE=1`) and passes now. Stacked on `claude/admin-verification-desk`.

| Fix | File | Checks (failing before) |
|---|---|---|
| **Closed days by the business's own date.** The receptionist no longer tells callers a closed business is open after 7 p.m. Eastern (DB-10) | `sql/zella_closures_local_day.sql` | 17 (11) |
| **No self-verification.** The uploader can't decide their own document (SECOND_PERSON_REQUIRED), on the desk and on the old path. Regulated industries need a second, different verifier (B3); the desk says "First approval recorded" | `sql/zella_document_second_person.sql` | 26 (18) |
| **Launch gate.** Only launched industries, or pilot industries for a business marked as a pilot, can be used. Healthcare and dental stay closed (BIZ-8, L6) | `sql/zella_industry_launch_gate.sql` | 37 (22) |
| **US numbers only for transfer and fallback.** International, non-US +1 and premium (900, 976) numbers are refused; the setup wizard checks the same rule early. Existing rows are untouched (D3) | `sql/zella_transfer_numbers_us.sql` | 43 (34) |
| **Honest numbers.** "Not enough calls" instead of 100%; the routing check says how many receptionists it checked; Sent counts only provider-accepted messages; the bell counts with a count query | `sql/zella_honest_numbers.sql` + web | 13 (6) + 4 web |

Every file has an md5 guard, is safe to run twice and has an exact rollback. All five were applied in order and rolled back; the functions, triggers and columns came back identical. The launch gate is compatible with the industries PR (#170) in either order.

## Tests

- **Edge:** 242 of 242 in owner-provision-business, 22 of 22 in `_shared`; `check.sh` clean.
- **Web:** lint passes, catalog drift is clean, the build passes, and every node test passes.

## Owner decisions before applying

- **Launch gate:** every industry starts not launched, so business creation is refused until the owner launches industries. Decide which industries launch when this is applied.
- **Transfer numbers:**
  - Applying prints how many existing transfer and fallback numbers would now fail. The header has a read-only query to list them.
  - Still open: the on-call phone, numbers saved before the rule (still used at call time), and `zella_normalize_e164` silently turning "+33 12345678" into a US number.
- **Verification test:** `tests/admin_documents` verifies a dental document with one admin. Once this is applied on top, that test must expect the regulated second verifier; it gets updated in the same release.

## Not built

- The 1-business-day alert for regulated document reviews.
- Pilot creation in the create screen.

## Production

Nothing was applied or deployed.

## Update: owner decisions L7 and L8

- **L7:** applying the launch gate launches 22 industries by stable key, with an audit row each, skipping any launch state already set. The 6 regulated industries stay not launched: legal, financial services, insurance and childcare wait for legal review; healthcare and dental wait for HIPAA. The rollback undoes exactly those launches.
- **L8:** `zella_normalize_e164` accepts valid US numbers only, so "+33 12345678" is refused, never read as +1 331 234 5678 (10 checks failed before).
  - All 9 callers were checked. Save paths refuse with a worded code.
  - **Owner:** a saved non-US transfer number stops working at call time. The caller hears "I can't connect you", and the AI takes a message.
- **Checks:** 5 database suites, 154 checks; apply and rollback leave everything identical; lint, catalog drift, build, node tests, `check.sh` and edge (242) pass.
- The launch gate decision above is now settled. `tests/admin_documents` doesn't need changing: it applies only its own file.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
