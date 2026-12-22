# Signup setting up after approval (22 Dec 2026)

- Built, not applied: `sql/zella_signup_provision.sql` (D-351), the runner over `signup_provision_jobs`, and the Setting up
  card on the admin signup page. Tests: `tests/signup_provision/run.sh` 79/0 (isolated DB); the release rehearsal passes.
- Checked read only in production (Supabase connector, 22 Dec 2026): the setup saves, `zella_assistant_mark_wanted`,
  `zella_number_order_request`, `zella_platform_alert`, `zella_admin_can` and `zella_create_business_draft` exist;
  `signup_applications` and `signup_provision_jobs` exist with no rows; the drafts file is not applied; the switches
  `number_orders_enabled`, `dedicated_receptionist_live`, `email_live`, `self_signup_live` are off.
- Lesson: the same result as Create Business was proven by building both businesses from the same answers and comparing
  every business table's rows; the only difference found was the per-business inbound email token, which is random.
- The owner answered (22 Dec 2026, D-351): the hours card is Create Business's day picker; the signup's approval buys the
  number (once number buying is on); the applicant's account is the owner at once; automations are on from the start.
  Built the same day: `zella_signup_week_problem`, `zella_signup_teach_save` (replaced), `zella_signup_automation_inputs`,
  `zella_signup_owner_seat`, `zella_signup_number_order`; web `HoursDays.jsx` reuses the wizard's `DayRow`.
- Lesson: Create Business's automations are built in the edge function (`automationStandard`) from the web's industry
  defaults, so the database can't call them; the rows are held as data in the SQL and a Deno test
  (`signup_automation_defaults_test.ts`) fails if either side changes without the other.
- Still to build: the number worker that finds a number in the area code and calls `zella_signup_number_order`.
- Still open for the owner: who an automatic approval acts as (the owner who switched it on, as built).
- Checked read only in production (22 Dec 2026): `zella_signup_teach_save` is `8122306f…`, the version this file replaces;
  the number order, plan pack and automations saves this file calls exist.
