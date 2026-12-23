# 20 Dec 2026: group B (answered calls, recordings, admin phone numbers, call costs) applied, and voice-rules released (owner approved)

**Live now.** Through the Supabase connection, in deploy order, each after a read-only check that the text sent hashed
exactly as the file from `begin;` and that the objects it changes were in the tested "before" state:
`zella_call_answered` (migration log 20261220093917), `zella_call_answered_readers` (20261220094407),
`zella_vapi_recording_30_days` (20261220094645), `zella_admin_no_caller_numbers` (20261220094858) and `zella_call_costs`
(20261220100128). Each was checked read only after against the md5s of an isolated build of the same queue (20, 22, 5,
16 and 38 objects). `calls_view` is `d97d6aaa` (with its `security_barrier` option kept). Production and that build
then had the same text for all 1,867 public functions (aggregate `26f311ba...`) and the same fingerprint (7,287 items,
lines `2f65cb89...`). Archive rows 416 (one more: `zella_reconcile_call`, for the call costs rollback). No business row
written. Switches unchanged: `payments_live` and `voice_samples_live` on, the other 16 off (`calls_live`,
`recording_legal_approved`, `vapi_deletion_live` and `retention_purge_enabled` among them).

For `zella_call_costs`, the first typed copy differed from the file by one bracket: the read-only text check caught it
before anything ran, and the corrected copy matched.

**Edge function.** Then the owner deployed `voice-rules` (v18) from `main` `a531040e8` with the Supabase CLI
(`--use-api`). Read only after: all 9 deployed files equal the files of that commit. It sends whether the caller spoke
(`zella_record_inbound_call`'s 13 argument version), records each call's cost, and answers the `do_not_record` tool.
Before (rollback): v17, commit `03ad42b3e`/`6dce506d5`; its exact files were kept outside the repository.

**Not done yet, on purpose.** The n8n "Zella Voice - Call Results" workflow is inactive, so its import waits until calls
go live. The test calls in the answered-call deploy steps wait for `calls_live` (no real calls are placed today).

**Tests** (isolated local test database): `admin_no_caller_numbers` ALL PASSED; `call_costs` and
`vapi_recording_30_days` ALL PASSED, with `zella_payment_stop_writes` skipped locally (it waits for the owner's #746
decision on the new tables); `call_answered` passed except one check whose fixture depended on the time of day, fixed by
the PR session in #868; deno `voice-rules` 64 passed, 0 failed at `a531040e8`; `tests/lib/live_check.sh` PASS, 256 of
256 groups, 7,287 items.
