## Number orders per business (owner, 14 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_number_orders_per_business.sql`:

- **The list for one business.** The setup panel (Create Business, Phone and integrations) reads only its business's
  orders, still capped at the panel's limit (50 by default, at most 200). That is enough now: these are one business's
  own orders, a handful at most, instead of the 50 newest of every business. Without a business the list is exactly as
  before (the AI and phone pages). Each row now also says what the purchase is for (`purpose`).
- **One open main number order per business.** A second open (requested, approved, placing, needs check) purchase of
  the business's main number is refused (`BUSINESS_MAIN_ORDER_OPEN`). Extra numbers (the add-on) and each location's
  own number are ordered alongside it. Two main purchases already open before the file are kept, but only one is
  approved and bought: approving or buying the other is refused (`BUSINESS_MAIN_ORDER_OPEN`) while the first is
  approved, being bought, needs a check, or is bought and its number not in Zella Voice yet.
- **The plan's number allowance.** A purchase must fit the plan plus add-ons (`zella_entitlement_allows`, the same rule
  that makes a number active): active numbers plus purchases on their way (open ones, and completed ones whose number
  isn't in Zella Voice yet) plus this one. Checked when it is asked for, when it is approved and just before it is
  bought, so nothing is bought at Telnyx that can't be made active. A request, an approval, a placing and a number made
  active all take the business's `zella_phone_capacity` lock (the one `zella_number_capacity_lock` already takes), so
  none of them can take the last slot while another checks. A business with no subscription (still in setup) is not
  limited, as before. The list refuses a business that doesn't exist (`BUSINESS_NOT_FOUND`).
- **A purchase holds its slot while it is bought.** From the claim until the order completes or fails, the purchase
  counts against the plan for every other number made active: a hand assignment, another order's number, or a paused
  number switched on must fit with the purchases being bought, waiting for a check, or bought and not in Zella Voice
  yet (`PHONE_NUMBER_LIMIT_REACHED`). The bought number itself is made active within its own slot. A new trigger,
  `zella_number_orders_reserved` on `business_phone_numbers` (function `zella_number_orders_reserved_trg`), runs after
  `zella_number_capacity_lock`, under the same business lock the claim takes.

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
   - businesses with purchases being bought, waiting for a check, or bought and not yet in Zella Voice (from now on
     these hold a slot against a hand assignment):
     `select business_id, status, count(*) from public.number_orders where kind = 'purchase' and business_id is not null and status in ('placing','needs_check','completed') and not exists (select 1 from public.business_phone_numbers n where n.e164 = number_orders.e164) group by 1, 2;`
   - businesses that already have more than one open main purchase (they keep them; only a new one is refused, and only one of them is approved and bought), with
     exactly the file's classification (extra by the add-on's reason, location by `location_number_choices` or a
     `location.number_ordered` audit row, otherwise main):
     `select o.business_id, count(*) from public.number_orders o where o.kind = 'purchase' and o.status in ('requested','approved','placing','needs_check') and o.business_id is not null and o.request_reason not like 'Extra phone number add on%' and not exists (select 1 from public.location_number_choices c where c.number_order_id = o.id) and not exists (select 1 from public.audit_logs a where a.business_id = o.business_id and a.action = 'location.number_ordered' and a.new_data ->> 'number_order_id' = o.id::text) group by 1 having count(*) > 1;`
2. Apply at read committed. Verify:
   `select s, md5(pg_get_functiondef(s::regprocedure)) from unnest(array['public.zella_number_order_fits(uuid,uuid)', 'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text)', 'public.zella_number_order_decide(uuid,uuid,boolean,text)', 'public.zella_number_order_claim(uuid,uuid)', 'public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'public.zella_location_number_order(uuid,text,text,uuid)', 'public.zella_number_orders_list(uuid,integer,uuid)', 'public.zella_number_orders_reserved_trg()']) s;`
   gives `e94da648b3d0f15ecab65c64d67e2768`, `8feb35f6a87a60f22d435ede732d6dc3`, `eb896d8384ac2a7e83ef27f131b7ac0b`,
   `db1219f6573fb4d9a2d82b56e384d58b`, `bdf882e763def918120b1d4ff7b6dc91`, `603007060db9ac2099c12e9655127600`,
   `7ad690bfbdf14f324c7ab877f1d4e060`, `0b90face54642d96749099b3e486e95f`; the trigger `zella_number_orders_reserved`
   is on `business_phone_numbers` and enabled, and
   `select md5(pg_get_triggerdef(oid)) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_number_orders_reserved';`
   gives `84c1045c14b9b2211aab22a1dbead7e0`; and `select count(*) from public.number_orders where kind = 'purchase' and purpose is null;`
   gives 0. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612142100-zella_number_orders_per_business.txt`, refresh
   `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` and the web app (each its own approval), and check the deployed versions equal the
   reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business` and web app first (the old list doesn't take a
   business), then run `sql/rollback/zella_number_orders_per_business_rollback.sql`, which restores the six functions
   and their grants exactly drops the trigger `zella_number_orders_reserved` and its function, and drops the column and its check (only that marker is lost; every order row stays). It
   refuses (`ROLLBACK_DRIFT`) if a function changed or was dropped since, or the trigger was replaced, switched off or
   dropped since.
