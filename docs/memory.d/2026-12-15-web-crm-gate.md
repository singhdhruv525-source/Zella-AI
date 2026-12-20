# 15 Dec 2026: the web CRM gate is built, not applied (D-307)

- **Built on `claude/nova-web-crm` (#774), not applied, not deployed:** `sql/zella_web_crm_gate.sql` (`zella_web_crm`),
  its rollback, `tests/web_crm_gate/run.sh`; the web CRM asks it before a workspace opens and setup sends a Core owner
  to the app words (`web/src/lib/webCrm.js`). Deploy steps `docs/admin/deploy-steps/202612151500-web-crm-gate.md`.
- **What it enforces:** decided by the server, refused by the web client, not yet enforced on the server; full
  enforcement comes with the app (option 2: App Attest and Play Integrity, then a policy needing the capability or an
  attested app session).
- **Lesson:** the web CRM and the app share tables, functions, row security and the sign in token, so a "web only"
  block can't be made in the database without something only the app can prove. Check how a client reaches the data
  before promising a server block by client.
- **Open:** D-78 (a downgrade to Core: built as "no longer opens once the Core version takes effect", an open workspace stays usable until reloaded; what the business is told); the
  app download words name the App Store and Google Play before the app is published (only a saved Core plan sees them,
  and no production business has a saved plan).
