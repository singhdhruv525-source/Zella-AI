# 15 Dec 2026: the deploy queue repaired (built, nothing applied)

**What happened.** The owner asked to deploy. Production was read (read only, Supabase): its 1,781 public functions,
`calls_view`, its tables and its last migration (`zella_email_action_buttons`, 13 Dec) equal the isolated copy built
from `sql/baseline` plus `sql/MANIFEST`. On that copy, 20 of the 51 pending files of `docs/admin/deploy-order.d/`
refused (VERSION_MISMATCH): each pinned the version of a function that a file applied later (or earlier in the same
queue) had changed since. Applying them as written would have failed, and where a whole function is replaced, it
would have dropped live rules.

**What changed (each file's guard and body rebased onto production's current version, three-way, nothing live lost):**

- `zella_plan_limits_closed`: `zella_entitlement_allows` keeps `zella_usage_month`'s business month;
  `zella_plan_limit_state` counts the same month. `zella_extra_number_capacity`'s guard follows.
- `zella_business_clock`: approvals and performance review rebased (production's text had lost comments only);
  `zella_brain_context` is kept as production has it (it already reads closures on the business's own date,
  `zella_closures_local_day`); the brand wording ("Zella Voice") was already in this file's versions.
- `zella_ai_dates`: `zella_brain_prompt` keeps the live payment card rule (`zella_no_card_details`, NN-9), which the
  old version would have removed.
- `zella_email_emergency_ack`: `zella_claim_platform_emails` keeps the live "don't send old ones" rule (emails queued
  before email was switched on finish as dry runs); its dependency on `zella_emergency_ack_check` accepts the live one.
- `zella_owner_dates`, `zella_date_cosmetics`: guards follow production (`zella_resend_invitation` now returns before
  changing anything, D-199; the date change below that is kept, unused).
- `zella_pack_90_days`: the pack text change now targets `zella_billing_overview_v1`, the body that
  `zella_billing_overview` wraps since `zella_billing_tab_reads`.
- `zella_payment_stop_writes`: the existing list may carry the two step sign in policy `zella_mfa_policy_gap` added;
  the 45 tables made since the file was written are decided by its own rules (D-124): 14 business data (guarded);
  15 paying and billing, 11 written by the server or backups, 2 Zella Voice platform data, the texting pause (an
  opt-out, never refused) and ownership transfers and support access (leaving and support) are not guarded. These
  are Claude's calls by those rules, listed in the file for the owner to check.
- `zella_money_dates`: `zella_call_gate` keeps the live payment stop forwarding; the four billing email functions are
  rebuilt on production's text (which already used the business's date, without the time) with this file's F3 words:
  trial end and renewal with the time and zone, an invoice period across New Year with both years, a pack receipt on
  the day it was paid; the pack payment keeps the live 90 day end and the "no link" check, and its notice date is in
  the business's own time zone.
- `zella_vapi_recording_30_days`: its `calls_view` guard follows `zella_call_answered_readers` (earlier in the queue).

**Held (skip: with the reason in each order file):** `zella_email_industry_updates` and `zella_email_safety_lines`
need `zella_admin_industries` (claude/industries-backend, not merged); `zella_email_read_only` needs
`zella_billing_read_only` (claude/business-manage-backend, not merged). `zella_invitation_resend_authorization` was
superseded (production's `zella_staff_invite_resend` already enforces the same role policy) and is retired (owner, 15 Dec
2026): its file, rollback, order file and suite are removed, and so are its two blocks in date cosmetics' rollback, which
could not be reached. `tests/invite_emails_switch` reads it from main's last commit that had it.

**Proof:** local, isolated copy only (QA-1): every remaining file applies in deploy order
(`tests/release_rehearsal/run.sh`). Production is unchanged; each batch still needs the owner's approval (NN-4).

**Found and fixed (owner, "fix it"):** three functions live since 13 Dec (`zella_business_email_send`:
`zella_business_email_mailbox_link_issue`, `zella_business_email_pending_domains_run`, `zella_business_email_status`)
wrote dates as "15 Dec 2026", not the American style (AA27). New `sql/zella_business_email_dates.sql` (last in the
queue, built, not applied) writes "Dec 15, 2026"; `tests/business_email_dates`, and `tests/datetime` on the whole queue.

**Suites:** the per-file suites that pinned old states now build production plus the pending files before their file
(`tests/lib/pending_until.sh`); checks production now refuses earlier or more strictly accept that refusal, with the
state unchanged, each explained in a comment. No check was removed except order guards whose prerequisite is now in
production (unreachable there), each replaced by a drift check.

**Lesson:** a file that pins a whole function's md5 goes stale as soon as another file changing that function is
applied first. Before a deploy, rehearse the whole queue on a fresh copy of production, never file by file.

**Owner decisions on the review (15 Dec 2026, "yes" to both as recommended):**

- `zella_invitation_resend_authorization` is retired (see above).
- `zella_claim_platform_emails` (`sql/zella_email_emergency_ack.sql`): an email still sending from an earlier live period
  (claimed before email was last switched on, never answered) finishes as a dry run ("Sending was not confirmed before
  email was switched off") and is never handed over again, like "don't send old ones" (4 Dec). One claimed in the
  current live period is still tried again. Test: `tests/waiting_emails` (failed before, 141 passed after).
