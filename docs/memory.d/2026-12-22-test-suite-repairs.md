# 22 Dec 2026: database suites build the right starting state

- **Why:** once a file is applied (in `sql/MANIFEST`), a suite that builds production now and applies it again tests
  nothing: it stops before its first real check. The money suites (payment stop, renewal checkout) were all in that state.
- **Rule now:** `tests/lib/own_state.sh <file>`: the suite runs on production just before its file (before, apply, after,
  rollback), then its "after" checks run again on production now, because later files may have replaced the same
  functions. The helper itself starts both parts, so a suite can't report success without the second; a suite whose checks
  mean nothing on production now names the reason, printed as NOT RUN. The second run found a real fault: `support_tickets_category_check` refuses every help request the CRM
  sends (fixed separately).
- **Harness faults fixed:** `build_live.sh --until` could read an applied file as "not applied" under load (`grep -q` in a
  pipe with `pipefail`, about 1 in 100) and silently build production now. `tests/billing_migration_order/run.sh` built
  its past state under the shared template name `zlive`, replacing the one other suites copy; it has its own now.
- **Same trap in suites:** with `pipefail`, `echo "$out" | grep -q ...` can fail on the right answer when the server is busy.
  Search a here-string instead: `grep -q ... <<< "$out"`.
- **Fixtures:** an admin's email address must be verified (`auth.identities`), a business has one active owner, the sender
  number changes only by a Zella Voice owner with a reason, and undoing `zella_platform_approvers` needs an owner's
  approval. The suites meet these rules, and check that the old way is refused.
- **Known gap, no behaviour fault:** 18 tables made since `payment_stop_tables` was filled are not decided there. Members
  can't write any of them directly.
- All of this is local, on the isolated test database; no provider and no production write.
