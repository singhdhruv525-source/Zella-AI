# 23 Dec 2026: the minutes shown are the minutes charged (audit R5)

- **Charging was right, the screens were not.** `zella_billing_charge_call` follows REQ-BIL-14 from the real seconds. The Calling usage
  page and other totals used a second rule, the setting `call_usage_policy` (production: to the second, nothing left out). Nobody was
  affected: production had no usage record.
- Built, **not applied**: `zella_usage_as_charged`, `zella_checkin_ends_reminders`, `zella_ledgers_append_only`, `zella_followup_cancel_roles`.
- **Lesson:** a number a person sees comes from the row that moved the money, never from a second calculation of it.
- **Lesson:** production can be ahead of `sql/MANIFEST` between a deploy and the pull request that records it. Compare the function's md5
  on production (read only) before writing a guard, and build a pending file's suite on the pending files before it
  (`tests/lib/pending_cycle.sh` does).
