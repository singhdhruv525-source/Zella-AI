# Signup test suites after their files were applied (22 Dec 2026)

- Seven suites went red once their files were in `sql/MANIFEST` (21 and 22 Dec 2026): `self_signup`, `signup_checkout`,
  `signup_checklist`, `signup_approval`, `signup_hold`, `signup_drafts`, `admin_businesses_signups`. Two causes: they
  applied a file the copy of production already had, and the loop "every pending file before mine" stops at the file's
  own name, so once the name left the deploy order it applied every pending file instead.
- Fixed: each builds the state just before its file (`tests/lib/build_live.sh <db> --until <file>`). No check was removed.
- No product bug: `signup_drafts`' behavior checks also pass (116/0, isolated DB) on today's production plus the pending
  `zella_signup_provision`, once its three hours answers are real opening times (words are refused since D-351).
- Lesson: a suite for a migration builds with `--until` its own file from the start; that works before and after applying.
- Still red for the same reason, not signup suites: `support_chat` and `help_assistant_admin`.
