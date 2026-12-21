<!-- slug: card-hold; topic: signup; audience: signup; source: PRODUCT.md §8.10; ARCHITECTURE §10.21.15 public facts -->
# The card hold

At the Payment step your card is **held, not charged**. Your bank shows the amount as pending.

- The amount is the plan's first period, the setup fee and any add ons.
- It is charged only when Zella Voice approves your business.
- If Zella Voice can't approve it, the hold is released and you aren't charged.
- If nobody decides within 6 days, the hold is released automatically, you aren't charged, and you can pay again to
  continue. Everything you entered is kept. You get a reminder on day 4 if your checklist isn't finished.
- After approval, your plan renews from the next period, so the first period is never charged twice.
- Card details go only into the payment form on the Payment step. Never send a card number in chat.

Payment is by card, Apple Pay or Google Pay. Automatic payment for renewals is on by default and can be changed in
Billing.
