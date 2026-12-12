# Zella Voice deploy cards (prepared 8 Dec 2026, main 340fc66c with #729 ad1a685b)

Nothing here has touched production. Each card is one step and needs the owner's approval of that exact step (NN-4,
DEC-1). "Deploy everything" is the goal, not an approval of any card. No card turns a live switch on; `calls_live`,
`sms_live`, `email_live`, `payments_live`, `payment_stop_live` and the rest stay off (turning one on needs both owners
and is out of scope).

Format: the 7 Dec deploy's (`docs/archive/admin/handoff/deploy-7dec/cards/` on #729): what changes in plain words, the exact file
and md5, read-only pre-check with expected values, backup, apply, post-check with expected values, exact rollback and
when to use it, risk to live calls, time. Apply = Supabase `apply_migration` with the exact file text, after an escape
scan (none of these files has a `\u` escape; the 7 Dec lesson). Rollback = the exact rollback file through
`execute_sql`. After each card, a small docs PR (MANIFEST, fingerprint, SCHEMA_STATUS, MEMORY, evidence).

## Before any production change

- **P17**: done on 8 Dec 2026, before card 01, on isolated clusters only: Postgres 17 gave the same results as 16 for
  every card (`P17-postgres17.md`; evidence `../evidence/P17-summary.txt`).
- **0**: read-only production preflight. The first card the owner approves: fingerprint, migration log, every function
  md5 the cards depend on, absent objects, switch states (read), sizing counts, edge function and n8n versions.

## READY (16 files, 13 cards, in this order; each file can also be skipped or undone on its own)

Held on 8 Dec 2026, not applied (CodeAnt on #745): 02b (production's Event Router workflow is inactive) and 04c
(production's `zella_accept_my_invitations` isn't the version the file accepts, so it needs a reviewed rebuild); both wait for their own approval. See `../evidence/README.md`, "Held, not
applied".

| Card | Change | Calls (voice path) |
|---|---|---|
| 01 | Undo of a security rule needs an owner's approval (`zella_rollback_approvals`) | none |
| 02 | STOP to the shared number opts out of every business that texted (`zella_shared_number_stop`); 02b the n8n Event Router after it | none |
| 03 | A callback links only to a call of its own business (`zella_callback_call_tenant_fk`) | low: up to 10 s wait on calls/callbacks, then it stops |
| 04 | Four security fixes, one at a time: callback scheduling (04a), inbound email sender (04b), owner invitation acceptance (04c), offer code attempts (04d) | none |
| 05 | Legal hold wins over Vapi deletions: 05a deploy `provider-deletions`, wait 10 min, 05b `zella_legal_hold_deletions` | none |
| 06 | Admin can change a member's role (database part only; `zella_admin_member_role`) | none |
| 07 | Record of refused cross-business requests (`zella_tenant_mismatch_log`) | none |
| 08 | Outgoing texts and emails only to the verified customer (`zella_dispatch_destination`) | low: up to 10 s wait on message tables |
| 09 | Auto reload limit capped by the plan (`zella_auto_reload_cap_max`) | none |
| 10 | Calls at the same time from the plan (`zella_calls_at_same_time`; no change until the price list) | low: replaces the start-of-call function |
| 11 | Private preset fields stay private (`zella_preset_field_privacy`) | none |
| 12 | A checkout that never reached Stripe stops holding the plan (`zella_checkout_never_sent`) | none |
| 13 | The merge ledger for #726 and #728 (`zella_merge_ledger`); 13a optional concurrent index first | low: 2 s lock_timeout on customers |

## NEEDS OWNER DECISION (9 files)

| Card | File | The decision |
|---|---|---|
| D1 | `zella_call_attempts_cap` | apply at a quiet time without a lock_timeout on callbacks, or wait for one |
| D2 | `zella_envelope_reminders` | apply SQL with the reminder workflows kept off, or wait for the texting chain |
| D3 | `zella_envelope_followup_texts` | same as D2 |
| D4 | `zella_form_lead_match` | the 10-minute repeat question; prebuild indexes or not (after card 13) |
| D5 | `zella_callback_customer_backfill` | skip for good if card 0 counts 0 rows |
| D6 | `zella_caller_lead_match_guard`, `zella_invitation_resend_authorization`, `zella_staff_sms_dry_run` | ship now and accept a rebuild of a held file, or wait |
| D6 | `zella_voice_model_list` | when to add the platform setting `voice_llm_vapi_models` |

## BLOCKED (132 files): no card yet

Each file's place and status are in [`docs/admin/deploy-order.txt`](../../../deploy-order.txt) and
[`docs/SCHEMA_STATUS.md`](../../../../SCHEMA_STATUS.md). In short:
- **The lock sweep** (HANDOFF build list 1): 112 files lack the `zella_schema_change` lock in their apply or rollback; the
  release rehearsal fails them. For 37 of them it is the only blocker found.
- **Open PRs**: #288 changes 10 pending files (business email send, closures local day, email action buttons, email
  emergency ack, email switch-on cutoff, extra number capacity, live switches, no card details, plan limits closed,
  stripe plan guard); #701 changes `zella_billing_tab_reads` and deletes `zella_email_read_only`. #728's four files are
  not merged.
- **Refusals in the rehearsal** (version mismatches and files from branches not on main) and the files that need them.
- **Held by decisions or documents**: the AI evaluation set (`zella_tool_policy_shared`, `zella_emergency_alert_email`),
  the erasure fix (`zella_record_suggestion_tenant`), the per-table payment stop decision (`zella_payment_stop_writes`),
  the industry launch gate's security tests, `zella_stripe_plan_guard` (never apply).
- **Edge functions and n8n workflows** that call BLOCKED SQL (owner-provision-business, staff-invite, billing, voice-rules,
  the texting and voice workflows).
