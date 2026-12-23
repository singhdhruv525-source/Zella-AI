# 23 Dec 2026: the owner's export delivery, rebuilt on today's decisions (#269, built, not applied)

- D-175 replaced the Zella Voice approval, so the owner's request runs at once after a fresh two step code; an alert tells the Zella Voice owners.
- The first version's owner screens were made before the redesign and are left out (the old head is 95b0790d). They need a mock-up: asking
  with a code, the list, "Your export has been mailed.", and the page the email's link opens.
- An email that is tried again must be the same email, or the provider refuses it under the same key: the link's code comes from the server
  key and the email's id, never a new random one.
- **Open for the owner:** two step sign in is optional (D-337), but D-175 asks for a code, so an owner without an authenticator can't ask for an
  export. And whether the emailed link lasts 7 days (D-92, D-196) or 24 hours (D-264).
- Not built: the automatic final export of a cancelled business (D-176, D-196).
