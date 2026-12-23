# Typed text survives the sign in being checked again (22 Dec 2026)

- Built on `claude/keep-forms-on-refresh`, not pushed, not deployed. Proved with local tests and a browser with made up
  answers (`tests/browser/keep-forms.cjs`); not on staging.
- The fault: the sign in library announces the session about hourly and when the tab comes back. The CRM then started its
  two step check again and read the businesses again. A slow check, or one failed read, replaced the whole workspace, and
  a half typed form with it. On signup one failed status read replaced the step.
- Now the same person's workspace stays while the check runs (`mfaGate.js`, `mfa.js`). A check that couldn't be made is
  "unconfirmed", never passed: it is tried again after 5, 15, 30 and then every 60 seconds (`lib/recheck.js`), and the
  person is told from the second failure. An answer closes the screen at once: another person, signed out, a code
  needed, no longer in the business, suspended, refused by the server, or a plan without the web CRM (now asked again
  each time the businesses are read). The server's own checks are unchanged.
- The admin dashboard doesn't have the fault.
- **A clear no against an unknown (CodeAnt on #960, 23 Dec 2026):** `refused()` in `lib/recheck.js` tells an answer that
  says no (not allowed, signed out, a code needed) from one that couldn't be had (network, timeout, the server down). Only
  the second keeps a screen: the plan check, the sign in check and signup's status all follow it now. Signup's closed page
  and "We couldn't load this step" also say when the last check failed, with Try again.
- **Signup, another person (CodeAnt on #960, 23 Dec 2026):** when someone else signed in on the same tab, the first person's
  answers stayed in the form, even after the second one's own status arrived. Everything on `/signup` that belongs to a
  person now lives in one part made new for each person (`PersonSignup`), so a late answer or save can't reach the next one.
