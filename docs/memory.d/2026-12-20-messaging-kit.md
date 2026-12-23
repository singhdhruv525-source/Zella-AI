# Messaging in the UI Kit (20 Dec 2026)

- Owner's answers: Messaging stays its own page ("go with your recommendatin"), five tabs (Overview, Delivery with texts and
  emails in one list, Templates, Emails to businesses, Consent); the sender settings moved to the Providers page; a customer's
  email address is masked by the database; a sender change needs a reason, recorded.
- Built on `claude/messaging-kit`, which merges #862 (`claude/providers-page`): #862 merges first.
- Database (built, not applied): `sql/zella_admin_email_mask.sql` (the two message reads mask the sender address too; production's
  versions include D-292, `zella_admin_no_caller_numbers.sql`, which production has but `docs/admin/deploy-order.d` still lists as
  pending; the test applies the pending chain first) and `sql/zella_sender_setting_rules.sql` (owner, reason 10 to 500, audit with
  before and after, and a trigger that refuses any other write of `sms_from_number` and `email_from_address`).
  `owner-provision-business` sends those two keys to the new save; deploy it right after the file.
- Still in the old look inside the kit page: Emails to businesses (BusinessEmails.jsx), the contact lookup (ContactLookup.jsx) and
  the template version dialogs (TemplateVersions.jsx). Follow up: rebuild them in the kit.
- Lesson: production and the isolated copy can differ when a file is applied in production but still in deploy-order.d; read the
  production md5 first (read only) and build the copy to match before writing a guard.
