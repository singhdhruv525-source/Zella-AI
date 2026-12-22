# Help requests from the CRM's Settings work again (22 Dec 2026)

Needs the owner's approval (NN-4). Until it is applied, a question, problem, feature request or feedback sent from the
CRM's Settings is refused by the category check; plan change and cancellation requests work.

1. Apply `sql/zella_business_request_category.sql` at read committed (it refuses otherwise). It replaces one function;
   no row is changed.
2. Check: `select md5(pg_get_functiondef('public.zella_business_request(uuid,text,text,text,jsonb)'::regprocedure));` is
   `ce376822f4c6e37db38e0df02f3f62de` (before: `a97c44632f067fdd219abcc3fa5ba5a7`).
3. The web app (Type in words, words and Try again on a failure) can go before or after it; no edge function changes.

Rollback: `sql/rollback/zella_business_request_category_rollback.sql` (exact; the four help kinds are then refused again).
