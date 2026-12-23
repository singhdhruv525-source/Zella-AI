# 23 Dec 2026: calls and social replies with no answer, and kept OAuth sign ins, applied, and voice-rules v26 and owner-provision-business v44 deployed (owner approved, #951)

Two database files went in through the migration log, from main `3c0704000`:
1. `zella_send_unknown` (20261223142800).
2. `zella_oauth_token_rotation` (20261223144033).

**Rehearsed first:**
- All pending files together: rollbacks exact, security suite 101.
- The two without `zella_billing_stop_words`: it still applies cleanly after them, and stays held for `payment_stop_live`.

**Read only before:**
- Public functions 2257 `951f9980`.
- `calls_live`, `sms_live` and `email_live` off.
- 0 active integrations.

**Read only after:**
- Public functions 2264 `4f007bb8`, then 2266 `9c21ea9b`, each equal to the isolated build.
- The fingerprint is 256 groups and 8,596 items, equal to the isolated build. `tests/lib/live_check.sh` passes.

**Edge functions:** deployed by the owner from `3c0704000` at 15:56 UTC. verify_jwt is false on both.
- voice-rules v26: all 9 files md5-equal to git, `_shared/vapi-call-events.js` included. Its tests passed 65 of 65 (local).
- owner-provision-business v44: all 51 files md5-equal to git.

The first attempts didn't land. The owner asked for the exact command, and the step-by-step run worked.

**Lifted on the database side:** N1, a call with no answer is never dialled twice. A held one goes to a person.

**Still to do:**
- The n8n content updates for #950, #951 and #968 together, kept unpublished.
- Before `calls_live`: one approved test call to our own phone, then check that Vapi lists it with our id.
- Before any Outlook connection: the separate real-account check in the deploy steps.

**Lesson:** give the owner the deploy command as numbered steps (open the terminal, go to the folder, paste one line, wait for the prompt, paste the output). "Done" sent before the command finishes has been read as a failed deploy five times.
