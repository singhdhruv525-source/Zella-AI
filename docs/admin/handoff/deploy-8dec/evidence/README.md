# Evidence of the 8 Dec 2026 deploy

`deploy-log.md` is the deploy agent's record of every card it ran on 8 Dec 2026, copied unchanged (md5 `99264aea`): the
owner's approval of each card, the read-only pre-check, the backup, the apply and the read-only post-check values. The
cards themselves are in `../cards/` (`00-index.md` first). Each card needed the owner's approval of that card only
(`NN-4`, `DEC-1`); no card turned a live switch on.

## What was applied, in order

| Card | Change | Migration log | Post-check (read only) |
|---|---|---|---|
| 01 | `sql/zella_rollback_approvals.sql` | 20261208180927 | all match |
| 02a | `sql/zella_shared_number_stop.sql` | 20261208181205 | all match |
| 03 | `sql/zella_callback_call_tenant_fk.sql` | 20261208181946 | all match |
| 04a | `sql/zella_callback_scheduling_edit.sql` | 20261208182039 | all match |
| 04b | `sql/zella_inbound_email_sender.sql` | 20261208182105 | all match |
| 04d | `sql/zella_offer_code_attempts.sql` | 20261208182137 | all match |
| 05a | `provider-deletions` edge function v6 to v7 (main's code, `verify_jwt` false as before) | (edge function) | deployed; 10 minutes waited before 05b |
| 05b | `sql/zella_legal_hold_deletions.sql` | 20261208184950 | all match (the first try timed out on the confirmation prompt and was checked not applied) |
| 06 | `sql/zella_admin_member_role.sql` | 20261208185125 | all match |
| 07 | `sql/zella_tenant_mismatch_log.sql` | 20261208190956 | all match (after two confirmation prompt timeouts) |
| 08 | `sql/zella_dispatch_destination.sql` | 20261208191217 | md5s match; **grants differ** (below) |
| 09 | `sql/zella_auto_reload_cap_max.sql` | 20261208191503 | md5s match; **table grants differ** (below) |
| 10 | `sql/zella_calls_at_same_time.sql` | 20261208191640 | all match |
| 11 | `sql/zella_preset_field_privacy.sql` | 20261208191859 | all match |
| 12 | `sql/zella_checkout_never_sent.sql` | 20261208192223 | all match |
| 13 | `sql/zella_merge_ledger.sql` | 20261208192357 | all match (13a, the concurrent index prebuild, skipped: `customers` had 2 rows) |

Each applied file's md5, and its rollback's, are the ones its card names; on origin/main 28eb5a68 all 15 files and their
rollbacks still have those md5s.

**Held, not applied:** 02b (the n8n Event Router `yBVspRA9h5Xc5hj0`: production's workflow is inactive, last updated
26 Nov 2026; its update waits for the owner) and 04c (`sql/zella_owner_invitation_acceptance.sql`: production's
`zella_accept_my_invitations` is md5 `13e7b4a7`, not the `d7649fe0` the file accepts, so it needs a reviewed rebuild).

**Grants differ on cards 08 and 09.** Production's default privileges grant `service_role` EXECUTE on new public
functions and every privilege on new public tables; the isolated copy the cards were rehearsed on has no such default.
Card 08's three functions are `{postgres=X,service_role=X}` (the card expected postgres only), and card 09's
`auto_reload_cap_overrides` gives `service_role` `arwdDxtm` (the file grants select only). No tenant exposure: the
service role is already the server's full-access role. Follow-up: `sql/zella_service_role_default_grants.sql` (#744, its own
pull request and approval). Until #744 is applied, those grants stay: `service_role` can still write
`auto_reload_cap_overrides` directly, bypassing the setter only a Zella Voice owner may use (`zella_admin_set_auto_reload_cap_max`) and its
audit, and call card 08's three functions directly. No code does today (no edge function, worker or page names the
table; it is written only by that setter); #744 revokes exactly these grants (CodeAnt on #745, card 09).

Card 07's "What changes" says a refusal is kept for investigation. That needs callers: on production nothing records into it yet: its only callers are the pending work envelope files (`zella_envelope_reminders`, `zella_envelope_followup_texts`), and no edge function or workflow posts to `zella_record_tenant_mismatch`. The card is kept as written (the record of what was approved); the living documents say this (CodeAnt on #745). It also says
Zella Voice security staff read the record: today only `service_role` may read `tenant_mismatches` (select), and no
admin screen or read function shows it, so staff can read it only through the database until an admin read is built
(CodeAnt nitpick on #745, card 07).

## Corrections to the cards (CodeAnt on #745, 9 Dec 2026)

The cards stay as the record of what the owner approved; these are the places where their words say more than the
files do. Nothing applied differs from the card's md5s.

- **Card 05, "no recording or transcript copy is deleted at Vapi" during a hold:** not quite. A deletion the worker had
  already let go to Vapi when the hold was placed can't be recalled and may still delete the copy. The hold doesn't
  cancel it: an urgent alert (`provider_deletion_sent_before_hold`) tells a person it may have been sent, its result is
  recorded, and a failure is never retried. The owner accepted this window (D-111, 5 Dec 2026). Every other deletion
  waiting for that business is cancelled, and none is sent while the hold lasts.
- **Card 03, "a call being recorded waits at most that long" (10 s):** the 10 s bound is on getting the locks on
  `calls` and `callbacks` (LOCK_BUSY). Once it has them, the file holds them while it builds the unique index on `calls`
  and validates the callbacks key, so a call write also waits for that work. On 8 Dec this was 5 calls and 0 callbacks,
  milliseconds.
- **Card 08, "the NOTICE's two numbers equal the pre-check's":** the file counts the outgoing rows that wouldn't pass
  before it takes its locks, so a message logged between the pre-check and the apply can make the numbers differ. That
  is not a failed post-check: the count is information, and no existing row is changed either way.
- **Card 08, "it never waits more than 10 s":** the file has two lock loops of up to 10 s each, the second (access
  exclusive) while it already holds the first (share row exclusive), which stops message writes. So message writes can
  wait up to about 20 s, plus the work in between, before the file either finishes or stops with LOCK_BUSY, changing
  nothing.
- **Card P17, step 3, "every created index, constraint and trigger text with the 16 values on the cards":** the cards
  name those objects but don't hold their text. P17 compared the text directly: every index, constraint, trigger,
  policy, view and default printed identically on the 16 and 17 builds, and after the cards were applied the
  difference between the two runs was empty (`P17-summary.txt`, `residual_after_normalisation.txt`).
- **Card 00-index, "See `../inventory.md` for each file's reasons":** the inventory was the deploy plan's working file
  and is not copied here (below). Each file not deployed is listed, in order, in `docs/admin/deploy-order.txt` with
  what it waits for, and its status is in `docs/SCHEMA_STATUS.md`.

## Not recorded here

- Card P17 (the Postgres 17 check, `../cards/P17-postgres17.md`) ran on isolated clusters only on 8 Dec 2026, before card
  01: `P17-summary.txt` is its summary, copied unchanged (its logs and dumps stay in the deploy agent's workspace). The
  deploy record has no separate entry for card 0 (the read-only preflight); each card's own read-only pre-check is in
  `deploy-log.md`.
- The backups the record names (for example `backup/05/prod_index_v6.ts`, production's `provider-deletions` v6 code,
  equal to the repository's `f55534e7`) stay in the deploy agent's workspace and are not copied here. Production's own
  copies of the replaced function definitions are in `public.zella_function_archive`, which the rollbacks restore from.
- `../cards/00-index.md` points to `../inventory.md` and to cards D1 to D6, which belong to files not deployed on 8 Dec
  and are not copied here.
