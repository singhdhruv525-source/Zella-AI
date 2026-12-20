# One business's page in the UI Kit (20 Dec 2026)

Owner decisions on the mock-up (`web/src/dev/KitBusinessPage.jsx`), all approved 20 Dec 2026:

- **Layout:** the Businesses list opens one business; its header card sits on top and the tabs run across the top
  under it, in one row (not a side menu). Groups (Run it, Set up, Money) show only as thin lines between tabs.
- **Support into Activity:** support tickets joined Activity as one "Activity and support" tab, so 10 tabs. The old
  `/businesses/<id>/support` address opens it and is put right. Without `audit.view` the tab shows the tickets only.
- **One active owner per business:** the database refuses a second active owner on every path
  (`sql/zella_one_active_owner.sql`, `ONE_OWNER_ONLY`, checked at commit so an ownership transfer still works). Built,
  not applied. Production has one test business with two active owners (read 20 Dec 2026); the file keeps them, and
  fixing it needs the owner's approval through the deploy session.
- **Plan change owner only (D-290):** the Billing tab has no admin "Change plan" (the setup step button is gone).
  The phone path stays (the owner calls Zella Voice and is verified by a code), labelled "Change plan by phone". The
  server already refuses an admin plan save once a Stripe subscription exists (`STRIPE_PLAN_MANAGED`), so no server
  change was needed.

Lessons: a deferred constraint trigger is the way to enforce "at most one" across a swap made in two statements; a
`::regprocedure` cast in a guard is resolved even when the `to_regprocedure(...) is not null` before it is false, so
guards use `pg_get_functiondef(to_regprocedure(...))`.
