# A business never sees who at Zella Voice it was (D-363)

- Owner, 23 Dec 2026: "Approve and hide email". Built, not applied, on top of #274. The web app deploys before the SQL.
- The email was the visible half. Any signed-in member could also read `audit_logs` directly, with staff ids, network addresses and
  details; that read is closed, and the Automations page, its only user, has its own function.
- Someone who is both on the business's team and Zella Voice staff: the entry decides, not the person (the head of the SQL file).
- Lesson: an action's prefix doesn't say who made it. Stopping a number move (`telephony.`) and sending a texting registration again
  (`comms.`) are the business's own actions.
- Lesson: `revoke` waits for no table lock, but creating a SQL function does, on every table it names.
- Open: other tables a business reads directly still hold a staff member's id, never a name or email, for example who reviewed a
  verification document. An id alone shows nothing on any page.
- Lesson: production runs version 17, where signed-in people also hold MAINTAIN on `audit_logs`; version 16 has no such right, so a
  guard on grants written on 16 refused production. The file now names each version's grants, and takes MAINTAIN away as well.
