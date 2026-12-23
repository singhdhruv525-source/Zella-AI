# 21 Dec 2026: price list v12 and the owner's spend cap applied (owner approved)

**Database**, through the Supabase connection, with the owner's yes for both: `zella_pricing_v12` (migration log
20261221070447; the fixed file of #906, `collate "C"` in its row hash, md5 constants unchanged; v12 is now the current
price list, published for new purchases only: no monthly limit on pack minutes for Nova and Apex, D-277, and the two-way
AI texting add-on at $19 a month on Core and Nova, included in Apex, by contract on Custom, D-313) and
`zella_spend_cap_owner` (20261221070544; no platform maximum on the spend cap, D-277, and the business owner sets their
own cap). Checked read only after: all public functions equal to an isolated build with the same files (1,979,
`51418b5d`), price lists v11 superseded and v12 current with 41 add-ons, the structure fingerprint 256 groups and 7,668
items, lines `21039907`, equal. Switches unchanged: only `payments_live` and `voice_samples_live` are on.

**Rehearsed** with `ZPG_COLLATION=icu:und` (production's text order): pricing_v12, spend_cap_owner,
automation_plan_rules and partition_monthly_1 suites passed. **Held:** `zella_ai_texting` refuses (VERSION_MISMATCH) on
production's `zella_message_only`, which `zella_payment_stop_automations` replaced this morning; the builder is
rebasing it. `zella_automation_plan_rules` goes with it, then `zella_partition_monthly_1` last.

**Found:** `sql/baseline/restore.sh` without `ZPG_COLLATION` now requires the database collation to be exactly `C`, and
this isolated server's default is `C.UTF-8`, so the default build fails ("restore failed"). This record was built with
`ZPG_COLLATION=icu:und`. Reported to the PR session.
