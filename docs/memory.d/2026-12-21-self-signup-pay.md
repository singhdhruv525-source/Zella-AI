# 21 Dec 2026: self sign-up part 3, payment (built, not applied)

- The owner approved building step 3 (payment) after the provisioning mock-ups ("everything else looks good").
- Stripe path, decided from Stripe's docs through the Stripe connector (read only): a Checkout Session in subscription
  mode with the setup fee as a one time line, in our page (`ui_mode` custom on our pinned API version; "elements" in
  newer ones), with the Payment Element and Express Checkout on the same session. It reuses the applied onboarding
  chain; the only applied function changed is the first invoice's binding, which now accepts the sign-up's add-on lines.
- Paid only from Stripe's verified first invoice (a trigger moves the application to paid); session completed is not paid.
- The card picture shows only the brand, the name typed and dots; the last 4 come from the server after payment.
- Lesson: in a test that calls a volatile function inside a WHERE clause, the rows it inserts aren't visible to that
  same statement's scan; call it first, then read.
- Open: the owner's message that the AI model is chosen by an admin when reviewing each sign-up belongs to the admin
  review part (step 5), not here.
