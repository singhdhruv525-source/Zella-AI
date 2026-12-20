# The one-at-a-time schema lock in the last 4 pending files (20 Dec 2026)

**What changed:** #742 (12 Dec) added the `zella_schema_change` lock to about 100 pending files. Most of those are applied
now, and an applied migration is never edited, so the owner closed it. On main, only 4 pending files and their rollbacks
still lacked the lock. Each now refuses to run outside read committed (`ISOLATION_REQUIRED`) and takes the lock right
after `begin`, as `docs/admin/DEPLOY_ORDER.md` ("One schema change at a time") requires:

- `zella_stripe_plan_guard`
- `zella_email_industry_updates`
- `zella_email_read_only`
- `zella_email_safety_lines`

No function body changes, so no md5 changes.

## Checks

These ran on the isolated test database.

- `waiting_emails`: 141 passed, 0 failed, both before and after.
- `plan_step_guard`: 156 passed, with the same 2 failures before and after. They come from its own setup step, which
  applies `zella_admin_plans_page.sql` first. They are not caused by this change.
