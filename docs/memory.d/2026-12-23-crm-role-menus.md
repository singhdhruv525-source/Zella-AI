# 23 Dec 2026: the CRM menu follows the approved roles (D-352, `UX-3`)

- Transcripts, the receptionist's setup, call handling rules, Automations, Team and Settings were in every role's menu. Nothing was exposed (the database
  already refuses), but people saw pages that weren't for them. One test per role: `web/tests/permissionMatrix.test.mjs`.
- Below Admin, Settings isn't in the menu; its address still opens, since everyone's own profile and sign in are there.
- CodeAnt on #992: hiding Settings isn't enough when its address works for everyone. Staff and viewers now open only their own pages in it; another
  settings address says their role can't open it. The database refused their changes before this too.
