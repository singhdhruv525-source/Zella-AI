# 25 Dec 2026: Google profile sign-in, message suggestions, shared-number opt-outs (owner approved)

The owner chose "Google sign-in chain". Five database files went into production, rehearsed on main `93934c76b`:
1. `zella_google_profile_sign_in`, pasted by the owner.
2. `zella_google_profile_token_kept`, migration log 20261225124629.
3. `zella_message_suggestions`, pasted by the owner.
4. `zella_export_admin_reasons`, migration log 20261225125359.
5. `zella_shared_opt_outs`, migration log 20261225125521.

**The first try of file 1 was refused** by its own check and changed nothing. The check named `vault.create_secret(text,text,text)`, while production's Vault has
`vault.create_secret(text,text,text,uuid)`, whose fourth argument has a default. The isolated baseline's Vault stand-in had the old signature, so the rehearsal
passed. #1022 fixed both the check and the stand-in. Lesson: an isolated copy's stand-in for a Supabase extension must have production's signatures,
read from production's catalog before a file depends on one.

**Read only before:**
- 0 old typed-in Google links, so no owner alert went out.
- 0 shared locations and 0 approved replies waiting.
- `reviews_live` off.
- 0 unfiled inbound texts.
- postgres, the applying role, has SELECT on `vault.decrypted_secrets`, SELECT and DELETE on `vault.secrets`, and owns the public functions.
- `supautils.policy_grants` lets postgres manage policies on `storage.objects`.

**Rehearsed first:**
- `tests/release_rehearsal/run.sh --keep-going`: 97 checks passed, 0 failed, on a baseline with production's Vault signature.
- The five alone: each applied twice with the same result, and the rollbacks in reverse brought back production exactly.
- google-profile tests: 82 passed, 0 failed.

**After each file:** each equalled the isolated build, and the checks in the deploy steps held:
- 11 functions archived.
- `text_suggestions_live` false, the kick trigger disabled, and the job inactive.
- The export list marks `staff_invitation_admin_reasons` as internal.
- `zella_can_contact` at `e36f0d64`.

At the end:
- Public functions 2494 `1c7897c9`.
- Fingerprint 256 groups and 9,025 items (`963a1713`).
- `tests/lib/live_check.sh` passes.

**Edge function:** the owner deployed google-profile v1 from `93934c76b` (gateway sign-in check off, as `web/supabase/config.toml` says). All 7 deployed files
equal that commit, compared by md5 (read only). It answers `provider_not_configured` until the owner sets up the Google Cloud client and its secrets
(owner only, never an agent).

**Still to do, each with its own approval:**
- The Review Replies workflow update in n8n, kept unpublished (part 3).
- The Reviews page with the web build (part 4).
- `reviews_live` stays off.
- Text Suggestions: its n8n workflow and switch, after the AI evaluation set covers suggestions.
- Builder: `tests/payment_stop_writes/run.sh` still names `text_suggestion_jobs` nowhere and keeps `zella_payment_stop_call_attempts` as pending in `ZLIVE_PENDING`; both are now live.

No switch changed.
