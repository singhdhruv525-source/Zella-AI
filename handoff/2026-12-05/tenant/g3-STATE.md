# G3 engineer state (tenant isolation, server writer links) - ON HOLD
Boss: tenant isolation specialist af24eecbb856c99cf. HOLD (owner): no PR opens until batch #709-#715 is READY; main
says when. Then open PR A, then F-17 (plan approved), then PR B (plan approved).
Worktree: scratchpad/tenant/g3, branch claude/tenant-g3-writer-links PUSHED, head 3aa64991, NO PR. Base main 812766f6
(merge origin/main before opening; recheck md5 guards: zella_tenant_link_guard e192ecafa46d8ce2f96e9a77571e92ba prod,
cfa36997455dacb14dd7381b0a36bee5 this file).
PR body ready: scratchpad/tenant/g3-prbody.md (open with gh api REST, base main, ready).
Tests: tests/tenant_writer_links/run.sh 20/20; tests/tenant_isolation/suite.sh ALL PASSED; proof F-02/04/09/15/16 PASS;
security suite via scratchpad/tenant/zt3_secrun.sh (prefix zt3_sec_; never run tests/security/run.sh directly):
57 PASS lines, 2 restore failures from concurrency re-run alone PASS (zt3_secrun2.sh).
suite.sh + suite/fixture.sql are byte-identical copies from claude/tenant-record-suggestion.
F-17 plan (approved): zella_report_call_failure keeps p_phone when no call row matched; links call only if same
business; one needs_human callback; mismatch recorded via REC (PR #712) if merged else named gap; no phone and no call:
platform alert call_failure_unreachable (no number, IDs or name in text); owner notice "Zella Voice has queued callbacks
for them." only when queued, else truthful line; message a25173e52384adc60 about #710's pinned test.
PR B (approved): appointment_confirmation_codes.appointment_id, followup_tasks.appointment_id+call_id,
waitlist_entries.offered_staff_id+appointment_id, table_events.table_id+appointment_id, social_flows.conversation_id,
usage_processing_issues.call_id, crm_record_events.record_id; guard kinds already exist; restaurant_tables is not in the
security suite's baseline (use the three business suite / build_live). Parent indexes on hot tables, NOWAIT locks.
No databases of mine left (zt3_* dropped).
