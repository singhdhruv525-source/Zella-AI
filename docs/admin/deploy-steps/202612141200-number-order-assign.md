## A number bought for a business is assigned to it at once (owner, 14 Dec 2026; COM-11, ARC-2)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Applied through the Supabase
connection, only after the owner's approval of that exact batch. Its place in the order:
`docs/admin/deploy-order.d/202612141200-zella_number_order_assign.txt` (`after: zella_number_order_approvers`,
`after: zella_admin_number_assign`, both applied). No other pending file changes the two functions it edits;
`sql/zella_number_orders_per_business.sql` (#832) changes other number order functions and works with it in either
order.

`sql/zella_number_order_assign.sql`:

- **The bought number goes to its business.** When a purchase for a business finishes (`zella_number_order_finish`),
  or a purchase that needed a check is recorded completed (`zella_number_order_resolve`), the number is assigned to
  that business in the same transaction, through `zella_admin_number_assign` (the one rule for assigning: the
  permission, the plan limit, a closed or suspended business refused, audited `telephony.number_assigned`), as the
  owner who placed the order, with the Vapi id the order recorded. Before this file an admin had to add it on Numbers
  by hand.
- **A refusal never undoes the purchase.** The number is already bought at Telnyx, so the order stays completed, records
  the database's code in `assign_error` and raises one platform alert (`number_assign_failed`, one per order); a person
  then assigns it on Numbers or releases it. A purchase with no business, a failed purchase and a release assign
  nothing.

What it writes: the columns `number_orders.assigned_number_id` (uuid) and `number_orders.assign_error` (text), expand
only; the server only function `zella_number_order_assign_bought(uuid, uuid)` (no grants to signed in people); one
exact text change each in `zella_number_order_finish` and `zella_number_order_resolve`; two rows in
`zella_function_archive` (the replaced functions, first run only). No business or customer row is written by the
file; nothing is sent, bought or called.

1. Before (read only):
   `select s, md5(pg_get_functiondef(s::regprocedure)) from unnest(array['public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)', 'public.zella_number_order_resolve(uuid,uuid,text,text,text,text)']) s;`
   gives `6b247b8a912c44e7ae4191c3750cb215` and `48e89ab77ee79521866d80a1379cb8ab` (production's versions, from
   `sql/zella_number_order_approvers.sql`), and
   `select to_regprocedure('public.zella_number_order_assign_bought(uuid,uuid)');` is null. Purchases already completed
   and not assigned are not touched by the file (a person assigns them as before):
   `select id, business_id, e164 from public.number_orders o where kind = 'purchase' and status = 'completed' and business_id is not null and not exists (select 1 from public.business_phone_numbers n where n.e164 = o.e164);`
2. Apply at read committed (the file refuses any other level, `ISOLATION_REQUIRED`; it takes the
   `zella_schema_change` lock and waits at most 3 seconds for a table lock). Any other version of the two functions,
   or another version of the new one, stops it (`VERSION_MISMATCH`) with nothing changed. Safe to run twice. Verify:
   `select s, md5(pg_get_functiondef(s::regprocedure)) from unnest(array['public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)', 'public.zella_number_order_resolve(uuid,uuid,text,text,text,text)', 'public.zella_number_order_assign_bought(uuid,uuid)']) s;`
   gives `7e1281c8031f1d540d83137c96779e81`, `301ec23960f2f75382b496e650526b02` and
   `09bcedd7e094c3cf1fc4b2cc6851bb0f`;
   `select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'number_orders' and column_name in ('assigned_number_id', 'assign_error');`
   is 2;
   `select count(*) from public.zella_function_archive where migration = 'zella_number_order_assign';` is 2; and
   `select has_function_privilege('authenticated', 'public.zella_number_order_assign_bought(uuid,uuid)', 'execute');`
   is false.
   Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612141200-zella_number_order_assign.txt`, and refresh
   `sql/live/production.fingerprint` read only.
3. No edge function or web deploy goes with it: the number order functions answer as before, with the order as it is
   after the assignment.
4. Rollback if needed: `sql/rollback/zella_number_order_assign_rollback.sql` (read committed, the same lock, safe to
   run twice). It puts `zella_number_order_finish` and `zella_number_order_resolve` back exactly as archived (md5s
   `6b247b8a912c44e7ae4191c3750cb215` and `48e89ab77ee79521866d80a1379cb8ab` again), drops
   `zella_number_order_assign_bought` and deletes its archive rows. It keeps the two columns and what they recorded
   (`DB-4`: a rollback never deletes data), and numbers it already assigned stay assigned. It refuses
   (`ROLLBACK_DRIFT`, nothing rolled back) when `zella_number_order_assign_bought` is not this file's version, when
   either function changed since (neither this file's version nor the archived one), or when an archived definition no
   longer matches its recorded md5. Never delete the archive rows by hand: the rollback needs them.
