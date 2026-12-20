## Auto reload cap from the plan (owner decision PL4, 5 Dec 2026, D-106)

**Done, 8 Dec 2026 (owner's approval, card 09; migration log 20261208191503).** `sql/zella_auto_reload_cap_max.sql` is applied: save aa86e2cf, cap_max_for 3ef46658, cap_max 6a258828, admin_set 0838d760. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **Table grants differ:** production gives `service_role` arwdDxtm on `auto_reload_cap_overrides` (default privileges, as card 08). Follow-up: `sql/zella_service_role_default_grants.sql` (#744, not merged or applied) revokes all but select. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

`sql/zella_auto_reload_cap_max.sql` was built, not applied, when the steps below were written; it is applied now (above). It depends only on production (md5 checked), works before
or after `sql/zella_pricing_v11.sql`, and takes the billing chain's lock, then the schema change lock. Until the price
list is applied, production's plans are `base` or `pro`, and those keep today's highest ($100,000), so the file
changes nothing for saves on its own. It rewrites no saved limit (`DB-5`). Each step needs the owner's approval
(`NN-4`):

1. Read only, before applying: how many saved limits would be above the new maximum. Before the price list is applied
   this is 0 by construction (no plan can be Core, Nova or Apex). Once it is applied, this returns one count and
   nothing else. It reads the plan and price list version as the file does: the plan the current billing period
   started with (else the latest saved), and that plan's own price list version when it records one, else the current:
   ```sql
   with plan_now as (
     select a.monthly_cap_cents,
            case when bnd is not null then public.zella_billing_plan_at(a.business_id, (bnd ->> 'from')::timestamptz)
                 else public.zella_billing_plan_current(a.business_id) end as p
       from public.auto_reload_settings a, lateral public.zella_billing_period_bounds(a.business_id, now()) bnd)
   select count(*) from plan_now n
     join public.pricing_plan_limits l
       on l.catalog_version = coalesce(to_jsonb(n.p) ->> 'catalog_version', (select c.version from public.pricing_catalog_versions c where c.is_current))
      and l.plan_code = 'plan_' || (n.p).tier and l.limit_key = 'default_spend_cap_cents' and not l.unlimited
    where (n.p).tier in ('core', 'nova', 'apex') and n.monthly_cap_cents > l.value;
   ```
   After step 2 the same count is
   `select count(*) from public.auto_reload_settings a where a.monthly_cap_cents > (public.zella_auto_reload_cap_max_for(a.business_id) ->> 'max_cents')::bigint;`
2. Apply `sql/zella_auto_reload_cap_max.sql`. Verify: the file's VERIFY line.
3. Deploy the web app: Settings > Billing > Auto reload says the plan's highest and checks it before saving.
4. Rollback if needed: `sql/rollback/zella_auto_reload_cap_max_rollback.sql` (refuses on drift, and while a Zella
   Voice owner's raised limit is saved: clear those first).

**Saved limits above the new maximum (proposal, not built; the owner decides).** They are kept as saved and the
settings screen asks the owner to save a lower one; a new save must be within the maximum. Reloads don't run while
payments are off, so nothing is charged on them today. Proposed, before payments are switched on: (a) a reload counts
the lower of the saved limit and the maximum (one change in `zella_billing_maybe_reload` and `zella_call_gate`, in
the billing chain), and (b) each affected owner is told once in the app, with the new highest. Or (c) a Zella Voice
owner raises the maximum for a business that needs its saved limit (`zella_admin_set_auto_reload_cap_max`, audited).
