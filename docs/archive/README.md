# Archive

Dated and one-off documents, kept for the record and no longer kept up to date. Moved here on 9 Dec 2026 (owner
approved the docs cleanup) with `git mv`, so each file's history follows it. Paths under `docs/` keep their shape:
`docs/<path>` is now `docs/archive/<path>`.

What is true now lives in the six core documents (`docs/ARCHITECTURE.md`, `docs/PRODUCT.md`, `docs/DESIGN_SYSTEM.md`,
`docs/BACKEND_SCHEMA.md`, `ZELLA_VOICE_RULES.md`, `docs/MEMORY.md`), `docs/SCHEMA_STATUS.md` and
`docs/admin/DEPLOY_ORDER.md`. When an archived document and one of those disagree, the current one wins.

## What is here

| Path | What it is |
|---|---|
| `ADMIN_AUDIT.md` | Admin dashboard audit, 26 Oct 2026 |
| `ADMIN_AUDIT_2026-11-16.md` | Admin panel audit, 16 Nov 2026 (finding IDs such as `OPS-17` and `UI-02` that many SQL file headers cite) |
| `AUTOMATION_AUDIT.md` | Automation engine, phase 1 audit and gap analysis |
| `CRM_UPDATES_AUDIT_2026-11-05.md` | Do knowledge, rules and settings changes reach the receptionist? 5 Nov 2026 |
| `INDUSTRY_AUDIT.md` | Industry audit, October 2026 |
| `MESSAGING_EXECUTION_AUDIT_2026-11-05.md` | Messaging and reminder execution audit, 5 Nov 2026 |
| `MINUTE_USAGE_AUDIT.md` | Calling minutes: what existed on 28 Oct 2026 |
| `N8N_AUDIT.md` | n8n audit, 25 Oct 2026 |
| `OWNER_DECISIONS_AUDIT.md` | Owner decisions from chat, 28 Oct to 27 Nov 2026 (the decisions themselves are in `docs/DECISIONS.md`) |
| `SECURITY_AUDIT.md` | Security and one-business-data audit, 25 Oct 2026 |
| `TENANT_ISOLATION_AUDIT.md` | Tenant isolation audit, 5 Dec 2026 (the proof cases run in `tests/tenant_isolation/`) |
| `ZELLA_END_TO_END_AUDIT.md` | End-to-end audit: frontend, backend, admin dashboard, security |
| `ZELLA_UX_COPY_AUDIT.md` | UX copy audit |
| `admin/TIMEZONE_AUDIT.md` | Time zone audit, 1 Dec 2026 |
| `admin/handoff/` | Agent handoff notes (`HANDOFF.md`, `FOLLOWUPS.md`) and the deploy cards and evidence of 7 Dec 2026 (`deploy-7dec/`), 8 Dec 2026 (`deploy-8dec/`) and 9 Dec 2026 (`deploy-9dec-pm/`, `deploy-9dec-max/`; these three moved here on 20 Dec 2026) |
| `review/` | Findings of the reviews of pull requests #44 to #48 |
| `plans/` | Build plans of 4 Dec 2026: email actions, Google profile sign in |

## References that still name the old paths

SQL files are not edited for this move: an applied migration is never edited, and the two pending files that name an
old path (`sql/zella_payment_stop_writes.sql`, `sql/zella_record_suggestion_tenant.sql`) are held for owner decisions.
Their header comments still say, for example, `docs/ADMIN_AUDIT_2026-11-16.md`: read that as
`docs/archive/ADMIN_AUDIT_2026-11-16.md`. Every other reference in the repository points here.

## Removed, not archived

The old screenshots were removed on 9 Dec 2026: the folders `docs/screenshots/` and `docs/industry-screens/`, and the
screenshots (images and four check logs) that were in `docs/admin/screenshots/` then, about 170 MB in all. They are in
git history: `git log --all -- docs/admin/screenshots` finds them, and `git show <commit>:<path>` gets one back.
`docs/admin/screenshots/` itself stays (owner, 20 Dec 2026): the browser tests save their admin page screenshots
there, and the newer ones are kept.
