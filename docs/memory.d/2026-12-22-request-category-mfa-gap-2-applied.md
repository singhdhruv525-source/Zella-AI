# 22 Dec 2026: the help request fix and the two step sign in rule on 31 tables applied (owner approved, #946 and #945)

Both were applied through the migration log:
1. `zella_business_request_category` (20261222150814).
2. `zella_mfa_policy_gap_2` (20261222150925).

They were rehearsed together, with and without `zella_billing_stop_words`, which still applies cleanly after them.
Their own tests passed: 32 of 32 and 58 of 58.

**The help request fix:** a business's question, problem, feature idea or feedback from CRM Settings, Help and support
was refused in production from 21 Dec 2026 (the fixed category list), and no ticket was lost. These requests are now
stored as `other`, and what was asked stays in `metadata.kind`. Public functions are now 2179 `f3d6899b`, and the
replaced function is archived.

**The two step sign in rule:** `zella_mfa_required` went from 306 to 337 policies. An active Zella Voice admin, or a
person who set up an authenticator and signed in without the code, can no longer read `support_chats`,
`support_chat_messages` or `signup_applications` directly or through Realtime. Businesses without an authenticator are
unaffected.

At apply time there were 2 active platform admins, and 1 had a verified authenticator. The other needs one before using
the help chat or any admin read.

**Checked read only after:** the fingerprint is 256 groups and 8,342 items, equal to the isolated build, and
`tests/lib/live_check.sh` passes.

**Still to prove:** live help-chat updates for an admin signed in with the code, a real Realtime check once the admin is
hosted.
