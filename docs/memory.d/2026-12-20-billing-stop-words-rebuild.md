# 20 Dec 2026: #699 rebuilt on production's state (retire the 5-day pause and D5)

- Branch `claude/billing-stop-words-v2`, from main. `sql/zella_billing_stop_words.sql` is #699's file with one change:
  production's `zella_billing_email_subscription_trg` is `zella_money_dates`' version (`b3a6976f`, the A2 trial end
  with its time and zone, pasted by the owner on 16 Dec), not the email fixes' version #699 guarded (`81307232`). The
  rebuilt trigger keeps production's A2 line exactly and only drops D5 (`65a45810`). The other three functions on
  production are the versions #699 guarded. A check after applying confirms all four.
- Order: today the 5-day pause (`past_due` to `paused_nonpayment`, run by the billing worker while `payments_live` is
  on) is production's only nonpayment pause. Retiring it before the payment stop is on would leave an unpaid plan
  running with only the 30-day alert, so the file follows the payment stop chain and is applied with or after
  `payment_stop_live` going on (deploy steps). On 20 Dec production had no Stripe subscription and no D5.
- D-197 (keep D4, retire only D5) is what the file does: D4 is untouched.
- Test lesson: `tests/locations/lib.sh` sets its own EXIT trap, so a suite that also uses `tests/lib/name_claim.sh`
  must source the locations helpers first; otherwise the name claim's cleanup is replaced and the run's databases are
  left behind.
