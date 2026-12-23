# Add-ons paid for at sign-up switch on (22 Dec 2026)

- **Found with audit S1:** sign-up charged for add-ons at once and at every renewal, but nothing wrote them to `business_addons`, so
  the customer paid and got nothing, and nobody could stop the charge. No customer was affected: 0 sign-ups (read only, 22 Dec 2026).
- **Fixed** in `sql/zella_signup_addons_recorded.sql` (built, not applied): recorded once at the capture; stopping one is confirmed by Stripe
  before our record ends. Design: `docs/PAYMENTS_ARCHITECTURE.md` §6.1a.
- **Apply it before `self_signup_live` is turned on.**
- **Open:** owners have no screen to add or stop an add-on (a mock-up first). An extra phone number paid for at sign-up raises the
  limit, but no number is ordered for it.
- **Lesson:** a price on the bill and the thing it buys are two records. Test the thing, not only the charge.
