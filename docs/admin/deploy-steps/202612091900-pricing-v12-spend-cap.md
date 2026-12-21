## Plan limits v12 and the owner's spend cap (owner decisions D-277, 9 Dec 2026, and D-313, 15 Dec 2026)

Two files, built, not applied; each needs the owner's own approval before production (`NN-4`). Nothing here charges
anyone or sends anything, and no live switch changes. Order: the price list first, then the spend cap (either order
works; tested both ways). Production state they were written against: the 8 Dec 2026 deploy (card 09,
`zella_auto_reload_cap_max`), A1 (`zella_service_role_default_grants`) and the 9 Dec 2026 deploy batches B1 and B2
(`zella_max_b2_part2` applied `zella_pricing_v11`, `zella_max_b2_part3` `zella_pricing_versions`). Both are tested on an
isolated copy of production (`tests/lib/build_live.sh`) with the pending files before them applied
(`tests/lib/pending_until.sh`). The order: `docs/admin/deploy-order.d/202612091900-zella_pricing_v12.txt` and
`202612091901-zella_spend_cap_owner.txt`; `sql/zella_ai_texting.sql` (two way AI texting, #851) goes after the price list.
Until that file is applied nothing reads the `ai_texting` rows, so no business gets the texting it would pay for: apply
both in the same release, and nobody adds the `ai_texting` add-on to a business in between (`BIZ-5`).

1. **`sql/zella_pricing_v12.sql`** (D-277 item 3: no pack minute cap on Nova and Apex; D-313: the two way AI texting
   add-on `ai_texting`).
   - Read only, before: `select version, status, is_current from pricing_catalog_versions;` expected one row
     `v11 | published | t`, and no `draft` or `scheduled` row (the owner publishes or discards a draft first).
   - Apply. It refuses (`VERSION_MISMATCH`, nothing changed) unless v11 is current with exactly the rows it was written
     against (content md5 `a2a61f10`), and while a draft exists.
     The content md5 sorts rows with `collate "C"`: before 21 Dec 2026 it used the database's collation, and production
     refused the file for that reason alone (its v11 rows were the right ones). Use the file from after that fix.
   - Read only, after: `v11 | superseded | f`, `v12 | published | t`;
     `select plan_code, value, unlimited from pricing_plan_limits where catalog_version = 'v12' and limit_key = 'pack_minutes_per_month_max';`
     gives Core 500, Nova and Apex null and true;
     `select plan_code, availability, price_cents, max_quantity from pricing_addon_plans where catalog_version = 'v12' and addon_code = 'ai_texting' order by 1;`
     gives Apex included, Core and Nova price 1900 at most 1, Custom contract. One `pricing.catalog_published` audit
     row for v12 (three changes).
   - Admin screens that hold a plan page opened on v11 get `PRICE_LOCKED` on their next save and reload it: the prices
     are the same.
   - Rollback: `sql/rollback/run.sh sql/rollback/zella_pricing_v12_rollback.sql ...` (exact; refuses with
     `ROLLBACK_BLOCKED` once a business's plan or add-on, a price change notice or a later version points at v12; its
     locks are taken without waiting and retried for up to 10 seconds, `LOCK_BUSY`, so it never deadlocks a plan or
     add-on save: run it again if it says so).
2. **`sql/zella_spend_cap_owner.sql`** (item 6: the business owner raises their own spend cap, no maximum).
   - Read only, before: md5 of `zella_auto_reload_save` `aa86e2cf`, `zella_auto_reload_cap_max_for` `3ef46658`,
     `zella_admin_set_auto_reload_cap_max` `0838d760`, `zella_auto_reload_cap_max` `6a258828`,
     `zella_onboarding_authorize` `131fcdd0`; `select count(*) from auto_reload_cap_overrides;` (counts only).
   - Apply. After: `0f6f20c8`, `b12a7dc1`, `845045de`, and `zella_owner_spend_cap_set` `736ab045` with grants
     `{postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}`; the table's grants unchanged; every
     saved row reads `set_by_kind = zella_voice`.
   - Deploy the web app with it or after it (Settings, Billing and subscription, Spend cap). Before the file, the page
     says changing the cap isn't available yet.
   - Rollback: `sql/rollback/run.sh sql/rollback/zella_spend_cap_owner_rollback.sql ...` (exact; refuses with
     `OWNER_CAPS_SET` while a business owner's cap is saved, and `OUT_OF_OLD_BOUNDS` while a cap of $0 or above
     $100,000, an auto reload limit above $100,000, or a pay as you go limit above $1,000,000, is saved: someone decides on those first, `DB-4`).

Tests: `tests/pricing_v12/run.sh` and `tests/spend_cap_owner/run.sh` (isolated server only; `BASE=<database>` runs them
on a copy of a database built to production's state).
