# Two step sign in: 31 tables made without the policy (audit Q1, 22 Dec 2026)

- Tables made since 12 Dec lack `zella_mfa_required`. Three can be read without the code on paths that skip the API's
  request check: `support_chats`, `support_chat_messages` (both in Realtime's publication) and `signup_applications`.
  Production had no such rows. Fix built, not applied: `sql/zella_mfa_policy_gap_2.sql`. Details:
  `docs/admin/MFA_POLICY_GAP.md`.
- **Lesson:** a guard that checks the state around its own migration can't see later files. `tests/mfa_policy_gap/guard.sh`
  checks production's copy plus every pending file. Run it whenever a file makes a table, and put the policy in that file.
- **Lesson:** "the same answer before and after" proves nothing if every answer is an error. The suite first checks that
  the baseline answers are real.
