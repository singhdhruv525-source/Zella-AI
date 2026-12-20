## Callback call links (tenant isolation finding F-01; owner approved the full fix, 5 Dec 2026)

**Done, 8 Dec 2026 (owner's approval, card 03; migration log 20261208181946).** `sql/zella_callback_call_tenant_fk.sql` is applied: 0 mismatches before; the foreign key is validated, guard 0b6f431f. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

Before the apply (the record): **Rebuilt on top of #725: merged, not applied** (#737, merged 8 Dec 2026). 7 Dec 2026, found after D-258 and covered by D-258, confirmed by the owner on 8 Dec 2026: zella_texting_range_guard.sql (rebuild PR #736, merged, not applied) and zella_callback_call_tenant_fk.sql (rebuild PR #737, merged, not applied). This is the F-01 tenant fix
(`TEN-5`). Before the rebuild its guard accepted `zella_create_callback` only as `f9221c13`, `d64861c5`, `0e45263a` or
`dc595ffe`, and production's is `da0bf254` since #725 (7 Dec 2026); the merged file also accepts #725's versions (below).

`sql/zella_callback_call_tenant_fk.sql` was merged (#737), not applied, when this was written; it is applied now (above). A callback can link only to a call of its own business
(`TEN-5`): a composite foreign key `callbacks (business_id, call_id) -> calls (business_id, id)` and a table trigger
that refuses any other call with `TENANT_MISMATCH`. It changes no function, so it does not depend on the order of
`sql/zella_contact_window.sql` or `sql/zella_tool_policy_shared.sql` (its version check accepts `zella_create_callback`
as production has it or as either of them leaves it). Production has #725 (`sql/zella_callback_call_tenant_fk.sql`
refused its `zella_create_callback`), so its check also takes #725's version on each of those, as exact pairs (owner
decision D-258, found by the #729 backend review): `da0bf254` (production now), `3a3e563f` (#731), `9285ad0b` (#733)
and `8786da22` (both). The file never changes that function, so each stays as found (checked at the end), and the
files that change it (#731, #733) apply before or after it. Tests: `tests/callback_call_tenant_fk/after_callback_customer.sh`.
Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: run the check below. It answers two numbers: callbacks linked to another business's
   call, and callbacks linked to a call that does not exist. Both must be 0. Any other answer: stop and show the owner
   the rows (the second query); they are reviewed by a person and never rewritten by the migration (`DB-5`). The
   migration runs the same check itself and stops with `REVIEW_NEEDED`, changing nothing.

   <!-- callback-call-links-check -->
   ```sql
   select count(*) filter (where c.id is not null and c.business_id <> cb.business_id) as other_business,
          count(*) filter (where c.id is null) as missing_call
     from public.callbacks cb left join public.calls c on c.id = cb.call_id
    where cb.call_id is not null;
   ```

   ```sql
   select cb.id, cb.business_id, cb.call_id, c.business_id as call_business_id, cb.status, cb.created_at
     from public.callbacks cb left join public.calls c on c.id = cb.call_id
    where cb.call_id is not null and (c.id is null or c.business_id <> cb.business_id)
    order by cb.created_at limit 100;
   ```
2. Apply `sql/zella_callback_call_tenant_fk.sql` (read committed; it takes the schema change lock), outside busy
   calling hours. It locks `calls` and `callbacks` against writes for its whole transaction (reads are never blocked),
   so call and callback writes, the live call path included, wait while the new unique index on `calls` is built,
   which takes longer the more calls there are: check `select count(*) from public.calls;` read only first. It takes
   those locks without waiting while holding either, so it can't deadlock with a call in progress; if they stay busy
   for 10 seconds it stops with `LOCK_BUSY`, changes nothing, and is run again. Verify: `select convalidated from pg_constraint where
   conname = 'callbacks_business_call_fkey';` returns `true`.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_callback_call_tenant_fk_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses if
   anything it added changed since; drops the trigger, its function, the foreign key, its index and the calls unique index).
   It takes `calls` and `callbacks` without waiting (NOWAIT, retried every 0.1 s for up to 10 s, holding nothing in
   between), so it never queues behind a reader; if they stay busy it stops with `LOCK_BUSY`, changing nothing: run it
   again when calls are quiet. Once it holds them, reads of `calls` and `callbacks` (the voice path's included) wait
   until it ends: its drops are catalog changes that take milliseconds, and any other lock they need is waited for at
   most 300 ms (`lock_timeout`), else it stops with `LOCK_BUSY`, changing nothing.

Tests: `tests/callback_call_tenant_fk/run.sh`, `tests/security/callback_call_link_test.sql` (in `tests/security/run.sh`).
