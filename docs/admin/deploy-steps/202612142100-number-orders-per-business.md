## Number orders per business (owner, 14 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_number_orders_per_business.sql`:

- **The list for one business.** The setup panel (Create Business, Phone and integrations) reads only its business's
  orders, still capped at the panel's limit (50 by default, at most 200). That is enough now: these are one business's
  own orders, a handful at most, instead of the 50 newest of every business. Without a business the list is exactly as
  before (the AI and phone pages). Each row now also says what the purchase is for (`purpose`).
- **One open main number order per business.** A second open (requested, approved, placing, needs check) purchase of
  the business's main number is refused (`BUSINESS_MAIN_ORDER_OPEN`). Extra numbers (the add-on) and each location's
  own number are ordered alongside it.
- **The plan's number allowance.** A purchase must fit the plan plus add-ons (`zella_entitlement_allows`, the same rule
  that makes a number active): active numbers plus open purchases plus this one. Checked when it is asked for, when it
  is approved and just before it is bought, so nothing is bought at Telnyx that can't be made active. A business with
  no subscription (still in setup) is not limited, as before.

What it writes: the column `number_orders.purpose` and its check constraint; each existing purchase classified once
(extra when its reason starts "Extra phone number add on", location when `location_number_choices` or a
`location.number_ordered` audit row names it, otherwise main; releases stay empty); six rows in
`zella_function_archive` (the replaced functions, first run only). No other row is written or changed.

The `owner-provision-business` edge function passes the business only when the panel gives one (`provider_overview`)
and says the two new refusals in plain words; deploy it, and the web app, in the same window, after the database file.

1. Before (read only):
   - the replaced functions are production's versions:
     `select s, md5(pg_get_functiondef(s::regprocedure)) from unnest(array['public.zella_number_orders_list(uuid,integer)', 'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)', 'public.zella_number_order_decide(uuid,uuid,boolean,text)', 'public.zella_number_order_claim(uuid,uuid)', 'public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'public.zella_location_number_order(uuid,text,text,uuid)']) s;`
     gives `c25a1977dc4dad1a8457a033e24baa96`, `6b077df156b56b6b2f12e89b926ff295`, `87881845d2ef72610b9784522a970e9a`,
     `a1a434572c60e6295af080c577150026`, `f0b8d2bcf3aaffeca28fd1a0de901e7a`, `3cb0211e8dd2c342fcb2171ff2c730d0`;
   - businesses that already have more than one open main purchase (they keep them; only a new one is refused):
     `select business_id, count(*) from public.number_orders o where kind = 'purchase' and status in ('requested','approved','placing','needs_check') and business_id is not null and request_reason not like 'Extra phone number add on%' and not exists (select 1 from public.location_number_choices c where c.number_order_id = o.id) group by 1 having count(*) > 1;`
2. Apply at read committed. Verify:
   `select s, md5(pg_get_functiondef(s::regprocedure)) from unnest(array['public.zella_number_order_fits(uuid,uuid)', 'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text)', 'public.zella_number_order_decide(uuid,uuid,boolean,text)', 'public.zella_number_order_claim(uuid,uuid)', 'public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'public.zella_location_number_order(uuid,text,text,uuid)', 'public.zella_number_orders_list(uuid,integer,uuid)']) s;`
   gives `752150679b374e90c4ac082e49371648`, `f9d545473a924bfea5f8d1ffc82d163a`, `b5b2321cae5b2d5d9946704d9a9a941e`,
   `6f571dd02118151522e3822006b5bc31`, `bdf882e763def918120b1d4ff7b6dc91`, `603007060db9ac2099c12e9655127600`,
   `01abf75ea2b410a5542df80d43e07407`, and `select count(*) from public.number_orders where kind = 'purchase' and purpose is null;`
   gives 0. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612142100-zella_number_orders_per_business.txt`, refresh
   `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` and the web app (each its own approval), and check the deployed versions equal the
   reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business` and web app first (the old list doesn't take a
   business), then run `sql/rollback/zella_number_orders_per_business_rollback.sql`, which restores the six functions
   and their grants exactly and drops the column and its check (only that marker is lost; every order row stays). It
   refuses (`ROLLBACK_DRIFT`) if a function changed or was dropped since.
