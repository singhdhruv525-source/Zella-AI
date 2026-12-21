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

## Second round, the same day (owner review)

- Payment uses the UI Kit "Credit card" tilt (`tilt3`), ported by hand to `web/src/components/zv/Tilt.jsx` in the Zella
  Voice palette (nothing installed). The card picture shows only the last four digits, the name and the expiry as they
  are typed, and stays still on touch and with reduced motion.
- New step 4, "Teach your receptionist" (`su-06` to `su-08`): website import with progress, editable cards the owner
  confirms (services and prices, hours, service area, common questions, emergencies, transfers, never say or promise),
  a "Try it" chat, and the failed import state in words. Website import left the Business and Receptionist steps. Steps
  are now Account, Your calls, Business, Teach, Receptionist, Plan, Review, Payment, Setup.
- The "Protected by a bot check" line is gone; the check runs invisibly.
- Integrations are not a signup step; "Connect your calendar and booking tools" is the first Finish setting up card.
- Layouts lined up with the kit, read only: register (auth split layout) for Account, onboarding-flow (one card per step,
  "Step N of M" with a bar, Back and Continue with a hint) for the narrow steps, checkout1 (two columns, sticky muted
  summary with label rows) for Review and Payment, and the onboarding completion step for Waiting, Changes, Declined
  and Welcome.
