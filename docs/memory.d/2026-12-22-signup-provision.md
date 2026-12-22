# Signup setting up after approval (22 Dec 2026)

- Built, not applied: `sql/zella_signup_provision.sql` (D-351), the runner over `signup_provision_jobs`, and the Setting up
  card on the admin signup page. Tests: `tests/signup_provision/run.sh` 41/0 (isolated DB); the release rehearsal passes.
- Checked read only in production (Supabase connector, 22 Dec 2026): the setup saves, `zella_assistant_mark_wanted`,
  `zella_number_order_request`, `zella_platform_alert`, `zella_admin_can` and `zella_create_business_draft` exist;
  `signup_applications` and `signup_provision_jobs` exist with no rows; the drafts file is not applied; the switches
  `number_orders_enabled`, `dedicated_receptionist_live`, `email_live`, `self_signup_live` are off.
- Lesson: the same result as Create Business was proven by building both businesses from the same answers and comparing
  every business table's rows; the only difference found was the per-business inbound email token, which is random.
- Open for the owner (D-351): free text hours, who approves the number, the applicant's seat, the actor of an automatic
  approval.
