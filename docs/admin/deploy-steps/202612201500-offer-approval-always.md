## Every offer waits for an approver (owner, 20 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_offer_approval_always.sql` makes every offer wait for an approver when it is submitted, as plan discounts
already do (`billing_discount_policy.approval_above_bp` is 0). The offer approval thresholds (30% off, $100 off, 200
uses) become a fixed rule that can't be saved (`RULE_FIXED`). No edge function or web release is needed for the rule;
the Plans and offers page shows it as fixed.

1. Before (read only), on 20 Dec 2026: `a5e1e55d97759d42e13ebbfeed3da1d6` and `2f287bffcd6fd0ed38ee2aecd6ebc66b`:
   `select md5(pg_get_functiondef('public.zella_offer_needs_approval(offers)'::regprocedure));`
   `select md5(pg_get_functiondef('public.zella_offer_rule_save(text,boolean,jsonb)'::regprocedure));`
   and `select count(*) from public.offers where status = 'draft' and not needs_approval;` (0 on 20 Dec 2026).
2. Apply `sql/zella_offer_approval_always.sql` at read committed. Verify the two queries give
   `b32eae6d8d47ff490ab3cde8dfb8cf8d` and `723462c2d54d2b2faeb339572f3a5d72`. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612201500-zella_offer_approval_always.txt`, refresh the fingerprint.
3. Rollback if needed: `sql/rollback/zella_offer_approval_always_rollback.sql` (read committed) restores both
   functions exactly and works every draft's `needs_approval` out again by the old thresholds. It refuses
   (`ROLLBACK_DRIFT`) if either function changed since.
