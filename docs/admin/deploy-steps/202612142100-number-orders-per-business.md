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

- **A second main number only as a replacement (owner, 15 Dec 2026, D-305).** While the business has an active main
  number of its own (`zella_business_has_main_number`: an active number with no location, on the main location, or on
  any location when there is no main one, and not one an extra or location purchase bought), approving or buying a main
  purchase is refused (`BUSINESS_HAS_MAIN_NUMBER`) unless it was asked for as a replacement with a reason of 5 to 300
  characters (`REPLACEMENT_REASON_REQUIRED`; only a main purchase can be one, `REPLACEMENT_MAIN_ONLY`). The Numbers
  page's buy dialog offers "Replace this business's number" with a reason box once a business is chosen.

What it writes: the columns `number_orders.purpose`, `replacement` (boolean, not null, default false) and
`replacement_reason` (text) and their check constraints; each existing purchase classified once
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
   - open purchases for businesses that already have an active number (a wider list than the file's main number
     rule, which reads the main location and what each number was bought for; from now on, for those with a main number, they are approved and
     bought only as a replacement, which an existing order is not: cancel and ask again as a replacement if wanted):
     `select o.id, o.business_id, o.status from public.number_orders o join public.business_phone_numbers n on n.business_id = o.business_id and n.status = 'active' where o.kind = 'purchase' and o.status in ('requested','approved') and o.business_id is not null group by 1, 2, 3;`
   - businesses that already have more than one open main purchase (they keep them; only a new one is refused, and only one of them is approved and bought), with
     exactly the file's classification (extra by the add-on's reason, location by `location_number_choices` or a
     `location.number_ordered` audit row, otherwise main):
     `select o.business_id, count(*) from public.number_orders o where o.kind = 'purchase' and o.status in ('requested','approved','placing','needs_check') and o.business_id is not null and o.request_reason not like 'Extra phone number add on%' and not exists (select 1 from public.location_number_choices c where c.number_order_id = o.id) and not exists (select 1 from public.audit_logs a where a.business_id = o.business_id and a.action = 'location.number_ordered' and a.new_data ->> 'number_order_id' = o.id::text) group by 1 having count(*) > 1;`
2. Apply at read committed. Verify:
   `select s, md5(pg_get_functiondef(s::regprocedure)) from unnest(array['public.zella_number_order_fits(uuid,uuid)', 'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text)', 'public.zella_number_order_decide(uuid,uuid,boolean,text)', 'public.zella_number_order_claim(uuid,uuid)', 'public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'public.zella_location_number_order(uuid,text,text,uuid)', 'public.zella_number_orders_list(uuid,integer,uuid)', 'public.zella_number_orders_reserved_trg()', 'public.zella_business_has_main_number(uuid)']) s;`
   gives `e94da648b3d0f15ecab65c64d67e2768`, `05c4c692b6e6ae69ba6301dc035a81c1`, `7784037f63b3a3ae4736eec1c6da282e`,
   `1a355c2978a83e3568ed600462f9012b`, `bdf882e763def918120b1d4ff7b6dc91`, `603007060db9ac2099c12e9655127600`,
   `7ad690bfbdf14f324c7ab877f1d4e060`, `0b90face54642d96749099b3e486e95f`, `6b06ac66f789e1078d7474d53c11cad8`; the trigger `zella_number_orders_reserved`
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
   and their grants exactly, drops the trigger `zella_number_orders_reserved` and its function and
   `zella_business_has_main_number`, and drops the columns and their checks (only those markers are lost; every order
   row stays). It refuses (`ROLLBACK_DRIFT`) if a function changed or was dropped since, or the trigger was replaced, switched off or
   dropped since.
