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
- Constraint learnt: a Checkout Session's Payment Element can't exist before the session. Decided the same day ("not
  looking organised"; the builder's recommendation): the session and the form open on arrival with no agreement, and
  the agreement is recorded at Pay, before Stripe's confirm (`zella_signup_checkout_agree`). The server never makes a
  sign-up paid without it: paid at Stripe with no agreement is held for review and the owners are alerted. The page
  follows the UI Kit's checkout: one Payment card on the left, a sticky summary with Pay on the right, Pay in a bottom
  bar on a phone.
- "Name on card" stays on the card picture only: Stripe's confirm takes a name with a full billing address; recheck in
  test mode.
- Lesson: in a test that calls a volatile function inside a WHERE clause, the rows it inserts aren't visible to that
  same statement's scan; call it first, then read.
- Open: the owner's message that the AI model is chosen by an admin when reviewing each sign-up belongs to the admin
  review part (step 5), not here.
- CodeAnt on #922, round 2 (21 Dec): the checks running out move to "unconfirmed" with Check again (never a new checkout); Stripe's slots stay laid out with the skeleton over them; Pay is focusable with aria-disabled and says why; a refused expiry fails an 'expiring' checkout too. signup_checkout 77/0 (BEFORE=1 7/70); web 2628/0.
