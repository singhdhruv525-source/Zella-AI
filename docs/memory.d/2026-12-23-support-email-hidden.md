# A business never sees who at Zella Voice it was (D-363)

- Owner, 23 Dec 2026: "Approve and hide email". Built, not applied, on top of #274. The web app deploys before the SQL.
- The email was the visible half. Any signed-in member could also read `audit_logs` directly, with staff ids, network addresses and
  details; that read is closed, and the Automations page, its only user, has its own function.
- Someone who is both on the business's team and Zella Voice staff, each now or once: hidden, unless only a team member can have made
  the entry (a list in the rule). It first worked the other way round, naming the admin actions to hide, and CodeAnt found two leaks:
  former staff whose row is gone, and an admin's setup save with no browser recorded.
- Former staff are known from the log of their `platform_admins` row (two triggers write it). If a retention run deletes that log and
  the row is gone, nothing says they were staff; then only an admin's unmistakable entries stay hidden. Before the audit log's
  retention is switched on, keep the `platform_admin` and `platform_admins` entries.
- Cost, accepted for the safe side: what such a person did as a team member shows "Zella Voice" when an admin could have done it too
  (pausing an automation, changing a location, ending a support access as the owner).
- Lesson: `by: member` in an entry says which right the server found first, not which page they were on: our admin pages call the same
  location functions.
- Lesson: an action's prefix doesn't say who made it. Stopping a number move (`telephony.`) and sending a texting registration again
  (`comms.`) are the business's own actions.
- Lesson: `revoke` waits for no table lock, but creating a SQL function does, on every table it names.
- Open: other tables a business reads directly still hold a staff member's id, never a name or email, for example who reviewed a
  verification document. An id alone shows nothing on any page.
- Lesson: production runs version 17, where signed-in people also hold MAINTAIN on `audit_logs`; version 16 has no such right, so a
  guard on grants written on 16 refused production. The file now names each version's grants, and takes MAINTAIN away as well.
