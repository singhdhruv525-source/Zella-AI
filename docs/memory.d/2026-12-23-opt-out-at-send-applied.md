# 23 Dec 2026: opt-outs checked at send, admins can end support access, one scope per template (owner approved, #968 and #274)

Three database files went into production from main `51c48a01a`:
1. `zella_support_access_admin_end` (#274), migration log 20261223160129.
2. `zella_opt_out_at_send` (#968, audit R4-1), pasted by the owner with no migration log row.
3. `zella_template_scope` (#968, R4-2), migration log 20261223160409.

**Rehearsed first:**
- All pending files together: rollbacks exact, security suite 102.
- The three without `zella_billing_stop_words`: it and `zella_fk_delete_order` still apply cleanly after them.

**Read only before:**
- Public functions 2266 `9c21ea9b`.
- 0 templates naming both a business and an industry.
- 0 support access grants.

**Read only after each file:**
1. 2266 `67ec6e5c`.
2. 2274 `54830c29`.
3. 2274 `54830c29`, as its only change is a check.

Each equalled the isolated build. At the end, the fingerprint is 256 groups and 8,608 items, equal to the isolated build, and `tests/lib/live_check.sh` passes.

No edge function changed. The `_shared/catalog.json` change is already in owner-provision-business v44.

**Still to do:**
- The n8n content updates for #950, #951 and #968 together, kept unpublished.
- The web parts (#274, and #968's screens) with the first web build.
- `zella_google_lead_key_replace` after the web build.
- `zella_fk_delete_order` last, at a quiet moment.
- `zella_billing_stop_words` with `payment_stop_live`.
