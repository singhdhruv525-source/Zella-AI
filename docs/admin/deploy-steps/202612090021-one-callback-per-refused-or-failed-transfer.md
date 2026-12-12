## One callback per refused or failed transfer (owner decision D-95, 5 Dec 2026)

Applies after the section above (pull request #235), and after `sql/zella_callback_customer.sql` (#725, applied on
production 7 Dec 2026): it builds on #235's `zella_create_callback` with #725's callback key and refuses any other
version (`VERSION_MISMATCH`). Its entry in `docs/admin/deploy-order.d/` is after both. **`sql/zella_contact_window.sql` (as rebuilt
in #731) must be applied before this file:** contact window accepts production's `zella_create_callback` and #235's on
it, but not this file's `b4101afb`, so once this file is on, contact window would refuse. In the order, production's
`da0bf254` becomes `3a3e563f` (contact window), then `8786da22` (#235), then `2390e0c9` (this file). Each step needs the
owner's approval (`NN-4`).

1. Apply `sql/zella_one_callback_per_transfer.sql` after `sql/zella_tool_policy_shared.sql` (at read committed; it
   takes the schema change lock). From then on a refused or failed transfer leaves one open callback per call, urgent.
   When the provider reports the failure after an emergency, the emergency's words move to that urgent callback.
   Existing open pairs of callbacks stay as they are (no data is changed).
   Verify: `select md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time
   zone,uuid,uuid,uuid,text,text)'::regprocedure));` returns `b4101afb7bd7287d40e8f73e877719b4` (from #235's
   `9285ad0b`), or `2390e0c9ea43b34471c738d53e7aa705` (from `8786da22`, when `sql/zella_contact_window.sql` came first).
2. Rollback, if needed: `sql/rollback/zella_one_callback_per_transfer_rollback.sql`, **before** #235's and #725's
   rollbacks (both refuse with `ROLLBACK_DRIFT` while this file is applied). It runs the archived text only when it is
   exactly the paired original (`ROLLBACK_ARCHIVE_MISSING` when there is none). Callbacks merged meanwhile stay as
   they are.
3. Then `sql/zella_emergency_callback_late_failure.sql` (owner decision D-108; at read committed, schema change lock).
   It builds on step 1's `zella_create_callback` and production's `zella_calls_to_callbacks` and refuses any other
   version (`VERSION_MISMATCH`). From then on an emergency call's one callback keeps its "EMERGENCY - " words and
   urgency when the transfer failure is reported late, and a failed transfer no longer cancels a callback. An
   emergency that gives another number keeps its own callback to that number in either order, and the shared writer
   refuses a call of another business (`TENANT_MISMATCH`). When a callback lands on another live callback with the
   same business, number, reason and customer, the words it brings in its note are added to that callback's note once;
   past 1,000 characters the note loses its oldest words (marked "… "), never the newest.
   Verify: `zella_calls_to_callbacks()` md5 `0c55bd05c3063df786fc7606814b6faa`, `zella_create_callback` md5
   `0c1142fb262d5883b2b7545d9766ec3f` (from step 1's `b4101afb`), or `5f43e8e3122f1e88f58bd4f3d1d92bd4` (from
   `2390e0c9`, contact window's).
   Rollback: `sql/rollback/zella_emergency_callback_late_failure_rollback.sql`, **before** step 2 (step 2 refuses with
   `ROLLBACK_DRIFT` while this file is applied); it runs the archived texts only when they are exactly the paired
   originals (`ROLLBACK_ARCHIVE_MISSING` when one is missing). No callback row changes either way.
