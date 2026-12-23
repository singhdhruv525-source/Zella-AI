# 20 Dec 2026: group C (recordings, 3 files) applied to production (owner approved)

**Live now.** Ahead of their place in the queue (tested: they apply ahead of the calls group, and every later file except
`zella_payment_stop_writes` still applies after them): `zella_retention_30_days` (migration log 20261220082637, Supabase
connection after a read-only check that the text sent hashed exactly as the file from `begin;`), then
`zella_recording_per_plan` and `zella_business_ai_model`, pasted by the owner into the SQL editor (their deploy steps say
never through the Supabase connection; no log entry). Before and after each file its functions, columns, constraints,
indexes and triggers were compared read only with an isolated build of the same queue: all matched. Retention checked as
its deploy steps say: `retention_days` 30, call recordings 30 days, transcripts 90, cancelled business 30, privacy draft
0.2 added (draft, not published). At the end production and that build had the same text for all 1,853 public functions
(aggregate `625a10f0...`) and the same fingerprint (7,227 items, lines `adeaa6cd...`). Switches unchanged
(`payments_live` and `voice_samples_live` on; `calls_live`, `recording_legal_approved`, `vapi_deletion_live` and
`retention_purge_enabled` off). Production then had no cancelled business, no recordings, 5 calls (none in the last 30
days) and no provider deletions: nothing was deleted or sent. Rows written: archive rows (8), the 3 saved values of
`zella_migration_values`, the empty `recording_disclosure_text_es` setting and the privacy draft 0.2.

**What it changes once calls are live.** While `recording_legal_approved` or `vapi_deletion_live` is off, no business
records and no new call transcript is kept for any business; businesses without a saved greeting hear the approved
opening. The `do_not_record` tool is answered "not available" until `voice-rules` is deployed with the calls group.

**Held back.** `zella_vapi_recording_30_days` refuses before the calls group (`VERSION_MISMATCH` on `calls_view`): it is
written for `zella_call_answered_readers`'s view. Tested: it applies after that group. It goes with group B.

**Before `zella_payment_stop_writes` (#746).** It now also needs `business_ai_models` and `call_recording_optouts`
classified, with group D's three tables.

**Tests.** `business_ai_model` ALL PASSED. `retention_30_days` and `recording_per_plan` start from fixtures that create
dental businesses, which `zella_industry_launch_gate` refuses since 15 Dec (`INDUSTRY_NOT_LAUNCHED`); with every industry
launched in the test database only (a local patch, not committed): retention ALL PASSED, recording 2 failed, both the
French cases: since `zella_plan_limits_closed` (15 Dec) a receptionist speaks only the extra languages its plan includes,
so a Nova business with a French extra records. The tests predate that rule. `tests/lib/live_check.sh`: PASS, 256 of
256 groups, 7,227 items. All on the isolated local test database.
