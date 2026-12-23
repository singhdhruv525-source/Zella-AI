# One business's page: the owner's 20 Dec 2026 additions on the kit page (#816)

The business page was already rebuilt in the UI Kit (#816, its own owner-approved mock-up). The owner approved a new
mock-up on 20 Dec 2026 (`web/src/dev/KitBusinessPage.jsx`, on #885); #816 stays the page and these decisions were
added to it:

- **Layout:** the Businesses list opens one business; its header card sits on top and the tabs run across the top
  under it, in one row (as #816 already does). The groups (Run it, Set up, Money) show only as thin lines between tabs.
- **Support into Activity:** support tickets joined Activity as one "Activity and support" tab. The old
  `/businesses/<id>/support` address opens it and is put right. Without `audit.view` the tab shows the tickets only.
- **One active owner per business:** the database refuses a second active owner on every path
  (`sql/zella_one_active_owner.sql`, `ONE_OWNER_ONLY`, checked at commit so an ownership transfer still works). Built,
  not applied. Production has one test business with two active owners (read 20 Dec 2026); the file keeps them, and
  fixing it needs the owner's approval through the deploy session.
- **Plan change owner only (D-290):** the Billing tab has no admin "Change plan" or "Choose a plan" (the setup step
  buttons are gone); before a subscription it says the plan is chosen in setup. The phone path stays (the owner calls
  Zella Voice and is verified by a code). The server already refuses an admin plan save once a Stripe subscription
  exists (`STRIPE_PLAN_MANAGED`), so no server change was needed.

Lessons: a deferred constraint trigger is the way to enforce "at most one" across a swap made in two statements; a
`::regprocedure` cast in a guard is resolved even when the `to_regprocedure(...) is not null` before it is false, so
guards use `pg_get_functiondef(to_regprocedure(...))`. Before building a page, check the open pull requests for one
that already rebuilt it (#885 duplicated #816).
