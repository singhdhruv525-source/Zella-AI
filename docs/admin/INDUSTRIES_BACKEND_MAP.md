# Industries: backend map

Every industry table, function and edge action, with where the rule lives (ARC-2, NN-6), on branch
`claude/industries-backend` (1 Dec 2026). "DB" means the rule is a database function or constraint; "Edge" means an
edge function decides, which ARC-2 calls a defect. `OPB` = `web/supabase/functions/owner-provision-business/`.

## Tables

| Table | Defined | Holds | Rule lives |
|---|---|---|---|
| `industries` | `sql/baseline/01_tables.sql:831` | name, slug, description, `is_active`; later `sensitive`, `booking_model` (`sql/zella_industry_data.sql`), `identity` (`sql/zella_industry_identity.sql`), **new** `key`, `launch_state`, `regulated` (`sql/zella_admin_industries.sql`) | DB: constraints; `key` set once (trigger `industries_key_set_once`) |
| `industry_configurations` | `sql/baseline/01_tables.sql:860` | terminology (with `voice`), statuses, features, `automation_defaults`, `safety_rules` | Edge writes it (`industry_save`), not DB |
| `industry_modules` | `sql/baseline/01_tables.sql:875` | modules offered per industry, `is_active` | Edge writes it; `zella_module_on` (`sql/zella_navigation.sql:33`) reads `is_active` live |
| `industry_automation_defaults` | `sql/baseline/01_tables.sql:839` | old per-trigger defaults | seed only |
| `industry_automation_presets` | `sql/zella_industry_engine.sql:23` | rule presets by `industry_key` text | seed only; read by `zella_industry_rule_list` |
| `industry_automation_runs` | `sql/zella_industry_engine.sql:13` | per record runs | DB |
| `industry_crm_presets` | `sql/zella_industry_crm.sql:8` | record types, `match` (names) | Edge writes it (`industry_records_save`, `OPB/platform.ts:182`) |
| `industry_message_policy` | `sql/zella_message_courtesy.sql:29` | message policy by `industry_key` | seed only, service role |
| `message_templates` (industry scope) | `sql/baseline/01_tables.sql` | versioned templates | DB (`sql/zella_admin_templates_manage.sql`) |
| **`industry_versions`** (new) | `sql/zella_admin_industries.sql` | drafts and published versions (config document) | DB |
| **`industry_version_evals`** (new) | `sql/zella_admin_industries.sql` | evaluation results per draft revision | DB, server only |
| **`business_industry_updates`** (new) | `sql/zella_admin_industries.sql` | "update available" per business: due date, who accepted, undo window | DB; members read their own |
| **`business_industry_update_reminders`** (new) | `sql/zella_admin_industries.sql` | reminder records at 30, 14, 3 days left | DB; members read their own |
| **`industry_safety_applications`** (new) | `sql/zella_admin_industries.sql` | safety lines applied to all, before and after | DB, server only |

## Functions

| Function | File:line | Who | Rule lives |
|---|---|---|---|
| `zella_industry_key_for(business)` | `sql/zella_industry_rule_list.sql:10`, replaced in `sql/zella_admin_industries.sql` | service role | DB: now `industries.key` first, name match as fallback |
| `zella_industry_rule_list`, `zella_set_industry_rules` | `sql/zella_industry_rule_list.sql:22`, `:45` | admins, business owners | DB |
| `zella_message_policy_for(business)` | `sql/zella_message_courtesy.sql:75` | service role | DB (reads the key) |
| `zella_sensitive_industry(business)` | `sql/zella_call_content_privacy.sql:17`, `sql/zella_industry_data.sql` | members, server | DB |
| `zella_brain_prompt_base` (safety lines) | `sql/zella_brain_safety_rules.sql` | server | DB, reads `industry_configurations.safety_rules` live |
| `zella_apply_crm_preset(business)` | `sql/zella_industry_crm.sql:108` | server | DB, matches presets by name |
| `zella_change_business_industry` | `sql/baseline/05_functions_1.sql:5301` | admins (setup) | DB |
| `zella_module_on(business, slug)` | `sql/zella_navigation.sql:33` | members | DB |
| `zella_admin_industry_identity_save` | `sql/zella_industry_identity.sql:115` | platform.configure | DB, audited |
| `zella_admin_industry_summary`, `zella_admin_happening_now` | `sql/zella_admin_industry_reads.sql:88`, `:144` | businesses.view | DB |
| **`zella_admin_industries_page(p)`** | `sql/zella_admin_industries.sql` | businesses.view + MFA | DB |
| **`zella_admin_industry_draft_diff(industry)`** | `sql/zella_admin_industries.sql` | businesses.view + MFA | DB |
| **`zella_admin_industry_draft_save(industry, changes, expected)`** | `sql/zella_admin_industries.sql` | platform.configure + MFA | DB, audited in the same transaction |
| **`zella_admin_industry_safety_lines(industry)`** | `sql/zella_admin_industries.sql` (after the safety save) | businesses.view + MFA | DB |
| **`zella_admin_industry_safety_lines_save(...)`** | `sql/zella_admin_industries.sql` | zella_owner + MFA | DB, audited |
| **`zella_industry_draft_eval_record(draft, revision, passed, summary)`** | `sql/zella_admin_industries.sql` | service role only | DB, audited; not wired to a real run |
| **`zella_admin_industry_publish(industry, expected, note)`** | `sql/zella_admin_industries.sql` | platform.configure + MFA; owner when safety lines change | DB, audited |
| **`zella_admin_industry_status_set(...)`** | `sql/zella_admin_industries.sql` | zella_owner + MFA | DB, audited |
| **`zella_business_industry_update_accept` / `_undo`** | `sql/zella_admin_industries.sql` | the business's owner | DB, audited |
| **`zella_admin_industry_update_accept` / `_undo`** | same | businesses.manage + MFA + reason | DB, audited |
| **`zella_business_industry(business)`** | same | members, or businesses.view + MFA | DB |
| **`zella_admin_industry_safety_apply_all`** | same | zella_owner + MFA, typed confirmation | DB, audited |
| **`zella_industry_updates_due_batch(limit)`** + job `zella_industry_updates_due` (off) | same | service role | DB |
| helpers `zella_business_industry_version`, `zella_industry_effective_config`, `zella_industry_update_apply`, `zella_industry_update_undo_apply` | same | nobody signed in | DB |
| helpers `zella_industry_live_config`, `_version_baseline`, `_section_valid`, `_config_diff`, `_business_versions`, `_draft_open`, `_key_lock` | `sql/zella_admin_industries.sql` | nobody signed in | DB |

## Edge actions (`owner-provision-business`)

| Action | File:line | Permission | Rule lives |
|---|---|---|---|
| `industries_list` | `OPB/index.ts:1758` | businesses.view | Edge reads (kept, DB-6) |
| `industry_save` | `OPB/index.ts:1806` | platform.configure | **Edge**: 4 + N writes, no transaction, live at once, audit after (kept for older apps, DB-6; to be removed in the contract step) |
| `industry_create` | `OPB/index.ts:1937` | platform.configure | **Edge**: several writes with a manual undo; a copy now carries the source's `key` (`OPB/index.ts:2015`) |
| `industry_set_active`, `industry_set_sensitive` | `OPB/config.ts:243`, `:324` | platform.configure (sensitive: owner) | Edge, audited after, undone if the audit fails |
| `industry_module_usage`, `industry_automation_defaults` | `OPB/config.ts:230`, `:354` | businesses.view | Edge reads |
| `industry_records_get`, `industry_records_save` | `OPB/platform.ts:170`, `:182` | businesses.view, platform.configure | **Edge** writes `industry_crm_presets` |
| `setup_save_terminology`, `setup_save_modules` | `OPB/index.ts:692`, `:714` | setup | Edge (per business) |
| **`industry_page`** | `OPB/industries.ts` | businesses.view | DB (caller's client) |
| **`industry_draft_diff`** | `OPB/industries.ts` | businesses.view | DB |
| **`industry_draft_save`** | `OPB/industries.ts` | platform.configure | DB |
| **`industry_safety_lines`** | `OPB/industries.ts` | businesses.view | DB |
| **`industry_safety_lines_save`** | `OPB/industries.ts` | platform.configure (DB: owner) | DB |
| **`industry_publish`** | `OPB/industries.ts` | platform.configure (DB: owner for safety) | DB |
| **`business_industry`** | `OPB/industries.ts` | businesses.view | DB |
| **`industry_update_accept`**, **`industry_update_undo`** | `OPB/industries.ts` | businesses.manage | DB |
| **`industry_safety_apply_all`** | `OPB/industries.ts` | platform.configure (DB: owner) | DB |
| **`industry_status_set`** | `OPB/industries.ts` | platform.configure (DB: owner) | DB |

## Still edge or seed only (next tasks)

- `industry_save`, `industry_create`, `industry_set_active`, `industry_set_sensitive`, `industry_records_save` still
  write from the edge. Once the web app uses the draft actions, `industry_save` is removed (DB-6 contract).
- Record types (`industry_crm_presets`), presets and message policy are not in the version document yet.
- Today cards and KPIs are front-end code (`web/src/todayConfig.js`), a BIZ-10 defect.
