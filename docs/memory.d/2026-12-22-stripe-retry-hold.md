# A Stripe command with no clear answer is held (audit S2, 22 Dec 2026)

- **Found:** the worker ignored `Stripe-Should-Retry` and `Idempotent-Replayed`, so a 500 Stripe had saved was sent 8 times for
  the same answer. Worse, once held, the "it was refused" step ran whatever the answer: a sign-up's charge with no clear
  answer was called a lapsed hold and the customer told so, and a refund was called failed, so a second one could be made.
- **Fixed** in `web/supabase/functions/_shared/stripe.ts`, the worker, and `sql/zella_stripe_retry_hold.sql` (built, not
  applied): one alert, nothing marked failed, no new key by itself. 429, a key in use and no answer still wait and go again.
- **Also:** a success whose body couldn't be read was held at once; it is now asked again with the same key.
- **Proof:** header names and meaning from Stripe's documentation and its own library, and seen in the sandbox (a replayed
  success). A replayed 500 can't be made in the sandbox, so that case is proven only with a stand-in server.
- **Open:** no admin button settles a held command; a person checks Stripe and the row is corrected by hand.
  What the screen must show: `docs/ARCHITECTURE.md`, "A held Stripe command".
- **Lesson:** "not retried" and "refused" are different. Only a definite 4xx may run a step that says the money didn't move.
