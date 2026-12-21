## Industry record field privacy (CodeRabbit Deep Scan, high; branch `claude/industry-field-privacy`, replaces #225 and #250)

**Done, 8 Dec 2026 (owner's approval, card 11; migration log 20261208191859).** `sql/zella_preset_field_privacy.sql` is applied: trigger function 6edeece1, copy c2a71db3, trigger enabled. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

Three parts, each with its own approval (`NN-4`), in this order:

1. Read only, before applying: which private fields each industry preset has now. It changes nothing:
   `select p.key, t ->> 'key' as type, f ->> 'key' as field from public.industry_crm_presets p, jsonb_array_elements(p.config -> 'types') t, jsonb_array_elements(t -> 'fields') f where f -> 'sensitive' = 'true'::jsonb order by 1, 2, 3;`
   Compare it with `sql/zella_presets_v2.sql`. A field missing from the list lost its flag in an editor save before
   this fix; putting it back is a separate data change for the owner to approve (the businesses' own fields kept
   theirs).
2. Apply `sql/zella_preset_field_privacy.sql`. Verify: `select tgname from pg_trigger where tgname = 'zella_preset_field_privacy';`
   and `select md5(pg_get_functiondef('public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)'::regprocedure));`
   returns `c2a71db3c18dc61e3499a3a5b8500b49` (the server-only first copy of the general set).
3. Deploy `owner-provision-business`, then the web app. Before step 3, a save from the current editor that would drop a
   flag is refused with a general error and nothing is saved. The new `owner-provision-business` makes an industry's
   first copy through `zella_industry_preset_copy`, so it must come after step 2: before it, a first copy fails with a
   general error and nothing is saved.

Rollback: the web app and `owner-provision-business` may stay; `sql/rollback/zella_preset_field_privacy_rollback.sql`
drops the trigger and `zella_industry_preset_copy` (refuses if either function or the trigger changed since). Roll
`owner-provision-business` back first if industries still need their first copy of the general set.
