| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_stripe_retry_hold.sql` | **Built, not applied.** A Stripe command held with no definite refusal no longer runs the "it was refused" step where money may have moved (upgrade, extras, refund, the sign-up's charge and subscription), and its one alert says there was no clear answer. A held cancelling is never sent again under a new key by itself. 3 functions replaced (md5 guards, archived), none new. Exact rollback. Tested by `tests/stripe_retry_hold/run.sh`. | No |
