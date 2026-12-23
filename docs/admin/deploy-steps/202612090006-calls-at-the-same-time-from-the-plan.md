## Calls at the same time from the plan (owner decision PL3, 5 Dec 2026, D-105)

**Done, 8 Dec 2026 (owner's approval, card 10; migration log 20261208191640).** `sql/zella_calls_at_same_time.sql` is applied: assistant_for_call c53f11fc, call_limit 570a103e; no limit changes until the price list (`pricing_plan_limits`) is applied. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

`sql/zella_calls_at_same_time.sql` was built, not applied, when the steps below were written; it is applied now (above). It depends only on production (md5 checked) and works before
or after `sql/zella_pricing_v11.sql`. Until the price list is applied, production's plans are `base` or `pro`, and
those keep today's rule (the business's own value, else the platform setting `voice_max_concurrent_calls`, 10), so the
file changes nothing for callers on its own. Each step needs the owner's approval (`NN-4`):

1. Read only, before applying. It lists the businesses whose limit changes: today's limit (the business's own value,
   else the platform setting) next to the one this file gives, counted by plan tier, old limit and new limit. A
   business whose limit stays the same is not listed (CodeAnt on #287). First
   `select to_regclass('public.pricing_plan_limits');`: when it is null, the price list isn't applied, no business is
   on Core, Nova, Apex or Custom, and nothing changes; stop here. Otherwise:
   ```sql
   with plat as (
     select case when (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}') ~ '^[0-9]{1,3}$'
                 then greatest(1, (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}')::integer) else 10 end as v),
   x as (
     select p.tier, coalesce(b.voice_max_concurrent_calls, plat.v) as old_limit,
            case when p.tier = 'custom' and b.voice_max_concurrent_calls is not null then b.voice_max_concurrent_calls
                 else coalesce((select greatest(1, least(l.value, 100))::integer from public.pricing_plan_limits l
                                 where l.catalog_version = coalesce(to_jsonb(p) ->> 'catalog_version',
                                                                    (select c.version from public.pricing_catalog_versions c where c.is_current))
                                   and l.plan_code = 'plan_' || p.tier and l.limit_key = 'concurrent_calls' and not l.unlimited),
                               coalesce(b.voice_max_concurrent_calls, plat.v)) end as new_limit
       from public.businesses b cross join plat
       cross join lateral (select public.zella_billing_period_bounds(b.id, now()) as bnd) w
       cross join lateral (select (case when w.bnd is not null then public.zella_billing_plan_at(b.id, (w.bnd ->> 'from')::timestamptz)
                                        else public.zella_billing_plan_current(b.id) end).*) p
      where p.tier in ('core', 'nova', 'apex', 'custom'))
   select tier, old_limit, new_limit, count(*) from x where old_limit is distinct from new_limit
    group by tier, old_limit, new_limit order by tier, old_limit, new_limit;
   ```
2. Apply `sql/zella_calls_at_same_time.sql`. Verify: the file's VERIFY line.
3. For each Custom business, a Zella Voice owner sets its contract's number with `zella_admin_set_concurrent_calls`
   (until then it gets the price list's 20). There is no admin screen for it yet. The business's audit row says a
   reason was given; the reason itself is read only by a Zella Voice owner (`zella_admin_concurrent_call_reasons`).
4. After step 2, the admin price list page can drop "Calls at the same time" from its not enforced list
   (`web/src/admin/priceList.js`, `NOT_ENFORCED`), in its own web change.
5. Rollback if needed: `sql/rollback/zella_calls_at_same_time_rollback.sql` (refuses on drift; it keeps
   `concurrent_call_limit_reasons` once it holds a reason). While this file is
   applied, `sql/rollback/zella_call_limits_rollback.sql` refuses (`ROLLBACK_DRIFT`): roll this one back first.
