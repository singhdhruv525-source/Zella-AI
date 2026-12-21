# 21 Dec 2026: self sign-up part 3, payment (built, not applied)

- The owner approved building step 3 (payment) after the provisioning mock-ups ("everything else looks good").
- Stripe path, decided from Stripe's docs through the Stripe connector (read only): a Checkout Session in subscription
  mode with the setup fee as a one time line, in our page (`ui_mode` custom on our pinned API version; "elements" in
  newer ones), with the Payment Element and Express Checkout on the same session. It reuses the applied onboarding
  chain; the only applied function changed is the first invoice's binding, which now accepts the sign-up's add-on lines.
- Paid only from Stripe's verified first invoice (a trigger moves the application to paid); session completed is not paid.
- The card picture shows only the brand, the name typed and dots; the last 4 come from the server after payment.
- Owner, 21 Dec 2026, on the page's order: "I agree" and the whole Automatic payment section never at the top. Now:
  the total first (a read only preview, `zella_signup_checkout_preview`), then how to pay with the card picture on the
  left (a phone: above) and the wallets and card form on its right, then Automatic payment with "I agree", then Pay.
  The start checks the total shown and refuses `PRICE_CHANGED` with the new quote.
- Constraint learnt: a Checkout Session's Payment Element can't exist before the session, and the agreement is
  recorded when the session is made (D-329), so the payment area opens when "I agree" is ticked. The alternative (open
  the form on arrival, record the agreement at Pay) changes the consent order and is the owner's call.
- "Name on card" stays on the card picture only: Stripe's confirm takes a name with a full billing address; recheck in
  test mode.
- Lesson: in a test that calls a volatile function inside a WHERE clause, the rows it inserts aren't visible to that
  same statement's scan; call it first, then read.
- Open: the owner's message that the AI model is chosen by an admin when reviewing each sign-up belongs to the admin
  review part (step 5), not here.
