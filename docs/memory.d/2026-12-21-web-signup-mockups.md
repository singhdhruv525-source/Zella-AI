# 21 Dec 2026: web self sign-up mock-ups brought in line with ARCHITECTURE §10.21

- The owner asked to see the web sign-up mock-ups before anything is built. The web screens (`web/src/dev/KitSelfSignup.jsx`,
  routes `/dev/mockups/su-00-welcome` to `su-23-welcome`, plus `su-notes`) and the admin screens
  (`web/src/dev/KitSignupAdmin.jsx`, `admin-signups`, `admin-signup-review`, `-approve`, `-changes`, `-decline`) now follow
  §10.21: no password, consent with optional product emails, plan with the compact add-on list (no packs), no trial,
  automatic payment on with the owner-approved words, checklist with the test call recommended, waiting "usually 5 to 10
  minutes" with an after hours variant (placeholder hours), changes requested, declined with the full refund, and
  "You're live".
- Owner change the same day: the industry is a simple dropdown, A to Z, with the six regulated industries listed but not
  choosable ("Talk to Zella Voice"); the tiles and the live greeting preview were removed.
- Owner notes appear only on the `su-notes` page. Example data is made up; plans, prices and add-ons are production's v11,
  read only. Mock-ups only: nothing calls a server.
