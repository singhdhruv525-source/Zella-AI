# 23 Dec 2026: the owner's export delivery, rebuilt on today's decisions (#269, built, not applied)

- D-175 replaced the Zella Voice approval, so the owner's request runs at once after a fresh two step code; an alert tells the Zella Voice owners.
- The first version's owner screens were made before the redesign and are left out (the old head is 95b0790d). They need a mock-up: asking
  with a code, the list, "Your export has been mailed.", and the page the email's link opens.
- An email that is tried again must be the same email, or the provider refuses it under the same key: the link's code comes from the server
  key and the email's id, never a new random one.
- **Open for the owner:** two step sign in is optional (D-337), but D-175 asks for a code, so an owner without an authenticator can't ask for an
  export.
- The emailed link works for 24 hours, and stops at once when a customer in the export is erased (D-368). Nothing new was needed for the stop:
  the link is checked in our database at each use, and #692 ends the export. A storage address could not have been ended.
- Not built: the automatic final export of a cancelled business (D-176, D-196).

**25 Dec 2026, D-368 confirmed.** The pull request session reported that the owner confirmed D-368 there first-hand: the emailed link
works for 24 hours, not for one download only. Nothing in the build had to change: `zella_export_link_mint` ends the link 24 hours
after the send and `zella_export_link_open` refuses it from that moment, in the database. Added: a test at the boundary (one second
left opens; at 24 hours and one second after, `LINK_EXPIRED`), and one code comment that still said "one-time link" now says what the
link does. Still open before #269 can merge: the page the link opens has no mock-up.
