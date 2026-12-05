**Merge and apply after #215.** This branch is built on top of #215's branch (`coderabbit/erase-resolution-notes/cec2cb99`), so until #215 is merged this pull request's diff against `main` also shows #215's five commits. This pull request's own changes are `6003c02b` and `8bba9bd9`.

## Purpose

#215 makes every future customer erasure also scrub `customer_requests.resolution_note`. Customers erased before #215 is applied still have those notes, which can hold personal details (PRV-5). The owner approved building a separate, safe clean-up on 4 Dec 2026. Nothing here is applied to production. Applying it, and then running the clean-up, are two separate owner decisions (NN-4).

## What changed

- `sql/zella_erased_notes_cleanup.sql` (new; header per DB-1). Adds four functions. Applying it changes no table, column, setting or data.
  - `zella_erased_notes_candidates()`: a server-internal helper with no grants. A request is a candidate only when all of these are true:
    - its `resolution_note` is not null and not already `[removed]`;
    - its customer belongs to the same business;
    - the marker `zella_erase_customer` writes exists for that customer: the `audit_logs` row with action `customer_erased`, entity type `customer` and the same `business_id`;
    - the request was created at or before that erasure. A request made after the erasure is new information and is kept.
  - `zella_erased_notes_confirmation(jsonb, integer)`: a server-internal helper with no grants. It builds the text `CLEAR <rows> <16 hex fingerprint>`, a hash of each request's id, business and the md5 of its note (it binds the rows and their text, not only the counts; CodeRabbit fix in 8bba9bd9).
  - `zella_admin_erased_notes_dry_run()`: Zella Voice owner only (`zella_admin_require('security.manage')`, then `zella_is_zella_owner()`, else `OWNER_ONLY`; this is the pattern `zella_offers_owner_only.sql` uses; TEN-6).
    - It returns counts per `business_id`, with businesses under a legal hold listed separately, the totals, and the confirmation text. It never returns note text, customer IDs or request IDs.
    - It writes one audit record, `privacy.erased_notes_dry_run`, holding counts only.
  - `zella_admin_erased_notes_clear(p_confirm)`: Zella Voice owner only.
    - It takes the legal hold lock that `zella_legal_hold_place` takes, then locks the candidate rows (`FOR UPDATE`).
    - It recounts and refuses with `CONFIRM_MISMATCH` unless `p_confirm` matches exactly that set. So it never runs blind, and never runs on a set that changed after the dry run.
    - It sets `resolution_note = '[removed]'` (the value the erasure function uses) on those rows only and changes no other column.
    - It writes one `privacy.erased_notes_cleared` audit record per business: `{field: "customer_requests.resolution_note", cleared: n}` (DB-13).
    - It never touches a business under a legal hold (PRV-4).
    - When nothing is left to clear, it returns `{cleared: 0}` and writes nothing (idempotent).
  - Version guard (DB-3): the file refuses with `VERSION_MISMATCH` unless `zella_erase_customer` is #215's version (`389b0421…`) or #215 with #223 on top (`7c5d2561…`). It also refuses if any of the four functions already exists with a different definition, and it checks all four fingerprints after applying. Safe to run twice (DB-2).
  - Grants (SEC-6, SEC-7): the helpers are revoked from everyone. The two admin functions are callable by `authenticated` only, are security definer, and pin `search_path` (SEC-5). Platform admins who are not owners, business members, the server key and `anon` are all refused (SEC-9).
- `sql/rollback/zella_erased_notes_cleanup_rollback.sql`: drops the four functions and nothing else.
- `tests/erased_notes_cleanup/run.sh`: runs on the isolated server only (`tests/lib/isolated_guard.sh`, socket `/var/lib/postgresql/zella-sec`, port 55433). It uses a database per run and drops it at the end.
- Docs:
  - `docs/SCHEMA_STATUS.md`: new row, built, not applied.
  - `docs/admin/DEPLOY_ORDER.md`: new section, after #215.
  - `docs/PRODUCT.md`: the erasure row.
  - `docs/ARCHITECTURE.md`: a §23.1c row (ARC-11).
  - `docs/BACKEND_SCHEMA.md` is not touched.

## Tests

Test-first. Before the migration existed, the suite failed: the guard and apply checks could not find the file.

`tests/erased_notes_cleanup/run.sh`: **35 passed, 0 failed** (after 8bba9bd9; 32 at 6003c02b). It covers:
- **The gap and the guard:** production's erasure leaves the notes (the gap); the file refuses without #215 and creates nothing.
- **Apply:** applies after #215; applies twice; applying changes no data.
- **Grants and access:** grants and SEC-5 `search_path`; a platform super admin is refused (`OWNER_ONLY`); a business owner is refused (`NOT_ALLOWED`); the server key and anon are refused; a signed-in role with no person is refused; refused calls write nothing.
- **Dry run:** counts are correct (2 in business A, 1 in business B, total 3); a held business is listed separately; no note text or identifiers are returned; the confirmation format; audited once, counts only; changes nothing.
- **Confirmations:** six wrong confirmations are refused with nothing changed; a stale confirmation (the set changed after the dry run) is refused; a count-preserving swap and an edited note are refused.
- **Backup:** the header's backup query, run as written, returns exactly the rows to clear and recomputes to the dry run's confirmation.
- **Clean-up:**
  - clears exactly 3 notes;
  - not touched: another customer of the same business, another business's notes, a mismatched cross-business marker, the held business, a request created after the erasure, a null note, an already-`[removed]` note;
  - no other column changes;
  - one audit record per business, field name and count only, no note text.
- **Second run:** a no-op with no audit; a new dry run finds 0.
- **After the hold is released:** a new confirmation clears the held business's note.
- **Rollback:** every public function is exactly as before (definition, owner, ACL fingerprint); rollback runs twice; changes no data; the file applies again after it.

Also run:
- #215's own `tests/erase_customer_resolution_note/run.sh` on this branch passes.
- Ad hoc, not in the committed suite: with #223's `sql/zella_customer_erasure_hold.sql` applied on top of #215, the file applied and rolled back cleanly. #223 is not on this branch, so that case is not in the committed test.

Not run: web lint and build, and the edge function and n8n checks. No web, edge function or workflow file changed.

## Production impact

- **None until the owner applies it.** Applying it only adds the four functions.
- **Running `zella_admin_erased_notes_clear` permanently clears data. This is the owner's decision (NN-10 exception, needs the owner's awareness).**
  - The rollback cannot bring the notes back.
  - Before running it, the owner backs up the affected column, using the `\copy` query in the migration header, to the owner's encrypted backup store only. Never to a repository, ticket, chat or log (PRV-7).
  - The backup holds the very text the erasures were meant to remove, so the owner decides how long to keep it and deletes it once the clean-up is verified (PRV-5).
- Steps: apply #215 → apply this file → owner dry run → backup → owner clear with the confirmation text.

## Rollback

- `sql/rollback/zella_erased_notes_cleanup_rollback.sql`: drops only the four functions and is safe to run twice.
- Cleared notes are not restored. The only way back is the backup taken before the clean-up.
- To undo #215 as well, run this rollback first.

## Rule IDs

PRV-4, PRV-5, PRV-7, TEN-1, TEN-5, TEN-6, TEN-7, SEC-5, SEC-6, SEC-7, SEC-9, SEC-18, DB-1, DB-2, DB-3, DB-4, DB-8, DB-12, DB-13, DB-14, NN-4, NN-10, QA-1, QA-3, ARC-11.

---
_Generated by [Claude Code](https://claude.ai/code)_

<!-- This is an auto-generated comment: release notes by coderabbit.ai -->

<!-- coderabbit-ai-generated:v1 -->

## Summary by CodeRabbit

* **New Features**
  * Added an owner-run option to review and clear eligible resolution notes left by earlier customer erasures. The review shows per-business counts and excludes businesses on legal hold; clearing requires confirmation and cannot be undone except from a backup.
* **Documentation**
  * Added guidance on the cleanup sequence, backup requirements, confirmation, legal-hold handling, and rollback limitations.

<!-- end of auto-generated comment: release notes by coderabbit.ai -->
