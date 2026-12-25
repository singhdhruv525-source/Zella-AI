# Website forms name their websites (24 Dec 2026, NN-6)

One file, with the owner's approval of its own (NN-4), **after** the web app of #1013 is deployed: the Settings page before it made a form with no website first, which this file refuses.

1. Check (read): `select count(*) from public.website_forms where enabled and cardinality(allowed_origins) = 0`. It was 0 on 24 Dec 2026. A form that is there keeps working and has to
   get a website before it can be saved again.
2. Apply `sql/zella_website_form_sites.sql` at read committed. `VERSION_MISMATCH` changes nothing.
3. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint captured again.

Rollback: `sql/rollback/zella_website_form_sites_rollback.sql` (exact, safe to run twice).
