# Core owners: the app is coming soon (15 Dec 2026)

Owner, 15 Dec 2026 ("yes as recommended"): until the Zella Voice app is published, a Core owner refused by the web CRM
gate (D-307) and a Core owner at the end of setup read "The Zella Voice app is coming soon. We'll email you as soon as
it's ready." instead of download words. `APP_ONLY_WORDS.download` in `web/src/lib/webCrm.js`; tested in
`web/tests/webCrm.test.mjs` (no store is named yet). When the app is published, these words change to where to download
it and to sign in with the same email.
