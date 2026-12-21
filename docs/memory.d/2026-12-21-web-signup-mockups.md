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

## Third round, the same day (owner review)

- One split sign-in layout for everyone (`web/src/dev/signup/AuthSplit.jsx`, dev only): business sign-in (email code,
  password, forgot password, set a new password), the self sign-up account, the Zella Voice admin sign-in and its
  authenticator code (its own wording, no sign-up link), and invite setup. Routes `/dev/mockups/auth-*`.
- The dark panel carries the real light logo and a looping live call (made-up data): the caller's words and Ava's
  replies appear line by line, then "Booked: Tuesday 10:00 AM, Drain cleaning" lands in a mini calendar, and it starts
  again. Still for reduced motion. On a phone the panel is hidden and the logo sits above the form.
- Receptionist voice is chosen in a carousel ported by hand from the UI Kit's `carousel3` (Dots) to
  `web/src/components/zv/Carousel.jsx`, with no new package (the kit uses Embla, which this project doesn't have): arrows,
  dots, arrow keys and swipe. Each slide is a voice card with a play button and waveform (a visual state in the mock-up;
  the build uses the existing voice samples) and Choose this voice. Spanish voices show when Spanish is on; their names
  are placeholders until production's Spanish voice list is read.
- Payment keeps the Stripe card placeholder and the tilt card for now; the owner wants the real checkout built with
  Stripe's own tools.

## Fourth round, the same day (owner review)

- Payment follows how Stripe really works (Stripe's docs, read through the Stripe connector): Express Checkout buttons
  (Apple Pay, Google Pay) above the card, "or pay by card", then Stripe's Payment Element (tabs, Card first, styled
  with the Appearance API to our tokens) marked "Stripe's secure form". The tilt card never shows the typed number or
  expiry, which live in Stripe's frames: only the brand (from Stripe's change event), the name on the card (our own
  field), "•••• •••• •••• ••••", and the last four digits after payment, from the server. A check burst after payment.
- The voice is chosen with the existing carousel from Create Business and Settings > Voice (`VoiceSelect`, made-up
  voices in its shape, its colour names mapped to the Zella Voice tokens). The custom carousel was removed.
- Smooth onboarding: each step slides and fades in (200 ms, ease out), the heading takes focus, the progress bar moves
  forward, "About N minutes left" counts down, a quiet "Saved just now" (or "Couldn't save. Try again"), a spinner on
  Continue only while the server works, prefilled answers (the name from the website, the time zone from the address),
  "You can do this later" on optional parts, and a "You're live" moment. All still with reduced motion.
- Warm, short wording on every sign-up screen (Teach is now "Teach Ava": "Show Ava the ropes", "That's right"); money,
  security and legal text stay plain. Admin screens unchanged.

## Provisioning and two step sign in mock-ups (D-336, D-334)

- Admin sign-up review after Approve (`admin-provision-working`, `-waiting`, `-failed`): a "Setting up" card with the
  ten steps in order (copy the details, buy the number, create the receptionist with the Cartesia voice, link them,
  texting profile and registration, plan automations, subscription and automatic payment, Welcome email, go live checks
  and test calls, the owner's two step sign in), each Done, Working, Next, "Waiting for <switch> to be switched on"
  (neutral) or Failed (red, the reason in words, Try again).
- Owner: "Almost ready" (`su-25b-almost-ready`) with four steps (Number, Receptionist, Texting, Final checks), then
  "Protect your account" (`su-25c-two-step`) on the split layout: scan a QR code (a made up picture) and type the
  6 digit code before Open my CRM.

## AI model chosen at approval; two step sign in optional (owner, 21 Dec 2026)

- The Zella Voice owner chooses the business's AI model when approving: a required "AI model for this business" select
  in the decision card, labelled the way the Create Business wizard labels models (business/aiModel.js), with the
  platform default preselected and "Ava uses this model to understand callers and decide what to do." The approve
  dialog repeats the choice in words, and the "Create the receptionist" step names it. Production's approved voice list
  (read only) has one model, the platform default; the mock-up adds one example model whose test calls haven't run
  (it can't be chosen). The mock-up shows labels only; the build reads the list from the server.
- Two step sign in is optional for owners (replacing D-334's "required"): "Protect your account" has Skip for now, with
  "You can turn this on any time in Settings, Security.", and the admin's last setup step is "Owner offered two step
  sign in (optional)", which never holds up going live.
