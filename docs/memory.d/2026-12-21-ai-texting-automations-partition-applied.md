# 21 Dec 2026: two-way AI texting, the automations step by plan and the monthly partitions applied (owner approved)

**Database**, with the owner's yes for all three, in this order:
- `zella_ai_texting` (#851, with the #909 fix that accepts `zella_message_only` as `zella_payment_stop_automations` left
  it): pasted by the owner in the Supabase SQL editor (64 KB), so it has no migration log row. Checked read only after:
  all public functions equal to the tested build (1,996, `b4b63b75`); `business_ai_texting` exists; `ai_texting_live`
  is created and false.
- `zella_automation_plan_rules` (#846; migration log 20261221084014). Its own check confirmed every function and the
  `zella_automation_plan_trg` trigger.
- `zella_partition_monthly_1` (migration log 20261221084418), applied last. `audit_logs`, `notifications` and
  `automation_runs` are now partitioned by UTC month, with their rows copied (310 of 310 audit rows; the other two were
  empty). The old tables are kept as `*_pre_partition`; dropping them is a separate, approved step.

After all three: 2,002 public functions (`9247963e`), equal to the build. Switches unchanged: only `payments_live` and
`voice_samples_live` are on.

**Fingerprint.** Which monthly partitions exist depends on the oldest row: production's `audit_logs` has Oct and Nov 2026
partitions, while an empty build starts at the current month. So `sql/live/fingerprint.sql` now leaves out the month
partitions (`<table>_yYYYYmMM`). It still covers their parents, the default partitions and every rule on them. Under that
definition production and the isolated build (icu:und) are equal: 256 groups, 7,866 items, lines `5b7f3fad`. Production
has 80 partitions; the build has 78. `docs/BACKEND_SCHEMA.md` is generated from the build, so it lists the build's months.

**Rehearsed** with `ZPG_COLLATION=icu:und`: ai_texting 133/0, automation_plan_rules 0 failed, partition_monthly_1 all
passed; each applies, re-runs and rolls back exactly in the release rehearsal. That rehearsal also showed the held
`zella_custom_no_minimum` (renewal stack) refusing on the `zella_plan_evaluate_internal` that `zella_ai_texting` changes;
the builder is rebasing it.

**Not done.** The n8n `Zella Voice - AI Text Replies` workflow (imported 16 Dec, off) is older than the repository in two
nodes ("Claim texts" `p_limit` 10 against 1; "Plan reply" not yet dropping the repeated latest text, commit 4d190a15e).
Updating it, still off, needs the owner's yes. The website reading test was stopped before any change: switching
`website_crawl_live` on needs the owner and the partner to approve in the Live switches page (`SECOND_PERSON_REQUIRED`
for the API roles), and the web app isn't hosted. Writing the switch directly as the database owner would bypass that
rule, so it wasn't done.

n8n "Zella Voice - AI Text Replies" (WSy55A0yU3fmk67W) was updated with the owner's yes to match
`n8n/workflows/zella-ai-text-replies.json` on main ("Claim texts" p_limit 1; "Plan reply" code as on main). A read-only
recheck found all 13 nodes, parameters, credential types and connections equal (compared from a saved copy of n8n's
inline answer, not a byte-exact download). It stays off: not published, no active version.
