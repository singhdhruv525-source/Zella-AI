# 20 Dec 2026: the dedicated receptionist files (#772) rebuilt on today's production

**What changed in production since 9 Dec (read only, Supabase, selects only).**
- `zella_brain_prompt` is `dce2e878` (it was `291dd344`). `sql/zella_ai_dates.sql` (15 Dec, recorded) added a TODAY
  section between the base and the live notices: the business's own date and time. It changes every minute.
- 15 files that `docs/admin/deploy-order.d/` still lists as pending are applied in production. Every new object of
  each one is there:
  - `zella_call_attempts_cap`, `zella_export_no_model`, `zella_continue_plan_link`, `zella_plan_change_on_effect`,
    `zella_owner_plan_change`, `zella_plan_limits_upgrade_now`;
  - `zella_call_answered`, `zella_call_answered_readers`, `zella_retention_30_days`, `zella_vapi_recording_30_days`,
    `zella_admin_no_caller_numbers`, `zella_call_costs`;
  - `zella_recording_per_plan`, `zella_business_ai_model`, `zella_industry_owner_controls`.

  The records gap is open: these files are not in `sql/MANIFEST`, and their rows are not in `docs/SCHEMA_STATUS.md`.
  This branch does not close it. That belongs to the pull request that records the deploy.
- With those 15 files applied on the recorded copy (`tests/lib/build_live.sh`), the copy matches production read only:
  - every public function definition (1,903);
  - every public constraint and column (md5 of the sorted lists).
- `zella_recording_per_plan` replaced `provider_deletions_reason_check` with two more reasons (`caller_opt_out`,
  `opening_not_finished`). `zella_assistant_config` is now `6d603e06`: it adds the language switch prompt and
  `do_not_record`.

**What failed.**
- On the recorded copy, `tests/dedicated_receptionist_calls` failed 17 checks. The prompt no longer split, because
  TODAY sat where the notices were expected.
- On production's real state, every suite that applies `sql/zella_provider_deletions_assistant.sql` stopped at setup
  with `VERSION_MISMATCH`, because that file expected the old three reasons.

**The rebuild (no applied migration edited; none of these files is in `sql/MANIFEST`).**
- `zella_assistant_parts` takes TODAY out as a third Liquid variable, `{{ zella_today }}`, right before
  `{{ zella_notices }}`.
  - TODAY is read from the prompt itself: its fixed first words, one line, and its fixed last line. It is never built
    again, so a minute that turns between two reads can't break the split.
  - The function's md5 is `91417402` -> `a97ce890`.
  - Unchanged: `zella_assistant_raw` (`d7ac0c20`), `zella_assistant_saved_answer` (`a06d55f7`),
    `zella_assistant_desired` (`23980fb8`) and `zella_assistant_for_call` (production's `86d2f66d` -> `e4ca56fd`).
  - The spec (§5.2) already named `{{ zella_today }}`.
- `zella_provider_deletions_assistant` (with its validate file and both rollbacks) now takes production's five reasons
  and adds `orphan`. Its deploy-order file gains `after: zella_recording_per_plan`.
  `zella_dedicated_receptionist_calls` gains `after: zella_ai_dates`.
- Production's applied but unrecorded files are applied in the tests by `tests/lib/applied_unrecorded.sh`:
  - it runs after the build in every #772 suite and in `tests/tenant_isolation/suite.sh`;
  - it skips a file once that file is in `sql/MANIFEST`, so it empties itself as the records catch up.

**Lesson.** A built but unapplied file that pins production's versions goes stale as soon as other work is applied.
The records gap hid it: the recorded copy still passed. Before calling a long-open migration ready, compare the copy
with production read only, function by function.
