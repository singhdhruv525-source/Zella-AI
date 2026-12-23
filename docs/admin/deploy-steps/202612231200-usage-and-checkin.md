# Deploy steps: usage as charged, check-in, append only ledgers, follow-up cancel (audit R5, 23 Dec 2026)

Four files, each with the owner's own approval (NN-4), at read committed. None depends on another of the four; none changes a charge, a
stored record or a setting, stops a job or sends anything. Each checks every function's version first and refuses (VERSION_MISMATCH,
nothing changed) if it isn't the expected one.

1. `sql/zella_usage_as_charged.sql`, after `zella_admin_reads_audited` (it keeps that file's audit entry). Check (read only):
   `select public.zella_usage_policy()` says 60, up, 15. Then the web app, in either order: before it the page has no sentence about
   counting, and a call nothing was charged for says Counted with 0 min.
   The row `call_usage_policy` in `platform_settings` stays as it is. Nothing reads it any more.
2. `sql/zella_checkin_ends_reminders.sql`. It holds the appointment functions for a moment; no table is locked. Any other change to
   `zella_claim_reminders` or `zella_appointment_after` has to be rebuilt on it, or it on them.
3. `sql/zella_ledgers_append_only.sql`. It locks `usage_records` and `money_ledger` for a moment (at most a 2 second wait). Check
   (read only): 4 rows in `pg_trigger` named `zella_append_only` or `zella_append_only_all`.
4. `sql/zella_followup_cancel_roles.sql`.

Rollbacks: `sql/rollback/<name>_rollback.sql`, each exact and on its own. The one of `zella_followup_cancel_roles` undoes a security rule
(DB-4).
