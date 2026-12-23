# Automatic payment changes only with the owner's consent (D-329; 21 Dec 2026)

Needs the owner's approval (NN-4). Applying it charges nobody and changes no business's automatic payment.

1. Apply `sql/zella_autopay_consent.sql` at read committed. It refuses (`VERSION_MISMATCH`) unless
   `zella_owner_autopay_set(uuid,boolean,text)` is production's `839958f51e1bb5f12edbec80ddd1bbd9`.
2. Deploy billing-api in the same window: its `autopay_set` now needs `consent: true` and `consent_hash` (the sha256 of
   `autopayConsentText(on)`) and calls `zella_owner_autopay_set_consent`; Pay now's Auto pay change needs
   `autopay_consent_hash`. Between the two steps an owner's Auto pay switch is refused (no change is lost; they try again).
3. Check: `select has_function_privilege('authenticated', 'public.zella_owner_autopay_set(uuid,boolean,text)', 'execute');`
   is false, and `zella_owner_autopay_set_consent` is executable by `authenticated`.

Rollback: `sql/rollback/zella_autopay_consent_rollback.sql` (exact), then the previous billing-api.
