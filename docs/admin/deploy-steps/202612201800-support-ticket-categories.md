## Support ticket categories are a fixed list (owner, 20 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_support_ticket_categories.sql` adds the check `support_tickets_category_check`: a ticket's category is empty
or one of `calls`, `texts_email`, `calendar`, `billing`, `setup`, `account`, `other`. The Support page shows the words
(Calls, Texts and email, Calendar and bookings, Billing, Setup, Account and access, Other) and the edge function refuses
any other key with words first.

1. Deploy the edge function `owner-provision-business` and the web release (they only send listed keys).
2. Before (read only), on 20 Dec 2026 it gave 0:
   `select count(*) from public.support_tickets where category is not null and category not in ('calls','texts_email','calendar','billing','setup','account','other');`
   If it is not 0 the file refuses (`CATEGORY_NOT_IN_LIST`) and changes nothing: choose a listed category for each such
   ticket on the Support page first.
3. Apply `sql/zella_support_ticket_categories.sql` at read committed. Verify
   `select convalidated, pg_get_constraintdef(oid) from pg_constraint where conname = 'support_tickets_category_check';`
   gives `t` and the list above. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612201800-zella_support_ticket_categories.txt`, refresh the fingerprint.
4. Rollback if needed: `sql/rollback/zella_support_ticket_categories_rollback.sql` (read committed) drops the check; the
   tickets are untouched. It refuses (`ROLLBACK_DRIFT`) if the check was changed since.
