# 20 Dec 2026: #683 (payment stop R12e) rebuilt on production's state

- Branch `claude/payment-stop-banner-v2`, on the #682 rebuild (`claude/payment-stop-automations-v2`).
- The SQL (`sql/zella_payment_stop_notice.sql`) needed no change: production's `zella_payment_stop`, `zella_notify`,
  `subscriptions`, `business_members` and `staff_notifications` match what #683 was written against, and the table,
  index, function and job name are free. Only the header and the test changed: since #683, production records an
  urgent text as a dry run (`sms_live_off`) while texting is off, so the test accepts that for a person with text
  alerts on.
- The CRM banner is now the owner's UI Kit (Alert, Button), with the same words and rules: owner Pay now (D-271),
  admin told an owner pays, manager, staff and viewer a short notice without money words, a failed read keeps the
  last answer marked out of date, unknown claims nothing.
- Main's CRM changed since #683 (the inbox's chip selects and More menu, the server paged Customers page): the read
  only rules were ported onto the new controls and the source-reading tests rewritten for them, checking the same things.
- Lesson: check the CRM files a rebuilt PR touches against main first; most conflicts were in pages redesigned since.
