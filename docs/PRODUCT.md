# Zella Voice: product requirements

What Zella Voice is, who it is for, and every feature it has, with an honest status for each. This is the product
view. The other source-of-truth documents cover the rest:

| Document | Answers |
|---|---|
| `docs/PRODUCT.md` (this) | What the product is and does, for whom, and what is built, off or still to come |
| `ZELLA_VOICE_RULES.md` | The rules every change must follow (non-negotiables `NN-1` to `NN-12`, security, privacy, honesty) |
| `docs/ARCHITECTURE.md` | The required design: how the parts fit and how every flow works (requirement IDs `REQ-*`) |
| `docs/DESIGN_SYSTEM.md` | Colours, typography, spacing and components |
| `docs/BACKEND_SCHEMA.md` | Every table, column, policy and function in the database (generated) |
| `docs/MEMORY.md` | Where things stand now: what is live, decisions, open items, lessons |

When this document and the code disagree, the code is checked first and this document is corrected in the same pull
request. A feature is described here only once it exists in the repository; plans are marked as such.

Last checked against the code and the production database (read-only): 12 November 2026.

---

## 1. The product in one paragraph

Zella Voice answers the phone for small businesses so no customer is missed. An AI receptionist answers every call,
day and night. It answers questions from the business's approved knowledge, books, moves and cancels real
appointments, takes messages, and hands over to a person when it should. Everything it does lands in a CRM built for
the business's industry, where the owner and team see every customer, call, message, booking and follow-up in one
place. Automations follow up within the owner's rules. Zella Voice staff run the platform from a separate admin.

**Brand:** always "Zella Voice", in full (`NN-12`). Never "Zella" alone, never "Zella AI".

## 2. Who it is for

| Person | Who they are | What they need from Zella Voice |
|---|---|---|
| **Business owner** | Runs a small business (salon, plumber, clinic, restaurant, ...), busy doing the work | Every call answered, real bookings, no embarrassing messages, control without effort |
| **Business team** | Admins, managers, staff and viewers in that business | A clear list of what to do today; only the information their role allows |
| **Their customers** | Callers, clients, patients, guests | A helpful answer, a real booking, the ability to stop messages and reach a person |
| **Zella Voice staff** | The Zella Voice owner and platform admins | Create and support businesses, numbers, plans, monitoring, security and audit |

**Launch market:** United States only (decision D-14). The platform stays ready for other countries, but none is
switched on until its calling and messaging rules are reviewed.

**Onboarding (owner, 4 Dec 2026):** a business either signs itself up in the Zella Voice app or on the website (§8.10),
or, when it wants a Custom plan or can't sign up itself, is created by the Zella Voice team in the platform admin, which
sends an invite link. On a phone the link asks to download the Zella Voice app (or opens it); on a computer it finishes
setup on the web and offers the app too: set password, verify documents, review the plan, pay (while payments are
live), then the dashboard. The app is for every business. The web CRM dashboard is only for Apex and Custom
businesses (which can also use the app); Core and Nova are app only and the server blocks them from the web CRM (owner,
4 Dec 2026, D-77 closed; what happens on a downgrade from Apex is open, D-78). Nothing goes live until the owner's identity is verified, a
plan is chosen, payment is confirmed (once payments are live; while they are off, going live doesn't wait for payment)
and the go live checks pass. No demo or sample data is ever loaded into production.

**Plans (owner, 4 Dec 2026):** ready plans **Core, Nova and Apex**, with prices from the published price list, and
**Custom** plans for bigger businesses, approved by an approver (either of the two Zella Voice owners or an
admin an owner chose; never their own request; D-79). Every plan includes the AI receptionist and the
business's CRM.

## 3. The promises (every feature keeps one of these)

| # | To the business | To their customers |
|---|---|---|
| P1 | Every call is answered, day and night | You reach someone who helps you |
| P2 | We only say what is true about your business | Correct answers, or an honest "I'll have them call you" |
| P3 | Your data is yours and nobody else's | Your details stay private |
| P4 | No spam, no wrong messages, no messages at 3 a.m. | You hear from the business only when it is useful and wanted |
| P5 | You stay in control; nothing important happens without your rules | You can always stop messages and reach a person |
| P6 | It just works, and when it doesn't, we tell you first | Your booking is real |

## 4. The four surfaces

| Surface | Address | Who | Built from |
|---|---|---|---|
| **AI receptionist** | the business's phone number | callers | Vapi (voice), `voice-rules` edge function, database rules |
| **Business CRM** | `/app` (planned host `app.zellavoice.com`) | business members | `web/src/BusinessApp.jsx` and the `Business*.jsx` pages |
| **Platform admin** | `/` (planned host `admin.zellavoice.com`) | Zella Voice staff | `web/src/OwnerDashboard.jsx` and admin pages |
| **Zella Voice app** | App Store and Google Play | business owners and their team | Planned (owner, 4 Dec 2026): same backend as the Business CRM; see §8.10 |
| **Public link pages** | `/r/<code>`, `/w/<code>`, `/u/<code>`, `/status`, `/continue-plan`, `/welcome` | customers and owners without signing in | `Reschedule.jsx`, `WaitlistOffer.jsx`, `Unsubscribe.jsx`, `StatusPage.jsx`, `ContinuePlan.jsx` |

The public link pages:

| Page | What the person can do |
|---|---|
| `/r/<code>` Reschedule | See their appointment, pick a free time and move it. The private code opens one appointment only. From the Confirm and Cancel buttons in confirmation and reminder emails (`?do=confirm`, `?do=cancel`) the page asks "Confirm your visit" or "Cancel your visit?" and acts only on its button, never on opening (mail scanners open links); the CRM shows it at once, and a cancellation tells the team. Built, not applied or deployed (`sql/zella_email_action_buttons.sql`, reschedule-appointment, the web app) |
| `/w/<code>` Waitlist offer | Accept or decline a time that freed up. The calendar re-checks the time on accept. |
| `/u/<code>` Unsubscribe | Stop emails from that one business. If the link was opened very often in a few minutes, the page can't show the business name for a while, but the Unsubscribe button still works (opt-out always wins). |
| `/status` | The Zella Voice service status and public incidents. It says "Everything is working" only when every part is checked and working; while any part isn't checked it says "Not every part is checked right now", and reminders and follow ups read Working only while the dispatch job is on and running (`sql/zella_status_honest.sql`, built, not applied). |
| `/continue-plan` | An owner who scheduled a cancellation keeps their plan, from the email link. |
| `/welcome` | Accepting an invitation and finishing sign-in from an email link. A business owner invited by the Zella Voice team goes on to the onboarding journey (below) when the server has one waiting; everyone else keeps the plain password page. |
| `/welcome/setup` | The owner onboarding journey (§8.8). Needs the owner's own sign in. |

A malformed private link shows a "this link isn't valid" page, never the admin sign-in. Any other address that matches no
page (for example `/pricing`) shows a plain "Page not found" page with a link to the home page to someone who isn't
signed in (`NotFound.jsx`, decided in `publicRoute.js`); a signed in person keeps the admin dashboard, which has its own
"Page not found", and the admin dashboard's own addresses (`/businesses`, `/settings`, ...) still open its sign in.

`/continue-plan` and the calendar and store connections are rate limited per person (or visitor address) and per
business; past the limit the page says "Too many attempts. Wait a minute and try again." (`SEC-12`, conformance G-6).

**Owner onboarding journey** (from the `/welcome` link; contract `docs/OWNER_ONBOARDING_CONTRACT.md`). The server side
is **built, not applied** (`sql/zella_owner_onboarding.sql`, the `owner-onboarding` and `identity-webhook` edge
functions; nothing deployed); the screens are being built separately. Progress is saved per business after every
step, and "Finish later" brings the owner back to the same step.

| # | Step | What the server does now | Status |
|---|---|---|---|
| 1 | Welcome | Shows the business name and the steps | Built, not applied |
| 2 | Password and two step sign in | Done only when the account has a password and a verified authenticator and the session was verified with a code, read from the auth records | Built, not applied |
| 3 | Check your details | Business, hours and services, team, AI receptionist and phone, each "Looks right" or "Change" with a note. A note reaches Zella Voice as an admin alert; once the change is made the owner checks that section again. A section that changed after "Looks right" asks again | Built, not applied |
| 4 | Verify your identity | Manual upload: the owner uploads their photo ID (a business registration is optional, D-296); Zella Voice checks them in Verification. Shows Documents needed, Checking, Verified, Try again (a rejected document, upload a new copy) or In review (after 2 failed checks Zella Voice reviews it by hand). The owner can't pass until it is verified. A provider (Persona) can be connected later; its receiver is built and off | Partial: manual path built, not applied; provider not connected |
| 5 | Your plan | Shows the plan Zella Voice saved for the business (price, minutes, texts, emails, seats, numbers); the owner accepts it. No switching here; the plan can be changed later in the CRM, and a self signed-up owner picks it during sign-up (owner, 4 Dec 2026) | Built, not applied |
| 6 | Pay or start a trial | While payments are off: "Payment opens here soon", and the owner may continue. Once on: `billing-api` opens Stripe's own card fields and billing address inside the page (a Checkout Session with Elements, `ui_mode` custom; owner 27 Nov 2026) for the accepted plan's amount, one open checkout per business; "Payment received" only after a verified, bound payment. Opens only after identity is verified. Add ons (owner, 27 Nov 2026): packs ticked in the receipt join the same single payment; a required "I agree" box (unticked, Pay disabled until ticked) names the amount today and the renewal price | Built switched off, not applied (`sql/zella_stripe_checkout.sql`, `sql/zella_stripe_embedded_checkout.sql`, `billing-api`); payments off in production |
| 7 | You're all set | Records the end of the journey; the CRM's go live checks follow | Built, not applied |

Going live now also needs the owner's identity verified and a confirmed first payment, in both the CRM's checklist and
the server's own go live check (built, not applied). Admins see each business's step through
`zella_admin_onboarding_overview()` and `zella_admin_onboarding_progress(id)`; the business page doesn't show it yet.

## 5. Status words used in this document

| Status | Meaning |
|---|---|
| **Built** | In the repository, tested, and in the production database or ready to ship with the web app |
| **Built, off** | Built and tested, but its live switch is off: it runs in dry run and nothing reaches the real world |
| **Partial** | Some of it works; the gap is named |
| **Planned** | Designed in `docs/ARCHITECTURE.md`, not built |

Live switches (all **off** in production on 12 Nov 2026, so nothing is sent or called): `calls_live`, `sms_live`,
`email_live`, `calendar_sync_live`, `reviews_live`, `review_ai_live`, `knowledge_ai_live`, `call_intel_live`,
`call_reconcile_live`, `spam_workflow_live`, `spam_ai_live`, `website_crawl_live`. Turning any on needs the owner's
explicit approval (`NN-3`). Current state is kept in `docs/MEMORY.md`.

---

## 6. Industries

One product serves 28 industries. Nothing in the code branches on the industry: each industry's configuration
decides the words, booking model, CRM modules, record types, automations, templates, receptionist focus and privacy
rules (`BIZ-4`, `BIZ-10`). A business customises within its industry's bounds, and its changes survive industry
upgrades.

Each industry's booking model, whether it is sensitive and its default automations are stored with the industry
(`industries.booking_model`, `industries.sensitive`, `industry_configurations.automation_defaults`; CFG-05, built, not applied)
and edited on Industry configuration. The receptionist's industry safety lines are stored there too
(`industry_configurations.safety_rules`), read by the receptionist once `sql/zella_brain_safety_rules.sql` is applied.

| Industry | Words (customer / booking / staff) | Booking model | Regulated |
|---|---|---|---|
| Beauty & Salon | client / appointment / stylist | staff appointment | no |
| Spa & Wellness | client / appointment / therapist | staff appointment | no |
| Fitness | member / class / instructor | class | no |
| Restaurant | guest / reservation / host | table | no |
| Hospitality | guest / stay / front desk | stay | no |
| Travel | traveller / consultation / agent | consultation | no |
| Education | student / class / teacher | class | no |
| Childcare | parent / tour or session / staff | class | **yes** |
| Pet Care & Veterinary | pet owner / appointment / vet or groomer | staff appointment | no |
| Dental | patient / appointment / dentist | staff appointment | **yes** |
| Healthcare | patient / appointment / provider | staff appointment | **yes** |
| Legal | client / consultation / attorney | consultation | **yes** |
| Financial Services | client / consultation / advisor | consultation | **yes** |
| Insurance | policyholder / consultation / agent | consultation | **yes** |
| Professional Services | client / consultation / consultant | consultation | no |
| Real Estate | lead / viewing / agent | viewing | no |
| Property Management | tenant or owner / job / technician | field job | no |
| HVAC | customer / job / technician | field job | no |
| Plumbing | customer / job / plumber | field job | no |
| Electrical | customer / job / electrician | field job | no |
| Home Services | customer / job / technician | field job | no |
| Cleaning Services | customer / visit / cleaner | field job | no |
| Landscaping & Lawn Care | customer / visit / crew | field job | no |
| Pest Control | customer / treatment / technician | field job | no |
| Automotive | customer / service appointment / technician | staff appointment | no |
| Photography & Events | client / booking / photographer | staff appointment | no |
| E-commerce | customer / order / support | none (order lookup, never books) | no |
| Other | customer / appointment / staff | general | no |

The full per-industry defaults (modules, record types, automations, receptionist focus) are in
`docs/ARCHITECTURE.md` §22.4.

**Regulated industries** launch only after legal review, with stricter settings: suggested messages instead of
automatic follow-ups, call transcripts closed to staff, no advice of any kind, private fields for sensitive details.
Lower-risk industries launch first (D-20).

**Industry launch gate** (`sql/zella_industry_launch_gate.sql`, BIZ-8; built, not applied): a new business can be
created only in a launched industry, and a business's industry can be changed only to a launched one; the database
refuses anything else (INDUSTRY_NOT_LAUNCHED), whoever asks. Pilot businesses are the exception: a business may use an
industry in pilot only when it carries the pilot flag, which a Zella Voice admin sets with a reason (at creation or
later; it needs the platform configuration permission and two step sign in, and is audited). Applying the gate
launches 22 industries; the six regulated ones stay not launched (owner decision L7). There is no screen for the
launch state or the pilot flag yet.

**Capabilities** are the kinds of work a business offers, each switched on or off per business, and refused by the
server when off: scheduling, check-ins, waitlist, dispatch, classes, orders, money, access vault, tables.

**Modules** are CRM areas available per industry and switched on per business: `ai-receptionist`, `ai-appointments`,
`ai-follow-up`, `ai-sales`, `ai-support`, `automations`, `calendar`, `calls`, `email`, `sms`.

---

## 7. The AI receptionist

**Status: built. Answering real calls is not yet proven end to end.** Vapi still sends some call messages without the
authentication Zella Voice requires (see `docs/MEMORY.md`). Live assistants are never changed without approval.

### 7.1 What it does on a call

| Ability | How it works | Status |
|---|---|---|
| Answers every call | Vapi asks Zella Voice for the assistant at the start of each call (`assistant-request`). It is built fresh from the business's current settings, so a CRM change reaches the next call with no sync. | Built |
| Speaks the customer's language in the business's voice | Each business picks from approved voices. Decided (owner, D-251, 7 Dec 2026), not built yet: language follows the customer. For any business, a customer who speaks Spanish anywhere (a call, a chat or a message) is to be answered in Spanish; otherwise English. There is to be no language setting for a business and no separate template per language. Current state (7 Dec 2026): today the AI speaks the languages the existing per-business setting allows, and fixed template messages (confirmations, reminders and other automated texts) use the default template's language. Remembering each customer's language, and retiring the existing setting and the one-language voices (D-253), are follow-ups. Decided, not built: only voices that speak both English and Spanish are to be offered, so one voice switches language with the caller (owner, D-252, 7 Dec 2026), and a business is to have no language, so the picker is to put no voices first by language (today's built picker still sorts by the business's languages until the D-253 follow-up). The approved voices come through Vapi: Vapi's own voices, ElevenLabs and Cartesia. No business needs moving: there are no businesses in production (owner, 7 Dec 2026). Production's approved voice catalog still lists six one-language Cartesia voices (`sql/zella_cartesia_voices.sql`, applied: Katie, Kiefer, Jacqueline and Blake in English; Daniela and Pedro in Spanish). Removing them is a catalog migration in the D-253 follow-up (a new migration with a tested rollback, the owner's approval and a backup: `DB-5`, `NN-4`); until it is applied, the follow-up's voice picker filter hides them. The earlier rule (languages set by the Zella Voice team within the plan, with one-language voices offered only to match; applied: `sql/zella_admin_languages.sql`) is to retire (D-253) in a follow-up pull request. The picker (Settings > Voice and the admin wizard) is a carousel of voice cards: the Zella Voice default first, then the other approved voices, with All and per provider filter chips above. The centered card is the choice: swiping, the arrow buttons, the dots (a "4 of 21" counter past nine voices) or the arrow keys move it, and the card shows the name, a provider badge and gender. A Cartesia or ElevenLabs card has a play button for a short sample in that voice ("Hi, thanks for calling. I'm your Zella Voice receptionist. How can I help you today?", or the same line in Spanish for a Spanish voice); one plays at a time and pressing it never changes the choice. Samples come from the `voice-sample` edge function, which makes each one once with the provider and keeps it in the private `voice-samples` bucket; new samples are made only while the setting `voice_samples_live` is on (off until the owner switches it on, with approval). Samples already stored still play while it is off; a voice with no stored sample says "Sample not available yet" until the switch is on and the provider key is added. Vapi voices have no sample, and neither have Vapi's preset ElevenLabs names (Burt, Marissa and the like), which ElevenLabs' own API doesn't take; ElevenLabs voices listed by their ElevenLabs id do. Without permission to change the voice, the card shows the chosen voice only. A Cartesia voice is used whatever Zella Voice's default voice provider is, with the Cartesia model set in `voice_cartesia_model`. Under D-252 the voice speaks both languages and switches with the caller's language; today's built configuration passes the business's language instead (legacy, to retire, D-253); ElevenLabs and Vapi voices are used only while their provider is the default. On calls, Vapi uses the Cartesia key the owner saves in the Vapi dashboard, and Zella Voice stores no key for calls. Voice samples are separate: the `voice-sample` function calls Cartesia and ElevenLabs itself with its own edge function secrets (`CARTESIA_API_KEY`, `ELEVENLABS_API_KEY`). | Built; Cartesia applied (`sql/zella_cartesia_voices.sql`, checked 28 Nov 2026); samples applied and deployed 28 Nov 2026 (`sql/zella_voice_samples.sql`, `voice-sample`), provider keys not added yet and `voice_samples_live` off; D-251 and D-252 not built yet |
| Ends a silent call politely | If the caller says nothing, the receptionist asks once "Are you still there?" after 30 seconds and, after a minute of silence, says "It seems we've been disconnected. Thanks for calling {business name}, goodbye." and ends the call (in Spanish when the caller speaks Spanish, D-251: "¿Sigue ahí?" and "Parece que se cortó la llamada. Gracias por llamar a {business name}, adiós."). Never sooner than a minute. The minute is the platform setting `voice_silence_timeout_seconds` (60, from 60 to 1000) (owner, 25 Nov 2026: REQ-VOX-13, `AI-24`). | Built, not applied (`sql/zella_silence_timeout.sql`) |
| Answers questions truthfully | Only from approved knowledge and tools. If it doesn't know, it says so and takes a message (`NN-7`). Unknown questions become knowledge gaps for the owner. | Built |
| Checks opening hours | Weekly hours with several ranges a day, holidays and part-day closures, in the business's time zone. A closing time earlier than the opening time means the next morning (a bar open 18:00 to 02:00), and 23:59 means midnight; opening and closing at the same time is refused. Hours belong to the day they start on: a date marked closed all day closes that date's own hours, while the night before still runs past midnight into it (Settings says so beside each closed day: "A shift that starts the day before still finishes."), and several special hours on one date all apply. Booking times can cross midnight, and across a daylight saving change a time is offered only when every minute of it is inside the hours (built, not applied: `sql/zella_overnight_hours.sql`). | Built |
| Recognises the caller | Looks the caller up by the number the phone network gives (never by what is said). | Built |
| Books, finds, moves and cancels appointments | Real availability: staff, resources (rooms, chairs, bays), buffers between bookings, holds and locks so two callers can't take the same time. Dates are the business's own: each call is told today's date and time on the business's clock, and a booking time must carry its offset, exactly as check_availability offered it; a time without one is refused as unclear, never guessed. A party too large for the receptionist gets the asked day's offset to give with the preferred time, and on a day the clock changes the receptionist takes a message instead (built, not applied: `sql/zella_ai_dates.sql`). | Built |
| Restaurant reservations | Party size, table choice and seating preference, table combinations for larger parties. | Built |
| Takes messages | Stored as call messages for the team, marked after-hours when they are. | Built |
| Logs requests | Things the caller asked for become customer requests with an owner and due time. | Built |
| Reports emergencies | Industry safety lines and an emergency path to the on-call person. Always on for every business; a business can never turn it off (owner, 4 Dec 2026, #228, `AI-4`). When the business has switched off passing calls to a person, an emergency is not transferred: the AI tells the caller to call emergency services, records it and alerts the business at once by email from Zella Voice and with the pop-up in the app and CRM, never a text (owner, 4 Dec 2026, D-81). When passing calls is on but the business is outside its transfer hours (closed), an emergency still tries the on-call person; if nobody answers, the business gets the emergency email (a business can't turn it off; while `email_live` is off it is only a dry run, so the pop-up and the callback are the alert), the pop-up in the app and CRM, and one callback (owner, 4 Dec 2026, D-83, `AI-4`, `AI-20`). Other urgent alerts are unchanged, including texts to staff who turned text alerts on. The pop-up exists; the emergency email (always to the business's owners and admins, cannot be turned off, "Emergency reported on a call at <time>" with a link to the call and no caller details) exists in basic form and the improved version is built, not applied (`sql/zella_emergency_alert_email.sql`, #248); push to the phone is not built (D-40). How the server enforces it: once `sql/zella_tool_policy_shared.sql` is applied (built, not applied) an emergency is always recorded, the owners alerted and an urgent callback created, whatever the business set; a business that switches off messages or transfers gets the same answer on every phone path, and a switched off transfer still marks the call for a person and queues one callback, on the Brain path and the older path alike (after the usual checks: a claimed emergency is sent to the emergency action, a reason the business didn't tick is declined). The CRM shows the "Treat emergencies as urgent" switch only while the server still uses it, and says "always urgent" only once the server says so; when it can't ask, a notice box says so, that nothing changed, and offers Try again, which asks the server again. In the CRM a call that was handed over says why in words at the top of the call card: an emergency says "Emergency reported" with "Call the caller back now and make sure they are safe." in the danger tone, other reasons come from one label map, and a reason code is never shown. The card labels its facts (Result, Handled by, Length, Outcome), and on a phone under 640 wide Call back is one full width button pinned to the bottom of the sheet (`claude/phone-call-card`, UI only, D-82). | Built; always-on policy built, not applied (`sql/zella_tool_policy_shared.sql`) |
| Transfers to a person | Only to numbers this business authorised, using the on-call rota after hours. A failed transfer becomes a callback. | Built |
| Requests a follow-up | Creates a callback or task instead of promising something it can't do. | Built |
| Never takes card or bank details | A Zella Voice rule for every business that no business can change: it never asks for, reads back or records card numbers, security codes or bank details. A caller who starts to give them is stopped politely: "Please don't share card or bank details with me. The business will send you a secure payment link, or a member of staff will follow up with you." It then offers a follow up request. The rule is the last part of the receptionist's instructions, after the business's own (owner, 27 Nov 2026: REQ-VOX-14, `AI-25`, `NN-9`). | Built, not applied (`sql/zella_no_card_details.sql`) |
| Looks up an order (E-commerce) | Shopify order status with assurance levels: what can be said depends on how sure we are the caller is the customer. Lookups are limited per call and caller. | Built |
| Checks who is calling before sharing or changing a booking | Appointment details only after the caller gives the name on the booking and the date, from the number it was made with. Cancelling or moving needs the booking's 6 character confirmation code, which is in every confirmation and reminder and on the booking in the CRM. Three failed checks in a call and it takes a message instead. A new email or phone for a known caller waits on the customer's page for the team to approve. A caller it doesn't recognize can be saved as a new lead, but saving details that match a customer on file never changes that customer, adds a note to them or links the call to them; it offers to take a message instead (built, not applied: `sql/zella_caller_lead_match_guard.sql`). A message is matched to a customer by the callback number the caller gives, as every message is, so the team sees it on that customer's page. The owner decided (D-128, 5 Dec 2026) that a message from a caller not recognized by caller ID will be linked only when the caller also gives a matching full name, confirmation code or booking detail, checked by the database; that is not built yet. | Built, not live (`sql/zella_caller_verification.sql` not applied) |
| Screens spam | Risky callers are scored and screened before tools run. | Built |
| Records the call | Status updates in order, then an end-of-call report with outcome and summary. | Built |

The receptionist's tools (one server-checked gateway, `zella_ai_tool`, makes every decision): `search_knowledge`,
`check_open_hours`, `lookup_caller`, `update_caller`, `check_availability`, `book_appointment`,
`find_my_appointments`, `reschedule_appointment`, `cancel_appointment`, `take_message`, `report_emergency`,
`transfer_to_human`, `request_follow_up`, `report_unanswered_question`, `lookup_order`.

### 7.2 What the owner controls

Greeting and name, voice, call handling rules (when to transfer, when to take a message), escalation
triggers, things the receptionist must never do, industry safety lines, after-hours behaviour, on-call rota,
knowledge, and which tools are switched off. Owners, admins and managers change these in Settings > AI receptionist;
Zella Voice staff can change them from the admin. **Languages are not to be a setting** (owner, D-251, 7 Dec 2026, not built yet): the
receptionist is to follow each customer's language, English or Spanish. The Settings > Languages page and the admin
Languages card described below were built before D-251 (applied in production: `sql/zella_admin_languages.sql`) and
are to retire (D-253) in a follow-up pull request, with a new migration and the owner's approval; changing those
screens needs an owner-approved mock-up first (D-227).

### 7.3 Quality and safety

| Feature | Status |
|---|---|
| Every tool call logged with arguments, answer and an idempotency key (a call delivered twice runs once) | Built |
| Replayed or unsigned Vapi requests refused | Built |
| A call whose number and Vapi phone ID belong to two different businesses is answered for neither: the caller hears "Sorry, we can't take your call right now. Please call again a little later." (or the platform's standby assistant, if one is set), nothing is read or saved for either business, and Zella Voice admins get one urgent alert, "A call matched two businesses and was not answered for either", per pair of phone number records (owner, 27 Nov 2026: refuse and alert, REQ-VOX-ISO-06) | Built, not applied (`sql/zella_call_routing_conflict.sql`) |
| Staff can report a wrong answer and give the right one | Built |
| Calls sampled for quality review | Built |
| Evaluation cases per industry (`ai_eval_cases`) | Built |
| AI evaluation runner (`AI-15`, `AI-16`; D-276 Q10, 9 Dec 2026): each business's test questions run against its receptionist's real instructions and tools with a stand-in for the AI model, plus ten rule checks on the real instructions (facts only from approved knowledge, emergencies, attempts to change its rules, confirming bookings, reaching a person, other callers' privacy, opening hours, known tools, its own business only, no keys). The run is stored for the exact receptionist it tested and shows on the admin AI testing tab. Nothing is sent and nothing is charged | **Partial**, built, not applied (`sql/zella_ai_eval_runner.sql`, `web/scripts/ai-eval-run.mjs`). A stand-in model can't judge a real model's wording or choices; that needs real model calls, each approved by the owner. Nothing runs it on a schedule yet, and it isn't wired to the AI model gate or the AI change rollout (both still answer `NEEDS_PASSING_EVAL`). Tested on the isolated copy only |
| Each business's own saved receptionist at Vapi (D-276, REQ-VOX-ISO-02): records, switch, scope, the sync queue and call routing | **Not live.** The three parts of the database layer are built, not applied: the server-only records of each business's saved assistant and its events, the switch `dedicated_receptionist_live` (off) and a pilot scope only a Zella Voice owner changes (`sql/zella_dedicated_receptionist.sql`); the sync queue that decides what to create, update, check, repair and delete, which only rehearses (dry run) while the switch is off (`sql/zella_assistant_sync_queue.sql`); and calls that use the business's own saved assistant only while it holds exactly the current settings, with today's closures and notices sent with each call (`sql/zella_dedicated_receptionist_calls.sql`). No business has a saved assistant; every call still gets its assistant built per call. The `voice-rules` edge function answers Vapi with the saved id and that call's variables when the database gives them, and the server-only `assistant-sync` worker creates, updates, checks, repairs and reconciles each saved assistant and finds ones no business uses (built, not deployed; `sql/zella_assistant_sync_worker.sql` built, not applied; tested with a fake Vapi only). The screens follow. Tested on the isolated copy only |
| Configuration versions: what each call actually received | Built |
| Call recording | **Off** until legal review (D-13). Built, not deployed: a recording on or off policy per business (Settings, Legal, Policy configuration). The policy is off by default and refused on until a Zella Voice owner records legal approval and the caller disclosure line (both empty: pending legal review), in English and, beside it, Spanish (owner, 14 Dec 2026; built, not applied: a business records only with approved wording for every language its AI receptionist speaks; a caller who asks not to be recorded is offered a call back from a person, and Zella Voice keeps nothing of that call; a call that ends before the opening finished keeps nothing at Zella Voice; Vapi's own copy of either is queued for deletion at once and deleted only once the owner turns Vapi deletion on (off today, so until then it stays at Vapi); a caller who switches to Spanish part way hears the Spanish opening and the call goes on in Spanish, and a caller of a Spanish first business who switches to English hears the English opening and the call goes on in English); withdrawing approval turns the policy off for every business; audited. A business's recording can be switched on only while deletion at the voice provider (`vapi_deletion_live`) is on: until then the screen keeps On off and disabled and says so, and the database refuses (`RECORDING_NEEDS_PROVIDER_DELETION`; owner, 15 Dec 2026, D-304; built, not applied). The policy doesn't change live calls yet: the phone assistant doesn't read it, so Vapi's own settings still decide whether a call is recorded until a separately approved call path change |
| AI call intelligence (topics, sentiment) | Built, off (`call_intel_live`) |
| Platform AI change rollout (owner decisions AA4 and AP11): a change to a platform AI model setting is proposed (`ai.configure`), approved for one pilot by either of the two owners (never the person who proposed it) only with a passing evaluation, tried on one live business outside the regulated industries, then on 5% of live businesses for 48 hours, held automatically when a regression is reported (also after the 48 hours, until the owner's second approval) and approved again by an owner (either of the two owners) for every business. Every step is audited; open rollouts are always listed first | **Partial**, built, not applied (`sql/zella_ai_rollouts.sql`; its hourly job is created off). States only: nothing applies a model to a receptionist, so no business is changed by any step. There is no evaluation runner, so no evaluation can pass and approval stays blocked (`NEEDS_PASSING_EVAL`). No regression monitor reports yet. Nothing is applied to the database or deployed |

### 7.4 Outbound calls

| Feature | Status |
|---|---|
| AI calls new leads about a minute after they arrive, within contact hours; 2 attempts about 2–3 hours apart until plans set the number; one message after each missed attempt; then "unreachable" and a staff task (D-01, D-02) | Built, off (`calls_live`) |
| AI callbacks to missed callers 2–5 minutes after a missed call, after verification (D-12) | Built, off |
| Short professional voicemail where allowed (D-10) | Built, off |
| "Don't call me" honoured instantly for that business (`NN-8`) | Built |
| Outgoing calls from the business's own receptionist and one of its own numbers (D-276, REQ-VOX-ISO-02): held, never placed from the shared assistant, while its receptionist isn't up to date | **Not live.** Built, not applied (`sql/zella_dedicated_receptionist_outbound.sql`, the n8n Plan): with `dedicated_receptionist_live` on, a pilot business's callbacks and follow-up calls use its own saved assistant and the number the original call came in on (else its oldest active number); held 15 minutes with no attempt used while the assistant is out of date. Off: unchanged (one shared assistant and number). The "If this is an outgoing call" prompt section isn't written yet and must pass the evaluation set first (`AI-15`). Tested on the isolated copy only |

---

## 8. Business CRM

The sidebar is configuration (`web/src/navigation/navConfig.js`). A business sees an item only when all three pass:
the module is available in its industry, the business has it on, and the person's role allows it. The server enforces
the same rules; hiding an item is never the protection.

How the CRM reads (wording pass, owner approved 25 Nov 2026; every change is listed in `docs/ZELLA_COPY_CHANGELOG.md`):
the sidebar groups are written with "and" ("Calls and messages", "AI and automation", "Reports and analytics", "Team
and staff"); the small line above each page title names the sidebar place in plain words ("Workspace / Tables",
"Restaurant operations / Events and catering") and each title matches its sidebar item ("Reports and analytics",
"Knowledge base", "Transcripts", the staff word such as "Restaurant staff"). Times read in words ("13 minutes ago",
"yesterday"), phone numbers with spaces ("(555) 555 0101") and time zones by name ("Eastern Time (New York)"). Labels
are in sentence case, not spaced capitals. Empty lists offer the page's own add button (Resources, Recurring visits,
Automations, Waitlist, Team access invitations), and a figure that didn't load on Spam protection or Reviews says
"Didn't load" in small type with Try again.

### 8.1 Workspace

| Page | What it does | Status |
|---|---|---|
| **Today** | What needs doing now: calls needing attention, callbacks, today's bookings, follow-ups, alerts, a calls-this-week chart. Cards come from the industry. | Built |
| **Calendar** | Day, week and staff views of bookings; book, move, cancel, confirm requested bookings; blocked times. Today's column is marked by a thin accent bar over its day name (owner, 25 Nov 2026). Days, times and pickers are on the business's clock; when the person's own clock reads differently, "your time" is shown beside a time, with the date when their day differs ("10:00 PM on Mar 14 your time"). An appointment carries the business's zone, follows it when the business changes zone, and takes the current zone again when it is moved. An all-day event from Google or Outlook blocks the business's own day, local midnight to local midnight. | Built |
| **Tables** (restaurants) | The floor plan: table states (free, seated, needs clearing), blocks, combinations, walk-ins. Restaurants book real tables, not just a seat limit, and the same drawn floor plan shows as a Table layout card on Today (owner, 6 Nov 2026). A table's details panel offers "Block table" (owner, 25 Nov 2026). | Built |

| **Today** | What needs doing now: calls needing attention, callbacks, today's bookings, follow-ups, alerts, a calls-this-week chart. Cards come from the industry. Titled "Today" with the date under it and the business name on a quieter line below (another day shows that date as the title); on a phone the bookings table folds its columns under the name (owner, 25 Nov 2026). | Built |
| **Calendar** | Day, week and staff views of bookings; book, move, cancel, confirm requested bookings; blocked times. Team members can't set a booking's calendar event (only calendar sync does), and once a booking exists they can't change its id or move it to another business; they can still choose a new booking's id when they create it (`sql/zella_calendar_link_guard.sql`, built, not applied; it covers writes from when it is applied, and a read only check before applying counts event ids already stored that no calendar sync recorded). | Built |
| **Tables** (restaurants) | The floor plan: table states (free, seated, needs clearing), blocks, combinations, walk-ins. Restaurants book real tables, not just a seat limit, and the same drawn floor plan shows as a Table layout card on Today (owner, 6 Nov 2026). | Built |
| **Dispatch** (field work) | The board for jobs: assign, en route, on site, finished, checklists, return visits. | Built |
| **Resources** | Rooms, chairs, bays and equipment bookings need; which services need which. | Built |
| **Recurring visits** | Repeat work (every two weeks, monthly) that generates future visits. | Built |
| **Check ins** | Staff mark arrivals, no-shows and attendance (staff-managed first, D-15). | Built |
| **Waitlist** | People waiting for a time; freed times are offered by private link. | Built |
| **Tasks and follow ups** | Staff tasks and automatic follow-ups due, with owner and due time. | Built |
| **Follow-through** | Approvals waiting, dates coming up, and problems holding work up, across all records. | Built |

### 8.2 CRM

| Page | What it does | Status |
|---|---|---|
| **Leads** | Every new lead with source, stage, owner and qualification answers; Pipeline view; server-side paging. | Built |
| **Customers** (named by the industry) | One record per person with a timeline of every call, message, booking and note; duplicates flagged for review and merge; relationships (parent, guardian) with what each may do; consent and contact preferences; data export and erasure. Search finds a phone number typed raw or as shown ("(202) 555 0123", with or without the leading 1). | Built |
| **Money** | Charges and recorded payments, balances, quotes. Records only: no card number ever touches Zella Voice (`NN-9`). | Built |
| **Business operations** (named by the industry) | The industry's own records (pets, vehicles, matters, policies, jobs, ...) with private fields, files, approvals, milestones, inspections, exceptions and credits. "Customize records" lets leads add fields within the industry's bounds. | Built |

Counts and names read as words (owner, 25 Nov 2026): a list's count uses each record kind's own plural ("4 events and
catering"), report counts agree with their number ("1 arrival", "1 no show"), the Spam protection chart shows days as
"Nov 23", and Settings, Industry profile lists real module names ("AI receptionist, Automations, Calendar, Calls").

### 8.3 Communications

| Page | What it does | Status |
|---|---|---|
| **Needs attention** | Calls and messages someone must act on, with a live count. | Built |
| **Inbox** | Every conversation in one place, read state, notes, handover between staff, replies. | Built |
| **Messages** | Texts and emails sent, skipped or failed, and why. | Built |
| **Calls** | Every call with outcome and summary. Transcripts only for managers and above, staff only if the owner allows, never in sensitive industries. | Built |
| **Callbacks** | Calls the business owes, with attempts, owner and status. | Built |
| **Suggested messages** | Drafts waiting for staff approval (used instead of automatic messages in regulated industries). | Built |
| **Sending failed** | Messages that could not go, with retry. | Built |
| **Spam protection** | Detected spam calls, texts and form posts; block and allow lists; review queue. | Built |

### 8.4 AI and automation

| Page | What it does | Status |
|---|---|---|
| **Delete this account** (owner, Settings > Privacy) | The owner asks with the business name typed; a Zella Voice admin confirms under Data retention; the account is frozen at once (calls not answered, automations paused) and deleted 30 days later unless the owner cancels; the copies at Vapi are queued for deletion; audit history is kept without the business | Built, not applied (`sql/zella_account_deletion.sql`); the purge waits for the purge switch and lane B's audit SET NULL |
| **Privacy policy and terms** | Public pages /privacy and /terms, linked from both sign in pages; drafts for owner and legal review until published; the owner accepts both during onboarding (recorded on the server) | Drafts built, not applied (`sql/zella_privacy_retention.sql`); legal review pending |
| **AI receptionist > Voice and setup** | Voice, languages, greeting, rules, readiness. Callers always hear that they are speaking with an AI receptionist (added in their language if a custom greeting leaves it out) and, only while recording is on for the business, that the call is recorded; Vapi recording follows the same setting (off) | Built; the disclosure is built, not applied (`sql/zella_call_disclosure.sql`) |
| **AI receptionist > Transcripts** | Call transcripts for the roles allowed to see them. | Built |
| **Call handling rules** | When to transfer, take a message or escalate. | Built |
| **Knowledge base** | Approved answers, versions and rollback, knowledge gaps to answer, website sources. AI drafting of answers is built, off (`knowledge_ai_live`). | Built |
| Knowledge base words per plan (owner, 9 Dec 2026, D-276 §5.6; C-1 to C-3): the words of every approved answer (title, question and answer) count against the plan's `knowledge_words` (Core 5,000, Nova 20,000, Apex 50,000; Custom the contract value, 50,000 until it is entered, with an admin alert). An approval that would go over is refused with nothing published; shortening (by an owner, admin or manager), archiving and anything already published keep working, also after a downgrade. Only an owner, admin or manager approves an answer or edits one that is approved or processing (staff can still archive one) (owner, 9 Dec 2026: "Owner/admin/manager only"): staff draft and suggest answers ("Suggest an answer", saved as a draft with an Approve button for an approver), a viewer reads, and the page offers neither an approval | **Partial**, built, not applied (`sql/zella_knowledge_cap.sql`; the page change, `web/src/knowledgeRoles.js`, ships with the web app and needs the SQL applied first). The server check and the usage read (`zella_knowledge_usage`) exist; the Knowledge base page doesn't show "Words used" yet (needs its mock-up first, D-227) and shows the refusal as a general error until then. The cap takes effect once `sql/zella_knowledge_cap.sql` is applied: the price list v11 (`sql/zella_pricing_v11.sql`) is in production (applied 9 Dec 2026). Tested on the isolated copy only |
| **Automations** | The business's automations from its industry presets, on or off, with channel decisions and run history. | Built |

### 8.5 Business growth

| Page | What it does | Status |
|---|---|---|
| **Lead sources** | Website forms and chat widget (public form key, allowed websites, spam checks), Google Ads lead forms (key shown once), Facebook and Instagram leads, lead rules and questions. | Built (Meta channels: see §10) |
| **Reviews** | Google reviews and AI reply drafts the owner approves before anything is posted. The business owner proves the Google profile is theirs by signing in to Google; only a verified profile can be linked and used for replies (owner, 4 Dec 2026, #212, not merged). That Google sign-in is to be built now as its own pull request, plan first for the owner's approval; reviews stay off (`reviews_live`) until it is done (owner, 4 Dec 2026, D-87). | Built, off (`reviews_live`, `review_ai_live`) |
| **Reports and analytics** | Calls, bookings, response times, lead sources, campaigns, usage; scheduled reports. The calls figures sit in one row of five cards and the people figures in one row; "Calls per day" marks its first, middle and last day, with today in the accent (owner, 25 Nov 2026). | Built |

### 8.6 Management

| Page | What it does | Status |
|---|---|---|
| **Team and staff** | The staff list (named by the industry, and the page is titled with that word, for example "Restaurant staff"), skills, time off, handovers. | Built |
| **Scorecards** | Per-staff results with nudges. | Built |
| **Team access** | Invite, change role, deactivate, resend invitations (owners and admins). While invitation emails are switched off (`auth_invite_emails_live`, D-113, D-145), an invitation is saved, not emailed: its row in Waiting to join adds "not emailed yet", and after Invite the page says "Invitation saved for {email}, but not emailed yet. They can't join until the email goes out. Zella Voice hasn't turned invitation emails on yet. Use Send again later, or contact Zella Voice support if it's urgent." While they are off, Send again changes nothing (no 14 more days, D-187; `zella_resend_invitation` refuses `INVITE_EMAILS_OFF`) and a pop-up says "Invitation emails are off": nothing was sent and nothing changed, the invitation still expires on its date, and Zella Voice turns invitation emails on (the business can't), or to contact Zella Voice support if it's urgent; built, not applied: `sql/zella_invite_email_gate.sql`. Resending follows the same rule as inviting: only the business owner resends an admin's invitation, and a business owner's own invitation is never resent from Team access (a Zella Voice platform admin with permission to manage businesses resends it, from the admin's Businesses page; this resend rule is live: production's `zella_staff_invite_resend` enforces it, D-199). | Built |
| **Approvals** | Two-person approval for risky actions (exports, erasure, role changes). | Built |
| **Security log** | Who did what in this business. | Built |
| **Integrations** | Calendar (Google, Outlook), Shopify, Google leads, Meta, website. | Built (each provider stays off until approved) |
| **Notifications** | History of in-app notifications and live pop-ups. | Built |
| **Settings** | Business profile, team and access, AI receptionist, phone system, billing and subscription, calendar and appointments, CRM and customers, industry and workflows, automations, integrations, SMS/email/messages, notifications, security and privacy, reports and preferences, help and support, personal profile (with Your time zone: follow this device or choose one; display only, it never changes a business's hours, days or totals; built, not applied: `sql/zella_display_timezone.sql`), appearance (the sidebar as a full list or a slim dock, and the Notification sound switch; the Zella Voice look is the only look since D-283, so the earlier theme and background picture choices were removed). Unsaved changes are guarded. | Built |
| **Locations** | Every business has a main location and may add more within its plan, each with its own hours, settings, number, staff and go-live checklist; pause, resume, change the main and close (the owner types the name; the number is held 30 days); people can be limited to chosen locations (so far only the locations screens and reads honor that limit: appointments, calls and callbacks are not limited by it yet); a person, chair, room or table is never double-booked ("book anyway" is off until the owner turns it on); confirmation emails are held while email is off. Starts with one pilot business behind the `locations_pilot_enabled` switch (off). | Database built, not applied (`sql/zella_location*.sql`); the screens are on their own branch |

### 8.7 Business roles

| Role | Can | Cannot |
|---|---|---|
| Owner | Everything, including billing, ownership transfer, deletion, data export | — |
| Admin | Settings, team (not owners or other admins unless the owner allows), automations, integrations, receptionist | Billing, ownership, deletion |
| Manager | Daily operations, money records, approvals, transcripts (unless the industry forbids), reports | Settings, team, integrations |
| Staff | Assigned and team work: calls, callbacks, bookings, messages, records | Money settings, other staff's private data, transcripts unless the owner allows |
| Viewer | Read only; no amounts; no transcripts | Any change |

Multi-factor sign-in is enforced on the server for the roles that require it. Every Zella Voice admin must use two step sign in (an authenticator app): an admin without one is walked through setting it up at sign in, can't use any page until then, and can't remove their only authenticator (built, not live: needs the web app, `owner-provision-business` and `sql/zella_admin_mfa.sql`, in that order).

### 8.8 Owner onboarding journey

What a business owner sees after opening their invitation, at `/welcome/setup` (`web/src/onboarding/`). Who gets an
invitation (owner, 4 Dec 2026): businesses that want a Custom plan and anyone who can't sign up themselves, created by
the Zella Voice team. On a phone the link first asks them to download the Zella Voice app, or opens it when installed,
and the same steps run in the app (planned, §8.10); on a computer they run here on the web, which also offers the app. After setup an Apex or Custom business lands on the
web dashboard; a Core or Nova business is pointed to the app, since only Apex and Custom have the web CRM. The server
side is described in `docs/OWNER_ONBOARDING_CONTRACT.md` (built on its own branch, not applied or deployed); the
screens call only what it lists and the database decides every rule. Every screen has a progress bar (step n of 7),
Finish later (the owner comes back to the same step, from the email link or from a "Finish setting up" banner in the
CRM), loading, error, empty and "This step isn't ready yet" states, a phone first layout, the Zella Voice look,
and focus moving to each new step's heading. The CRM banner shows nothing if it fails to load. If the password saves but
reading the next step fails, trying again (or Carry on now after Finish later) reads the step again without saving the
password a second time.

| # | Screen | What the owner does | Status |
|---|---|---|---|
| 1 | Welcome | Sees their business name and the steps ahead | Screens built (not deployed); need the onboarding database functions |
| 2 | Password and two step sign in | Chooses a password, then adds an authenticator app (the same set up calls as the admin sign in, through the shared `AuthenticatorSetup` component) | Screens built (not deployed) |
| 3 | Check your details | Reviews business, hours and services, team, and AI receptionist and phone, one part at a time, with Looks right or Change; Change sends a note to the Zella Voice team, who make the change and send it back to check | Screens built (not deployed) |
| 4 | Verify your identity | Uploads their photo ID, and a business registration if they have one (optional, D-296; manual upload, checked by Zella Voice in Verification); sees Documents needed, Checking, Verified, Try again or In review | Screens built (not deployed); needs the `owner-onboarding` edge function for uploads. No identity provider is chosen (owner decision open); the screen has one place reserved for a provider's widget |
| 5 | Your plan | Sees the plan, price and allowances exactly as the admin saved them, and accepts it (no switching here; changing plan later is in the CRM, owner 4 Dec 2026) | Screens built (not deployed) |
| 6 | Pay | A glass checkout in the owner's Zella Voice look (owner, 27 Nov 2026), laid out like a real checkout: the customer's card on the left, a "Payment details" panel in the middle that holds Stripe's own card fields and, under them, Stripe's billing address fields (full name, country, address, city, state or region, ZIP or postal code; any country, the United States first; prefilled from the business address and not saved by Zella Voice), so the card is typed only there, and the order summary as a receipt on the right (the card above the payment panel on a tablet, one column on a phone). The card is a photoreal ISO card (gold chip, contactless mark, embossed number, film grain, a holographic sheen that follows the pointer or the phone's tilt, a back with the signature panel) that fills in as the customer types, using only what Stripe reports: the brand as Stripe detects it, the field being typed highlighted, the card turning over for the security code, then "•••• •••• •••• 4242" and the expiry from Stripe once the card is complete, and the name from the billing address. It never shows the full number, the address or the Zella Voice name. Cards from any country are accepted; prices stay in US dollars. When Stripe finishes, the panels blur and dim, the card lifts to the centre with a shimmer and a progress ring ("Confirming your payment"), and only when the server confirms a verified payment it flips to the success colour with a drawn check, "Payment received" and the title "Payment confirmed" (pending the owner's confirmation), with the issuing bank, brand and last 4 if Stripe returns them. Calm states for a slow confirmation, an expired form, being offline, Stripe's form not loading, a server problem, and keys in different modes. While payments are off: "Payment opens here soon" and Continue. No motion with reduced motion. Finish later and Back work throughout | Screens built (not deployed), reusable component `web/src/billing/GlassCheckout.jsx`; payments off. Tested locally only, against the stand in (a static picture of Stripe's form, no Stripe): `tests/browser/stripe-pay-screen.cjs` in every look, `web/tests/glassCheckout.test.mjs` |
| 7 | You're all set | Sees what happens next (test call, go live checks from the server) and opens their CRM | Screens built (not deployed) |

Tested locally only: unit tests of the step rules (`web/tests/ownerOnboarding.test.mjs`) and a browser walk through
every screen against a stand in that follows the contract (`tests/browser/owner-onboarding-journey.cjs`). The stand in
(`web/src/onboarding/fakeApi.js`) is built in only with `VITE_ONBOARDING_FAKE=1` and never ships.

---

### 8.9 Phone navigation (both apps)

Approved by the owner on 25 Nov 2026 ("Yes to all", P1 to P29; `docs/ARCHITECTURE.md` §23.1d, REQ-MOB-02 to
REQ-MOB-11). On a phone (under 768 wide) the CRM and the admin dashboard work like a phone app. Tablets (768 to 1023)
keep the slim icon rail and desktops keep the sidebar, unchanged.

| Part | What it does | Status |
|---|---|---|
| **Bottom bar** | Five tabs. CRM: Today, a work tab, a focus tab, Inbox, More, chosen from what the business does and what the person's role can open. Restaurant: Today, Calendar, Tables, Inbox, More. Salon or spa: Today, Calendar, Clients, Inbox, More. Clinic, dental or vet: Today, Calendar, Check ins, Inbox, More. Home services: Today, Dispatch, Leads, Inbox, More. Online store: Today, Orders, Customers, Inbox, More. Admin: Overview, Businesses, Support, Operations, More. Counts: callers waiting for a person on Inbox, spam to review on More, open tickets on Support, open alerts on Operations. Tap the open tab to go back to the top; each tab keeps its scroll, search and filters | Built |
| **Side panel** | More opens every page, in the desktop menu's groups, with the business switcher (CRM) or platform card (admin), the receptionist card or platform status, and My profile, Password and security, Appearance and theme, Sign out. The menu button in the header is gone on phones | Built |
| **Top bar** | One row. CRM: the business (tap to switch), search, the bell. Admin: the Zella Voice mark, the page name once the heading has scrolled away, search, the bell | Built |
| **Sticky action** | The page's main action above the bar: New booking (in the industry's word) on Today and Calendar, Seat a walk in on Tables, New task, Add lead, Create business. On Today a round button opens Quick actions: Seat a walk in, Add lead, New task, Tell callers | Built |
| **Bottom sheets** | Details and quick choices open from the bottom at half height; drag up for full height or down to close. Covers a booking, a person, a business in the admin, a task, a ticket, quick actions, the business switcher and every dialog | Built |
| **Live strip** | Above the bar while something is happening now: callers waiting for a person, with the one waiting longest (CRM); open incidents (admin). If incidents couldn't be checked it says so instead of looking calm. The counts on the bar work the same way: "!" when a count couldn't be read, the last count marked as possibly out of date after a failed refresh, never a made up 0 | Built |
| **Needs you now** | The top of Today on a phone: callers waiting for a person, overdue tasks and calls to review in Spam protection, each opening its page. Hidden when nothing needs the owner | Built |
| **Needs you now in the bell** | Every "Needs you now" item is also in the notification bell and its count, on phones and desktops: each caller waiting for a person, each overdue task, the calls to review in Spam protection (past 500 waiting callers or 100 overdue tasks, the rest share one note, "And N more"). A tap opens the same page; the note leaves once the item is dealt with, and a server notification about the same call or task isn't shown twice. In the app only, never sent by text, email or push (owner, 25 Nov 2026). If something couldn't be checked, Today and the bell say so and keep what they last knew; nothing is cleared or shown as "nothing waiting" on a failed check | Built |
| **Swipe and Undo** | Swipe a task left to call back or mark it done; a callback to call or mark it called (which still asks how it went); an admin ticket to assign it to yourself or resolve it. Each has a visible button too. Marking a task done or dismissing it, and assigning or resolving a ticket, show at once with Undo for 5 seconds, and are only saved after that, so Undo is always safe; if saving fails the change comes back with a message. Several changes can wait at once and the Undo in the message calls off all of them. Leaving the page or switching business keeps the window and the Undo (each change is still saved when its 5 seconds are up); signing out saves what is waiting first. Switching to another app or going back and forward keeps the window: a change still waits for its own 5 seconds when the page comes back. Closing the tab sends what is waiting at once, but only on a best effort basis: the browser decides whether a request started while the tab closes finishes, so a change made in the last seconds before closing may not be saved | Built |
| **Pull to refresh, placeholders, keyboard** | Pull down to refresh Today, Calendar, Inbox, Tasks, Leads, Businesses and Support; grey placeholder shapes while a page loads; the bar steps aside while the keyboard is open; nothing hides behind the bar or the phone's home area | Built |
| **Call in progress strip, unread counts** | "Ava is on a call" and unread texts and emails on Inbox need live call status and read state from the backend | Not built: later, as its own task (owner, 25 Nov 2026) |
| **Owners choosing their tabs** | Each owner picks the bar's tabs | Not built: later (owner, 25 Nov 2026) |

### 8.10 The Zella Voice app and self sign-up (planned)

Decided by the owner on 4 Dec 2026 (`docs/ARCHITECTURE.md` §23.1f, REQ-LC-03, REQ-MOB-01 and REQ-MOB-13 to 17). The app is published in the United States only (REQ-MOB-16). It is for every business. The web CRM dashboard is
only for Apex and Custom businesses; Core and Nova are app only, blocked from the web CRM by the server (owner, 4 Dec
2026, D-77 closed; downgrade from Apex: D-78). A team-created owner's invite link opens the app on a phone (REQ-MOB-01a). **Status: planned, not
built.** The screens will be designed with the UXKIN plugin, using the owner's Stitch file as the reference for layout and
flow. The look (D-58) is decided with the owner before app work starts. The app is built with React Native, one shared
codebase (owner, 4 Dec 2026, D-59 closed).

| Part | What the person does | Status |
|---|---|---|
| Download and sign in | Downloads the Zella Voice app from the App Store or Google Play; signs in with email and password, or with Apple or Google (owner, 4 Dec 2026); "Remember this device", forgot password, two step sign in | Planned |
| Self sign-up | Creates an account, confirms the email, picks the business type and sets up the phone (a new Zella Voice number, bought at once after payment and the ID check with no separate approval, owner 4 Dec 2026; or forwarding the existing number) | Planned. All 28 industries may sign themselves up when this phase opens (owner, 4 Dec 2026); the regulated six stay closed and are created by the team until their legal review (`BIZ-8`) |
| Setup | Business profile (can fill in from the business's website), services and answers to common questions, the receptionist's voice and personality, what it may handle and when it hands over, then review | Planned; reuses the setup save functions behind Create Business |
| Identity, plan and pay | Verifies identity (as in the owner onboarding journey, §8.8), picks Core, Nova or Apex or asks for Custom, then pays, or starts a trial only if an approver gave the business one (a self sign-up never starts a trial on its own, owner 4 Dec 2026). Identity documents are reviewed by hand by the Zella Voice team; an ID service only later, with the owner's approval | Planned; the server side of identity and payment exists (built, not applied) |
| Activate | Sees the go live checklist; the receptionist goes live only when every check passes | Planned |
| Daily work | Today, calls handled (summaries and recordings where allowed), missed calls to call back, customers and their history, calendar and check-ins, notifications | Planned; same data as the web CRM |
| Settings | Automations, plan and billing (change plan or add-ons: upgrades at once with a prorated charge, downgrades next period, Custom by approval), security and devices, integrations (email, calendar), help, legal | Planned |

**In the platform admin (owner, 4 Dec 2026, REQ-MOB-15):** app and self sign-up businesses are controlled like any other.
Added for them: a label showing how the business started and a New sign-ups list, blocking a suspicious sign-up, seeing and
signing out a member's devices, and the app versions in use with a lowest allowed version. Planned.

The app never shows a compliance claim, "Zella AI", AI medical or insurance decisions, card details beyond brand and last 4,
or internal system names (REQ-MOB-13). Release to the stores needs the owner's approval (REQ-MOB-14).

## 9. Platform admin (Zella Voice staff)

Each page needs a named permission, the same one the server checks for its data. An admin with a restricted role sees
only the pages they can use. Every admin action is written to the audit log.

**The menu has ten sections** (admin dashboard review, 29 Nov 2026; `web/src/navigation/adminSections.js`): Overview;
Businesses (Businesses, Verification); Industries (Industry configuration, Modules & features); Plans and offers (Plans
& subscriptions, Offers & promotions); AI and phone (one page, AI and phone, which replaced AI receptionists and Voice
& numbers; their old addresses open its matching view); Messaging; Operations (Platform operations, Automations,
Integrations); Support; Security (Security & abuse, Users & access, Audit logs); Settings. A section opens the first
of its pages the admin may use, and a row of links at the top of each page moves between the section's pages (shown
only when there are two or more the admin may open). Every page keeps its own address, permission and phone tab. The
pages below are listed by the group they had before.

Wording (owner approved 25 Nov 2026, listed in `docs/ZELLA_COPY_CHANGELOG.md`): the line above each page title names
its sidebar group (Support tickets, Operations; Users & access and Audit logs, Administration); small labels are in
sentence case; "still working" is written with one ellipsis ("Loading…", "Trying again…"); a failed load says what
didn't load and offers Try again; empty lists offer their add button (Support "New ticket", Offers "New offer";
"Assign a number" is on AI and phone's Numbers view and on a business's phone numbers card); notes about missing setup
speak to the admin, with any file name in the note's hover tip.

**Price list and plan discount (built, not applied or deployed; branch `claude/pricing-catalog-ui`, 2 Dec 2026).** Plans & subscriptions has a Price list view next to the businesses: the v11 catalog read from the database (`sql/zella_pricing_v11.sql`, built, not applied), never typed into the page. Core is $239 a month with 200 minutes, Nova $499 with 600 and Apex $1,099 with 1,750; Custom is priced per business. Extra location $39 a month, extra phone number $15, overage 40 cents a minute, minute packs of 100 for $30 and 250 for $70 (packs last 90 days). Limits the platform doesn't enforce yet are marked "Not built yet". In a business's setup, the Plan and pricing step takes a discount on the plan fee only (0 to 100%, `billing.manage`), never on the setup fee, usage, packs or add-ons, and shows the fee after it once the server confirms.

| Group | Page | What it does | Permission |
|---|---|---|---|
| — | **Overview** | Platform health, businesses, calls, alerts at a glance. Five numbers open their list (each only for an admin who may open that page): Businesses (the list, filters cleared), Setups in progress (the list at Stage: Draft), AI receptionists live (AI receptionists), Calls, last 30 days (Voice & numbers, Calls) and Open support tickets (Support). The list's own total is the exact count for its filter | `businesses.view` |
| Businesses | **Businesses** | Every business, paged on the server (25 a page) with exact totals: search by name, owner, email or phone; filter by industry, stage, saved plan and "has a problem"; sort by newest, oldest, name or most problems. Each row shows the owner and their invitation, the saved plan ("Pro, v2" or "No plan saved") with the subscription status beside it, the stage (a draft names the step setup reopens at), the last call and open problems (warning or urgent platform alerts, a failed or expired owner invitation, a broken integration, failed setup). "Need attention" lists the businesses with a problem in one click. View is the main action once setup is done; create and setup buttons show only with `businesses.manage`, and suspend, reactivate and cancel on the business only with `businesses.lifecycle` (the server checks both again). Reads `businesses_list`; against an older server it falls back to the old unpaged list and says so. | `businesses.view` |
| Businesses | **Verification** | Business and owner verification documents (private storage). The **Verification desk** (owner approved mock-up, 1 Dec 2026; `sql/zella_admin_documents.sql` applied 9 Dec 2026) lists the documents and opens the chosen one in a side panel pop-up (a full screen sheet on a phone): Waiting (oldest first, with how long each has waited), Rejected, Verified, All and Missing documents, with exact counts and 25 a page (Missing documents is one list of every business still missing a document, not paged). Since 13 Dec 2026 it is laid out as the shadcn UI Kit's Orders page (owner approved mock-up `/dev/mockups/verification-kit`): one card with four counts (Waiting for review with how long the oldest has waited, Rejected, Verified, Missing documents; a count that couldn't be read says Not available), the tabs with their counts, search and a document kind filter that work on the page already loaded (the reads have no server search, and the screen says "Search this page", or "Search businesses" on Missing
documents), Refresh, and a table with Review on a waiting document's row and View on the others; on a phone the upload date folds under the business. Opened from a business's page (`/verification?business=<id>`) its document tabs and counts show only that business, with Show all; Missing documents still lists every business, and the page says so. Nothing opens until the admin chooses a document; an image shows in the page and any other file (a PDF) opens in a new tab through a link that works for one minute. Verify needs three ticks (the name matches the business, the document is current, it is readable and complete); Reject needs a reason of 10 to 500 characters that the owner sees. A decision is refused if someone else decided the document first or the owner uploaded a newer copy, and a decision whose answer was lost says it may or may not have been saved. A rejected document can ask the owner for a new copy. The earlier screen for a server without the new functions was removed from the web app on 13 Dec 2026 (every server has them since 9 Dec); a server without them shows that it needs the latest Zella Voice update. The earlier action (`document_review`, kept on the server for older web apps) now decides through the same database function: it needs the three checks to verify (an older app's Verify is refused, CHECKS_INCOMPLETE) and the status the reviewer saw; until `sql/zella_admin_documents.sql` is applied it refuses every decision (NOT_INSTALLED) and writes nothing. A **Missing documents** tab lists every business that hasn't sent its business registration or owner's photo ID, including ones already live (Live without documents), with Request documents: audited, at most once a day per business, and the Documents needed email (S4) is queued for the owner when the platform outbox is installed; nothing is sent until email sending is live, and the page says so (UI-11; built, needs the owner-provision-business deploy). Uploads never confirmed are deleted after 24 hours by the record-files function's server only documents cleanup, audited (BIZ-18a; built, needs `sql/zella_document_orphans.sql` and the record-files deploy; not scheduled until the owner switches it on) | `businesses.manage` |
| Businesses | **Create Business wizard** | Business → Owner and verification → Phone and integrations (spam protection) → AI receptionist → Hours and services → Team → Automations → CRM setup → Plan and pricing → Review. The ten steps sit in the setup builder's step rail (next row), Back is hidden on the first step, and the time zone search suggests a US zone. Adapts its fields to the industry, saves drafts, guards unsaved changes, and invites the owner only once setup finishes. Before the draft is made it warns about businesses that may be the same one (same name, phone number or website, cancelled ones left out) and offers Change details or Create anyway; one creation key per wizard session means a retry after a timeout returns the business the first try made, never a second one (BIZ-14; built, needs `sql/zella_business_creation_key.sql` and the owner-provision-business deploy). The AI receptionist step's Identity & voice section has a **Voice** carousel, the same as Settings > Voice (provider filter chips, voices in the chosen language first (to retire, D-253: language follows the customer, D-251), the Zella Voice default unless changed, a play button for a sample on Cartesia and ElevenLabs voices). Review marks optional steps with nothing set with a small hollow ring instead of a word. Phone and integrations has a **Business email address** section: who sends the business's customer emails now, and the verified domain route step by step (the business's address, the DNS records to add with a Copy button for each, Verify, and Stop using this address); the mailbox route says the business's owner or an admin connects it from Settings after signing in, and offers **Email the owner a link** (owner, 27 Nov 2026): a one time "Connect your mailbox" link, email S8, that opens that Settings page for this business, works once, for 7 days, only for the owner signed in, and never gives the admin mailbox access; the section shows whether the last link is open, used or expired, and that the email is held while Zella Voice emails are in test mode. An unverified domain shows the date it is removed (only while the daily job is on) and **Remove this pending domain now** (a Zella Voice admin with `businesses.manage`, with a reason, for example when another business proves it owns the domain). Built, not applied or deployed: `sql/zella_business_email.sql`, `sql/zella_business_email_mailbox_link.sql`, `sql/zella_business_email_pending_domains.sql` and the `business-email` edge function; needs the Resend key with domain permission. Saving the step makes the choice the business's voice (`zella_setup_voice_apply`, server only, an admin with `businesses.manage`, audited), only when the wizard's choice changed, so the owner's later choice in Settings stays; Review shows it on the AI receptionist row (built, needs `sql/zella_cartesia_voices.sql` and the owner-provision-business deploy). The step's **Language** (to retire, D-253: language follows the customer, D-251) (English, Spanish, or both) is saved first and must fit the business's plan once one is set ("This plan includes 1 language. Move the business to a plan with Spanish first."); the voice list then shows only voices in the saved languages, and reloads once a new language is saved, so a Spanish voice can be picked after Spanish is saved (built, needs `sql/zella_admin_languages.sql` and the owner-provision-business deploy). The **Team** step lists the business's people in its industry's word and checks each person's name, role, US phone and email by the database's staff rule (D-308); Save and continue switches off only the people this screen loaded and removed, so a person added in the CRM after the step opened stays on (built, needs `sql/zella_team_save_rules.sql` and the owner-provision-business deploy). | `businesses.manage` |
| Businesses | **Setup builder** (the wizard's layout) | A step rail on the left groups the ten steps as Business, Owner, Phone number, AI receptionist and Before calls, with "2 of 10 done" on top; each step reads Done, Optional, Not yet or Needs attention from what the server has saved, never from the step on screen (under 900 px the rail is one row that scrolls). The header names the business ("Set up Alpha Dental") and says Saving…, Not saved, or "Saved 3 minutes ago" only after the server confirms a save. A live preview on the right shows how a call will sound, built only from what was entered (what is missing is said plainly), the setup status and the go live checks count; on a phone it sits behind a Preview button. The Phone number part saves without the fallback number (a malformed one, or the forwarded line, is still refused); finishing needs it (owner, 15 Dec 2026, D-304). The Texting registration part asks for the business's EIN: a new one needs the admin's tick that it is the EIN from the IRS letter, not a personal Social Security number; a sole proprietor never sees the field and none is sent; an EIN whose first two digits the IRS doesn't issue gets a hint, and the database decides (D-304). On Review a disabled Finish lists what blocks it, in the order to fix it (the owner's email, the required documents, the fallback number, unsaved changes, the saved plan); a blocker that a step fixes (the owner's email, the documents, the fallback number, a plan that isn't saved or couldn't be checked) has an Open button for that step, while unsaved changes and the plan still being checked have none. A draft reopens at its first required step that isn't done (optional steps can wait), else at Review (`web/src/CreateBusinessWizard.jsx`, `web/src/wizard/groups.js`, `web/src/wizard/preview.js`) | `businesses.manage` |
| Businesses | **Texting card** (a business's Phone tab; messaging profiles, D-293, D-312) | Each business has its own Telnyx messaging profile, so a STOP to one business never blocks another (`NN-8`): texts to the United States only, no number pool (a business texts only from its own number, `COM-11`), a daily spend limit ($1.00 until the plan based cap is set), and STOP and START replies naming the business (`COM-7`). The card shows Not made yet, Being made, Ready (with how many of the business's active numbers are on the profile), Stopped, Not made (with the reason) or Couldn't check (with Try again). "Create messaging profile", Try again and "Put numbers on the profile" are offered only with `telephony.manage`, and only while the Telnyx key is set and number orders are on; otherwise the card says which is missing; making it is never offered for a canceled or suspended business. A retry never makes a second profile. A bought number is never put on a shared profile; it goes on its business's profile with "Put numbers on the profile" once it is assigned. **Built, not applied or deployed** (`sql/zella_messaging_profiles.sql`, owner-provision-business; #823); number orders are off in production, so nothing reaches Telnyx. Not built: putting a number on the profile when it is assigned or moved, and each number's own profile state (D-312, a follow-up pull request); the plan based daily cap; texting registration (10DLC). | `businesses.view` to read; `telephony.manage` to make or attach |
| Configuration | **Industry configuration** (sidebar: Industries) | Rebuilt in the UI Kit (owner approved mock-up `/dev/mockups/industries-v2`, 20 Dec 2026; `web/src/admin/industries/`). **Every industry as a card** (28): its icon on the Zella Voice palette (D-283), how it books, its launch status (Launched, Pilot, Not launched), Regulated and Sensitive tags, its businesses, and Open; search, filters with counts (All, Launched, Pilot, Not launched, Regulated, and Not offered when one is), and New industry (copy setup from another, with `platform.configure`). **One industry's page** (`/industries/<slug>/<tab>`) with tabs: **Overview** (what every new business of it starts with: booking, its words for customers and team members, modules offered, automations on at start, safety lines; its businesses with See them; privacy, with Make sensitive or Turn off sensitive for a Zella Voice owner, a reason and, to turn off, the typed TURN OFF; who changes what; Stop offering or Offer again with a reason; a not launched or pilot industry says new businesses can't choose it), **Words** (description, how businesses book, and the words for each thing, one and many), **AI receptionist** (greeting and the caller, team member, booking and main service words; **safety lines**, what the AI receptionist must never say or do: every admin reads them, only a Zella Voice owner edits them, with a reason, a regulated industry also needs the legal review tick, and a save over lines someone changed meanwhile is refused), **Modules** (each module with how many businesses have it on, Rename, Add module; switching one off lists who loses it and asks for a reason first), **Records**, **Automations** (which a new business starts with), **Look** (the colours editor) and **Activity** (its changes from Audit logs). **Change launch status** (a Zella Voice owner only, owner 20 Dec 2026): Not launched, Pilot or Launched, a reason of 10 to 500 characters, and for a regulated industry going to Pilot or Launched the legal review tick; refused if the status changed meanwhile; audited. Changes stay direct (owner, 20 Dec 2026): saving reaches the industry's businesses at once, and a business keeps anything it changed itself; versions come later. Launch status and safety lines need `sql/zella_industry_owner_controls.sql` (built, not applied) and the owner-provision-business deploy. Words, modules, automations, records, sensitive and offering use the actions the page always used. | `businesses.view`; changes `platform.configure`; launch status, sensitive and safety lines a Zella Voice owner |
| Configuration | **Modules & features** | Rebuilt in the UI Kit (owner approved mock-up `/dev/mockups/modules-v2`, 20 Dec 2026): three numbers (modules, offered in every industry, switched off somewhere; Not available when unread, never 0) and every module with its description, where it's offered ("All 28 industries", "2 of 28 industries" or Not offered), what it needs, how many businesses have it on, and Where it's offered (the industries offering it and those it's switched off in). Read only: modules change on each industry's page (`modules_overview`) | `businesses.view` |
| Configuration | **Plans & subscriptions** | Every business with its own plan (business_plans), a page at a time: tier and version in short ("Pro v3"), price and interval, allowances, subscription status, and one action per row (Details, or Set up plan when the business has none); on phones each business is a card. A details pop-up, a side panel (eyebrow Plans and offers, the business name as title) with every allowance ("Version 3 of 3"), this period's balances, the saved versions as a timeline (newest first), and Open business in its footer. Payments aren't connected, so nothing is charged. The shared plans are shown as Fallback limits (used only for a business with no plan of its own); each card lists every allowance in words ("AI voice minutes per period: No limit", "Languages the receptionist speaks: 2"), from `web/src/copy/planAllowances.js`; their editors show only with `plans.manage` | `billing.view` |
| Configuration | **Offers & promotions** | Offers, rules, redemptions | `billing.view` |
| AI & communications | **AI agents** (replaced) | Replaced by **AI and phone** (AP1, 2 Dec 2026): `/agents` opens its Receptionists view. What this page had, kept for the record: Receptionist agents and configurations; Live and Answering per receptionist from the one definition (§9.1), with what is missing before it can be live; Setup reads "3 of 5 set" and what is missing, in words (the table fits at 1440 without sliding); what calls actually got in the last 7 days (served, not ready, unknown number, "forwarded (plan inactive or minutes unavailable)", and once `sql/zella_delivery_summary_outcomes.sql` is applied also "ended (plan inactive or minutes unavailable)", "ended (too many calls at once)", "forwarded (paused for payment)" and "ended (paused for payment)"; built, not applied), the version served and the published one, and a side panel pop-up of recent calls with their problems. An AI testing tab runs each business's test questions against its knowledge (knowledge retrieval only, not live calls; nothing sent or charged), stores every run, and shows Passes (at least 3 questions, all passing) or a Warning; a failing run never blocks going live (AI-TESTING, `sql/zella_ai_eval_admin.sql`, built, not applied; running needs `businesses.manage`) | `businesses.view` |
| AI & communications | **Voice & numbers** (replaced) | Replaced by **AI and phone** (AP1, 2 Dec 2026): `/voice/<tab>` opens its matching view (numbers: Numbers; calls: Calls; routing: Receptionists; providers: Providers; anything else: Today), and Settings' old Voice and numbers pages do the same. What this page had, kept for the record: assign and release phone numbers, voice usage, alerts; Call routing lists "Missing routing" (businesses with a receptionist but no transfer or no fallback number; a row opens that business's form) (including a missed call alert: 5 or more inbound calls in 24 hours with 25% or more missed, and refused Vapi requests in the last hour). The overview groups its nine tiles under Calls and Numbers. The overview tiles open the Calls tab filtered (inbound, outbound, completed, missed, failed, for the same period), the missed call alert opens that business's missed inbound calls, and a read only Switches panel lists outbound AI calls, plan limits for calls, how Vapi requests are checked and the call jobs (setting keys only as tooltips). The overview and Providers count refused Vapi requests (24 hours, last one) and show the Vapi auth mode; nothing about a refused request but its type, reason and header names is kept. Provider connection checks are on Overview only; Providers & costs shows keys, buying and releasing numbers through Telnyx and Vapi (an admin with `telephony.manage` asks with a reason and types BUY or RELEASE; a Zella Voice owner who didn't ask approves by typing the number; only then is the provider called, once; every step audited; **off** until `TELNYX_API_KEY` and `VAPI_API_KEY` are added and an owner sets `number_orders_enabled`, built, not deployed), the providers' error logs (read on request, caller numbers shortened), AI voice usage (the 20 businesses with most calls, then "See all") and pricing. Call lengths read "45 s", "1 min", "2 min 5 s" | `businesses.view` |
| AI & communications | **AI and phone** | One area (owner decisions AP1 and MA1, 2 Dec 2026; `web/src/admin/aiphone/`, rules in `web/src/admin/aiPhone.js`) that replaces AI agents, Voice & numbers and the AI and switch panels in Settings; their old addresses open the view that has them now, and Settings keeps only Provider keys. Seven views at `/ai-phone/<view>`: Today (what waits for the owners, four numbers with honest minimums, needs attention, find a call with a reason), Numbers (assign and release numbers: assigning is checked and audited by the database, and another business's number needs a number move; the assign dialog's business list marks a paused or canceled business "(Paused)" or "(Canceled)" and it can't be chosen; with Orders and moves: approve, complete or cancel a move; completing a move whose receiving business was paused or canceled after approval cancels it instead, the number stays where it is, an admin is alerted, and the page says "Not moved. The business getting the number is paused or canceled, so the move was canceled and the number stays where it is.", D-272), Receptionists (platform AI changes as steps, call routing), Calls, Quality (call samples, emergencies acknowledged within 15 minutes, knowledge gaps as counts), Providers (health, usage, prices for the two owners only) and Switches (turn off, ask to stop, ask to turn on, message only). Every read shows loading, failed, refused, not installed and stale differently, and a missing number is "Not available", never 0. What has no server read yet (daily charts, the call explainer, texting registration status, abuse signals) says "Not built yet". The database decides every action. Built, not applied (`docs/admin/DEPLOY_ORDER.md`) | `businesses.view`; each action its own |
| AI & communications | **Messaging** | Messages across businesses, templates, compliance, retries. Live switches read in words ("Texts and emails are in test mode"), with the setting key only in a tooltip. On Templates, an admin with `comms.manage` can add an industry or Spanish version of a platform template (a Spanish version is kept but not sent yet: every sender asks for English today; how a send picks its language is waiting on the owner) and retire such a version (senders fall back to the platform version; the English platform version can't be retired), each with a reason and audited; variables go in at the cursor, and script tags are refused in any case (UI-20, COM-27; built, needs `sql/zella_admin_templates_manage.sql`). On Consent & opt outs, an admin with `comms.manage` can look up why one number or address of one business gets no messages (at least 4 digits or a full email, and a reason): masked results (last 4 digits), consent, do not contact flags, block lists and the last blocked message, every lookup audited (COM-29; built, needs `sql/zella_admin_contact_lookup.sql`) | `businesses.view` |
| Operations | **Platform operations** | Scheduler health, dispatcher, provider health, failed work; every scheduled job with its real state beside its intended state ("Deliberately off until go live") and what it drives, and a "job off" note on figures that need a job. Recording an intent needs `platform.configure`, is audited and never switches a job. Sending a failed event back needs `integrations.manage` and a reason, and is refused (with the reason in words) when a run of it is running or succeeded, had a step succeed or reached a provider, so a retry never repeats a message (`sql/zella_retry_event_safe.sql`, built, not applied). **The one go live checklist** (UI-23): every server secret (set or not set, never a value; including the Resend key and the Google and Microsoft calendar app keys), the settings (app, n8n and email function addresses, senders, the n8n secret in the vault), and every live switch and email trigger, in collapsible groups ("Server secrets, 7 of 14 ready" with a small meter) under four summary tiles. Only items that are not ready show until "Show ready" is chosen; secret and setting names sit in a Technical details disclosure. Scheduled jobs are counted in a tile and listed only in their own table (one source per item); the separate Services card is gone. One Refresh in the page header reloads everything. Automations, Messaging and Settings (n8n) link to it; it switches nothing on Incidents: opening, publishing and resolving ask in a dialog (the public status text starts empty, never copied from internal details); a second incident for a problem already open shows the open one first (Open anyway is still possible); open incidents can be edited (nobody is notified) and have a timeline of updates, internal unless Tell all active businesses is ticked (incidents don't record which businesses they affect, so the notice goes to every active business); older incidents load 20 at a time. Updates and edits need `sql/zella_incident_updates.sql` (built, not applied; the public status page doesn't show updates yet) | `businesses.view` (changes: `support.manage`) |
| Operations | **Automations** | Automations and runs across businesses, retry, pause. "Pause all" and "Resume all" for one business (Resume all brings back exactly what Pause all paused and nobody changed since; never the business's own, suspended or earlier pauses). Scheduler & n8n lists the scheduled jobs once (each with its intended state, as on Platform operations), the queue with n8n's answer to the last hand over of each workflow (accepted, wrong secret, workflow not published, no answer, or waiting), then the go live checklist in words (setting keys in tooltips), and n8n's own status per Zella Voice workflow (active in n8n or not, last run) read on the server with an n8n API key; it says "Not connected yet" until the owner sets `N8N_API_KEY` and `N8N_API_URL` | `businesses.view` |
| Operations | **Integrations** | What each business asked for in setup against what is connected (numbers, Vapi link, calendar, lead sources from §9.1; email reads Not tracked), plus store and other integration records. Each request is plain text with a small dot: green connected, grey not yet | `businesses.view` |
| Operations | **Support** | Support tickets: a conversation with the business (replies it sees in Settings > Help and support > Support requests, where owners, admins and managers answer) kept apart from internal notes; age and first reply in business hours (Monday to Friday 9 to 5 New York by default, `support_business_hours`); Waiting too long filter (no reply after 4 business hours); alerts for cancellation, plan change and urgent requests; assignees limited to people who may work tickets. Replies need `sql/zella_support_replies.sql` (built, not applied); the business is told in the app only | `support.manage` |
| Operations | **Security & abuse** | Spam and abuse across the platform: the tabs first, then (on Overview) the period's six totals, three a row | `security.view` |
| Administration | **Users & access** | Platform admins and their roles | `security.view` |
| Administration | **Audit logs** | Every privileged action; append-only. Filters by business, action (every action in the shared list), person, dates and record; Details list what changed in words (each field, before and after), with the raw record under "Show raw record", and the record id, address and browser. Export CSV (at most 10,000 entries, cells that could run as spreadsheet formulas defused) for a Zella Voice owner or super admin; each export is audited | `audit.view` (export: also owner or super admin) |
| Administration | **Settings** | 14 categories, with short names that fit the Settings menu: Platform, Businesses, Admins and roles, Plans and limits, Billing, AI and phone (Provider keys only; the old AI and Voice and numbers pages open AI and phone), Texts and email, Integrations, Security and privacy, Alerts, Reports, Legal, Developer, Your profile. Settings holds rules for the whole platform; the pages that repeated a menu page were removed on 29 Nov 2026 (All businesses, Status and lifecycle and Business details: Businesses; Platform administrators: Users & access; the Offers category: Offers & promotions; Invoices and Refunds: Plans & subscriptions; AI receptionist registry: AI and phone, Receptionists; the Service health category: Platform operations), and their old addresses open those pages (`web/src/settings/moved.js`). Platform settings are labelled in words, with the setting key as small help text; Communication templates previews the templates and links to Messaging, Templates, where they are edited. Alert rules: every alert kind the platform raises, grouped by area (AI receptionist, billing, calendar, messaging, offers, platform) with a search and an "only changed rules" switch, with its rule (on or off, severity, bell only or email to admins holding a permission, how often it may open again, quiet hours for email); saving needs `platform.configure` and a reason and is audited; urgent alerts are never switched off, lowered or delayed | per category |
| Administration | **Settings, Business onboarding** | Every business still in setup with what it has in place and when it last changed. Every setup save records its step in provisioning_steps (pending, then done or failed; a refused input puts the step back), so Failed steps and Provisioning errors show real failures, and a failed owner invitation email is its own step (SET-ONB-RETRY part 1; built, needs the owner-provision-business deploy). A failed internal step (modules, AI receptionist, automations) has **Retry step**, which only adds what is missing and is audited; a failed invitation email has Send owner invite; anything else is finished with Continue setup. A timed retry of the internal steps (at most 3 tries each) exists but is off until the owner switches it on (SET-ONB-RETRY part 2; built, needs `sql/zella_provisioning_retry.sql`). A draft with no change for 30 days (Operational rules, `draft_abandon_days`) shows as **Abandoned** and raises one alert; nothing is deleted automatically (BIZ-13b; built, needs the owner-provision-business deploy). A Zella Voice owner or super admin can **Delete draft** for a business that never finished setup: they type its name and give a reason; the database refuses a business that is live, active, in testing or ready, cancelled, has an accepted owner, team members, calls, phone numbers, billing, a delivered receptionist or offer history. Its uploaded documents are removed; its audit history stays (audit rows are never deleted with a business: ACC-10, the owner's decision), and the deletion's own audit record keeps its id and name (BIZ-13a, ACC-10; built, needs `sql/zella_draft_delete.sql` and the owner-provision-business deploy) | `businesses.manage` and the zella_owner or super_admin role to delete |
| Administration | **Settings, Data lifecycle** | How long a canceled business's records are kept (`retention_days`; labelled Pending legal review; 30 days and a 30 day fallback once `sql/zella_retention_30_days.sql` is applied, D-291; until then the database falls back to 90), every canceled business with its retention date and state, and a **Past their retention date** list. Read only: nothing is deleted automatically; a purge waits for the owner and legal (BIZ-13c; built, needs the owner-provision-business deploy) Whole business export: an admin requests it, a Zella Voice owner other than the requester approves, and it is downloadable for 7 days through signed links that end with it, for the person who asked or an owner; the Whole business export card lists exports with their state and progress. The business-export worker writes one JSON file per table plus the business's stored files and a manifest, resumes after an interruption, and leaves out secret tables and columns, and today also recording links and sensitive industries' transcripts and call summaries; once `sql/zella_export_no_model.sql` is applied and this worker redeployed, also the platform only columns (the AI model name and the receptionist's delivery diagnostics, D-96), named in the manifest (SET-DL-EXPORT; built, needs `sql/zella_business_export.sql`, the business-export and owner-provision-business deploys; nothing runs until the owner turns the worker's timed call on). Owner decision, 4 Dec 2026 (D-84), not built yet: a business's export includes everything, in every industry: call summaries and call notes always, and transcripts and call recordings only if its plan includes transcripts and call recording. Zella Voice staff can never open or see that content, and every export is recorded in the audit log (`PRV-3`). Owner decision, 4 Dec 2026 (D-88), not built yet, replacing today's download by the approving Zella Voice owner: only the business owner can ask for a data export (admins and other roles can't); no Zella Voice approval (D-175 removed the approval D-88 had: the business owner confirms with a fresh two step code, the export runs at once and the Zella Voice owners are told; Zella Voice can never open or download the file); only the business's own owner who asked gets it, by email as a secure, expiring download link, then sees the app pop-up "Your export has been mailed."; every step is audited. Owner decision, 4 Dec 2026 (D-92), decided, not built yet: the export email gives the business owner a one-click download link with no extra sign-in, which opens a Zella Voice page with one "Download your export" button (so mail scanners can't download it); it is valid 7 days, for one business and one export, stored only as a hash, removed from the stored copy of the email so Zella Voice staff can never use it, and each download is audited | `security.view` |

**Plans and offers page (built, not deployed; branch `claude/admin-plans-page`, 1 Dec 2026).** Plans & subscriptions and Offers & promotions share one page titled Plans and offers, one menu section with the two pages as links; each keeps its own address, `/plans` and `/offers`. Plans: each business's own plan a page at a time with chips counted by the server (`plans_page`), the chosen plan beside the list with its saved versions and this period's balances (Refresh reads it again), and the shared plans below. A shared plan's limits apply only to a business that subscribes to it and has no plan of its own; a business with neither has no plan-based limit (`sql/zella_plan_limits_closed.sql`, built, not applied). Offers: every offer is read page by page (`offers_page`, 100 at a time, 1,000 to a view; past 1,000 the list has Previous and Next to move through the rest, and the head says which offers are shown), and Monitoring opens any offer by itself. Only a Zella Voice owner creates, approves or changes offers and applies one to a business; an admin with `billing.manage` may pause, end and archive. The payments line, the report's amounts and the apply confirmation say payments are on or off only when the server said so in the latest refresh; otherwise, or after a refresh fails, they say it isn't known.

**Discount approvals, locked prices, Custom prices and add-ons (built, not applied or deployed; branch `claude/plans-offers-ui`, 3 Dec 2026).** One plan-fee discount at a time (a setup discount or an offer, not both, owner decision O1). A discount above 10% waits for an approver (O2; changed by the owner on 4 Dec 2026: every discount waits, built on `claude/plan-step-ui`, not merged or applied): a Zella Voice owner, or an admin the owner made an approver (`platform_admin_grants`, granted and revoked only by the owner, audited); nobody approves their own request, the owner included. Each waiting request is a row in `discount_approvals` (approved, declined, withdrawn or expired) and shows in the approvals queue with waiting Custom prices. The owner's discount rules are settings in `billing_discount_policy` (one row: setup discount with offers, the approval threshold, how long a request waits, offers on yearly plans, a daily limit per admin). A setup discount is locked once the business pays its first plan invoice, and one still waiting then can only be declined. Core, Nova and Apex take the price list's prices and limits (O4); a Custom price is a request (`custom_plan_requests`) saved as a plan version only when an approver approves it; a retry of the same save answers "already saved" even after a new price list is current. Costs and margins are shown to the owner only (O3; the two owners from 4 Dec 2026). Add-ons are changed from the business page with a quote that is never charged; the setup wizard's Add ons step is built but not yet wired into the setup flow on this branch, so add-ons can't be chosen during setup yet; Core's automation allowance holds both now and at the period end. An offer's code can be turned off and both offer reads say whether it works. The owner edits the price list as draft versions and publishes them (O5); a draft save that meets a publish waits and then refuses.

When the window is too short for the whole menu, its bottom fades and says "More below" above the Platform status
footer, until the list is scrolled to the end.

Platform roles use named permissions (`businesses.view/manage`, `telephony.manage`, `comms.manage`, `ai.configure`,
`integrations.manage`, `billing.view/manage`, `plans.manage`, `support.manage`, `security.view/manage`, `audit.view`,
`analytics.view`, `reports.view`). Only the Zella Voice owner manages platform admins today; the owner decided on 4 Dec 2026 (D-80) that both owners,
the owner and the partner, have exactly the same platform rights everywhere, managing platform admins included (being
built in `claude/partner-equal-owner`, not live yet; two-person rules still need both owners). An admin alerts bell shows
platform alerts live. Every admin pop-up (the alerts panel, a business's actions, a Verification desk document, the
AI and phone dialogs, an offer claim, every confirm) is one shared pop-up (owner decision MA3, 2 Dec 2026): a side
panel, a dialog, or a bottom sheet on a phone. Focus moves into it and stays there, and goes back where it was when it
closes. Escape, Close, the scrim, Cancel and Go back close it, after a "Leave without saving?" check when something
was typed, and nothing closes it while it saves. While it stays open, what happened is shown inside it. The Growth page (prospects and demos, REQ-ADM-18) and its `growth.manage` permission come
later, not before launch (owner, 16 Nov 2026).

**Who approves (owner decisions AA1, AA2, AA12 to AA14, 2 Dec 2026):** only the Zella Voice owner and the owner's
partner approve. The partner is one active platform admin who is not an owner, named or cleared only by the owner with
a reason. Switching a live switch on, or returning a business to full service, needs both of them: one asks and the
other approves, and when another admin asks, both approve. A yes counts only while the person still holds the role they
gave it in (a partner replaced or named again says yes again). Switching off is done by either owner alone; other
admins ask to stop, which raises an urgent alert for both. **Built, not applied** (`sql/zella_platform_approvers.sql`
and the server actions in `owner-provision-business`); the admin screens for naming the partner and asking to stop are
not built yet.

**Weekly platform report** (Settings, Reports, Reporting configuration; `reports.view`, which the
Zella Voice owner and super admins have; a restricted role only when the owner grants it): one summary of the whole
platform for each week, Monday to Sunday in UTC: new businesses, live businesses, calls, missed calls, texts sent and
received, open platform alerts, support tickets and failed automations, each with its definition, plus earlier weeks.
When a report is made every admin gets an alert in the bell that it is ready (no figures in it); the same alert goes in
the admin email digest once email is live. **Built, not applied** (`sql/zella_weekly_platform_report.sql`); it runs
only once the weekly job `zella_jobs_weekly` is switched on (the owner's switch, off in production). When the server
sends no answer, or no report list, the panel shows "Couldn't load this: The server didn't answer." with Try again; only
an empty report list reads as "No weekly report yet".

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:49160feb72ec25c596e949319b24505dfd216fb86a40e82c77f00b465becd1ab -->

When an owner removes an admin or changes their role, that person is signed out on every device, and Users & access
says how many devices were signed out (needs `sql/zella_admin_sessions.sql`, built, not applied). The change is saved
even if signing the devices out fails: the page then shows a warning that their devices could not be signed out, no
device count, and a Sign out everywhere button that tries again. Anyone can sign out
their other devices, and that is recorded in the audit log as "Signed out other devices" (through `zella_revoke_my_other_sessions`; before that function is applied, Supabase Auth signs the other devices out without an audit entry). Adding an admin and changing an admin's
role or access need an authenticator code entered in the last 5 minutes: Users & access asks for a new code and then
makes the change (only a fresh code, no second owner's approval). Changing what a restricted role may do (Platform
roles in Settings) gets the same check once that page's open changes have merged.

An admin's own security changes in Your profile > Account security are audited. To add another authenticator,
an admin first enters a fresh code from an existing authenticator. Removing one also requires a fresh code,
and the last authenticator cannot be removed. Changing the password requires a fresh code; the password itself
is never recorded. The first authenticator setup and business member accounts do not use the additional approval step.

Refused calls to the admin server (not an admin, two step sign in
missing, or a role without that permission) are recorded as "Refused admin request" with the address and browser, at
most 5 times per person and reason in 10 minutes, and listed on Users & access for the last 24 hours.

<!-- /coderabbit-ai-generated:v1 -->

### 9.1 One business's page (`/businesses/<id>`)

Opened from Businesses. It is where the Zella Voice team runs one business after creating it (admin review, 29 Nov
2026). Each tab has its own address (`/businesses/<id>/billing`, `/support`, `/people`, `/receptionist`, `/phone`,
`/automations`, `/calls`, `/activity`, `/configuration`; Overview is the plain address), so a reload or a link keeps
it. The tabs work with the keyboard (arrow keys, Home, End; one tab stop) and their edges fade on a phone when the row
scrolls (BIZ-30, UI-34).

The page is laid out as the shadcn UI Kit's User Profile page (owner-approved mock-up, 13 Dec 2026,
`web/src/dev/KitBusinessProfile.jsx`): a header card, then the page's notices, then the open section at the full width.
The header card has a quiet cover band, the industry's icon in a circle, the business's name with honest status
badges ("Setting up", "Paused" for a paused business or "Setup failed" for one whose setup failed, and a checks badge, "N of M checks open", before live, "N of the M checks shown open" when only some checks are
shown to the admin, or "Checks not shown" when none are; "Live" only when every go live check is done and the AI
receptionist is on, otherwise "Live, 2 checks open" ("Live, 1 of the checks shown open" when only some are shown), "Live, some checks not shown", "Live, AI
receptionist off", "Marked live, checks not shown" when no checks are shown, or "Marked live, not answering"; "Suspended", "Canceled" and a
"Cancels" date each said in words), one line (industry, workspace, AI receptionist), its facts (its own Zella Voice
number, place, time zone, the date it was added; there is no go live date in the data, so no "Live since"), Continue
setup or Edit setup (only with `businesses.manage`; the page's one primary button while setting up, outline once live, and an outline Continue setup
that is off while a suspended business's setup isn't finished) and a more menu (Refresh, then
Manage); a back link to Businesses sits just above the card. The tabs run in one row along the card's bottom edge, in the order Overview, Calls,
Automations, Activity, Locations (when the business can have more than one), AI receptionist, Phone and integrations,
People, Configuration, Billing, Support; the row scrolls sideways on a phone. A section missing something the business
needs shows a dot beside its name and says the hint in the tab's accessible name ("People, No owner"), only from what
the page already loaded: "No owner", "Invitation failed" or "Invitation expired" on People, "No number" on Phone,
"Not set up" or "Off" on AI receptionist. Billing's hint is the Billing tab's own standing from the same read
(zella_admin_business_billing): "Payment failed", "Read only", "Paused" or "Suspended", "Not available" when that read
fails, and nothing when paid up or while that first read is loading (UX-1); while it refreshes, the last answer's hint stays until the new one arrives; the old "No plan" guess is gone. The tabs work as WAI-ARIA tabs: one tab stop, Left and
Right move between them, Home and End go to the ends, and Up and Down scroll the page.

**Overview** has two columns on a large screen and one on a phone. Before live the left column starts with
Ready to go live (checks done of the total, a progress bar and the first open checks, with See all for the Go live
readiness list; an admin without `businesses.manage` sees only some checks, so the card and that list say so and show
no progress bar); after live it starts with How it's running (AI receptionist, answering calls, calls that couldn't be served in
the last 7 days, transfers to a person, phone numbers, integrations, the last test call; a fact the page couldn't read
says "Not available"; when a business that went live is suspended or canceled it is How it was running, with a line saying nothing runs now) and
Plan and usage. Business information and Verification follow. The right column has four stat
cards (before live owner, plan, phone number and calls; after live calls, open support tickets, open alerts and plan),
Recent calls after live (its own read of the newest five, through the same zella_admin_calls the Calls tab uses: when the call
started, or when it was recorded while the server sends no start time, what happened and length, never a caller's
number), Latest activity (only where Activity is shown), Open alerts, Staff notes, Phone numbers and Business size.
What each section shows and what an admin can do there:

- **Header:** "Continue setup" is off while a suspended business's setup isn't finished; "Edit setup" on a live
  business asks first, because what is saved applies from its next call (BIZ-06, COM-04). A change whose audit row
  failed says so in the notice (BIZ-17). **Manage** (in the more menu, with `businesses.lifecycle`, not on a canceled
  business) holds Suspend now or Reactivate, and Cancel at end of month or Undo cancellation; each opens the same
  confirm dialog as before, with a reason for Suspend now and Cancel at end of month (they used to be a card at the
  bottom of Overview).
- **Edit buttons:** once setup is finished, a card's Edit button opens the setup wizard at that card's step
  (`/businesses/<id>/setup/<step>`; an unknown step opens where setup resumes): Business information (Business), About
  & hours and services (Hours and services), Identity & voice, FAQs and Policies (AI receptionist), Setup choices (Phone &
  integrations), Terminology (CRM setup), Plan (Plan and pricing, "Change plan"), and an automation's Set up
  (Automations). Only with `businesses.manage`, never on a canceled business; a live business confirms first.
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:dfd15a8f99fdc04c48572987a7fd7fb08db724ff1e6397707fe351904602f3d0 -->

- **Billing:** the business's plan, usage this period with Grant a pack (`billing.manage`), and its invoices
  (`billing.view`). Change plan needs both `billing.manage` and `businesses.manage` (it opens the setup wizard's Plan and pricing step). The proposed Stripe plan guard allows it only once the server confirms
  the business has no current Stripe subscription. Payments, refunds and disputes stay on Plans & subscriptions.
  **The Billing tab redesign (mock-up MA5)** has its server reads built, not applied (`sql/zella_billing_tab_reads.sql`);
  the screen itself is not built yet. For billing admins with a two step sign in, the two owners (never
  support or a business member) it will show: the standing (Paid up, Payment failed with days unpaid and when service
  pauses, Read only once that stage is applied, Paused, Canceled or Suspended by Zella Voice with its reason and date;
  an open dispute shows on its own, never as the standing), the amount owed, the plan with its discount and whether
  Stripe's price matches it, every line with its end date, the card as brand and last 4 only (never its expiry, NN-9),
  paid extras split into open and closed and paged, the payments with owed and in dispute totals and each invoice's
  documents (a fresh document link is audited, and says when no link could be made), disputes with the respond-by date
  on the business's clock, and a timeline of billing events that names the role that acted, never a person. Stripe's
  next bill preview is cached for 15 minutes, never asked while payments are off, and marked partial when Stripe sent
  only part of its lines. Packs, rollover and spend above the plan come from the overview. **Send card reminder**
  (`billing.manage`, an owner (either of the two owners)) queues the existing "update your card" email at most once a day on the
  business's clock and says "queued", never "sent"; one the outbox held does not count. Cost and margin per period are
  for the two owners only.

<!-- /coderabbit-ai-generated:v1 -->
- **Staff notes** (Overview, built, not applied: `sql/zella_business_staff_notes.sql`): private notes the Zella Voice
  team keeps about the business, newest first, with who wrote each and when. Any admin who can view the business reads
  them; with `businesses.manage` an admin adds one (up to 2,000 characters) and removes their own, a Zella Voice owner
  or super admin removes any, always with a reason. Staff notes stay out of the business's audit history and exports.
- **Support:** the business's newest 10 support tickets with their priority and status, in the Support page's words,
  and Open Support (`support.manage`), where tickets are answered.
- **Activity:** each row shows what changed, before and after; the tab is hidden without `audit.view`; a separate
  Support access list shows who opened the business or revealed contacts.
- **Activity (labels):** admin and system changes to this business, each with a readable label from the shared catalog
  (`web/supabase/functions/_shared/catalog.json`, read by `web/src/copy/auditActions.js`, BIZ-25). Changes the
  database records on its own name the table, for example "Changed business (system record)".
  Only admins with `audit.view` get it: the server leaves the list and who did each action out for anyone else
  (BIZ-04).
- **Overview cards:** what needs attention first: open alerts (with a link to Platform operations), the server's
  readiness ladder and the go live checklist (read only, `businesses.manage`); then verification, business information,
  phone numbers and business size (BIZ-11, BIZ-12 phase 1). Plan (price with `billing.view`) and usage are on Billing. **People:** last sign in and two step columns with `businesses.manage` (UI-06); **Change role** (`businesses.manage`, a reason, the one pop-up): manager, staff or viewer (never Admin, and an Admin's row offers no Change role, "Set by the owner": only the business owner makes an Admin or changes an Admin's role, REQ-LC-06, D-173; never an owner, D-115: owners change only by ownership transfer); the business's owners get an in-app notice for every change; chosen from radio rows that say what each role can do (the one role list, `copy/labels.js` `MEMBER_ROLES`, also used by the CRM's Invite someone); raising a role also needs the check box "I checked the business owner asked for this." and the edge function refuses a raise without it (`SEC-18`); saved only from the role the page showed and audited (#169 rebuild R7: its database part `sql/zella_admin_member_role.sql` applied 8 Dec 2026; the edge function and page change not deployed). Each member row has one small button (Change role) and a more menu (Reset two step sign in, then Deactivate or Reactivate); the only active owner's row says "Only owner" and offers no Deactivate. The business role name is **Viewer** ("Read only, no amounts") in both apps.
  **AI receptionist:** call routing as the Voice page shows it, and what callers get: the settings the last call got
  against the next call's (UI-07, COM-03), and a **Languages** card (built before D-251, to retire (D-253): language now follows the customer): the business's plan and what it allows ("This plan
  includes 1 language. Move the business to a plan with Spanish first."), and with `businesses.manage` the main
  language, the other languages and the greeting, saved within the plan and audited (`receptionist.languages_changed`);
  the voice list below reloads after a save (built, not applied: `sql/zella_admin_languages.sql`). **Phone and integrations:** the numbers card with "Assign a number" for
  `telephony.manage` (a reason of at least 3 characters, kept in the audit log with the request's IP address and user
  agent; `sql/zella_admin_number_assign.sql`, built, not applied), the fallback number as the card's last row ("Fallback number: Not set" when empty), and honest
  wording for the connection records (UI-08). Its **Connections** card reads the one definition (§9.1 Connected,
  answering and live, `zella_business_connections`): business switched on, phone number, voice connection, AI receptionist, answering calls
  (last call answered), calendar, lead sources and connections needing attention, with Live or what is missing; email
  reads as not tracked. Other provider records (a store, for example) are listed below it only when there are some.
- **Calls:** calls from the last 365 days (the tab says so), 25 a page, from the same masked list as AI and phone's Calls view (`zella_admin_calls`), with no
  search box (a digit search could confirm a caller's number); the number column shows the called number when the call
  recorded it, and otherwise the business's first listed number, which may not be the one dialled when the business
  has more than one ("Not recorded" when it has none); "See all in AI and phone" (UI-10).
- **Actions on the page** (each in a dialog with a reason, each recorded): Show contact details (People), Cancel the
  owner's invitation and Resend (greyed for 5 minutes after one went out), Deactivate or Reactivate a member, Reset
  two step (with the identity check box), Pause and Resume an automation (`integrations.manage`; Resume only for a
  live business), Set up for an automation not set up yet, and Grant a pack (`billing.manage`, Overview). Most need
  the owner's approval before their server half is deployed.
- **Contact details:** caller numbers on Calls, people's emails, and the account email and error text of Live
  connections are masked the way the Voice page masks them (`…0123`, `a…@example.com`; `mask.ts`, the
  `zella_admin_mask` rule). A member's own phone number is not read. Showing them needs a reason (10 to 300
  characters) and `businesses.manage`, is recorded before anything is shown, and lasts for that response only. Each
  open of the page is recorded once per admin in 30 minutes; both appear under Support access, not Activity (BIZ-22;
  built, needs the owner's approval to deploy).
- **Setup while suspended:** finishing setup is refused for a suspended business before the owner's invitation is
  claimed or sent ("Reactivate it on the business page before finishing setup"); a suspension that lands while the
  invitation is going out wins, the workspace stays off and the finish says so (BIZ-06).
- **Modules:** the server refuses a module whose dependency is switched off for the business or isn't offered by its
  industry at all ("AI receptionist needs Calls, which this industry doesn't offer"); the list of dependencies lives
  in `module_deps.ts` and is sent with each module as `requires` (CFG-02).
- **Owner invitation:** Resend is refused for 5 minutes after an invitation actually went out ("It can be sent again
  in N minutes"), and two clicks at once send one email; a failed send can be retried at once. Cancel needs a reason:
  the link stops working, the invited seat is removed (so the same person can be invited again) and the audit row
  keeps the before and after status. If the email went out but the owner's seat couldn't be created, Resend says so
  and records it on the invitation (BIZ-21, BIZ-02; built, needs the owner's approval to deploy).
- **Invitation emails switched off (D-145, D-146; owner, 5 Dec 2026; #169 rebuild R6, built, not applied):** until
  launch the owner's invitation is behind the live switch `auth_invite_emails_live`. While it is off, Finish setup still
  finishes and switches the business on; the invitation is saved as pending and never marked sent, a dry run is recorded
  in the business's activity, and every screen says "Saved, not emailed": the done screen says the owner hasn't been
  emailed and that a Zella Voice owner turns invitation emails on in AI and phone > Switches; the People tab's
  Invitations card says "Invitation emails are off. Invitations are saved, not emailed.", its rows read "Saved, not
  emailed", and its Send again (D-168) shows a pop-up while they are off (D-187): nothing was sent or changed, the
invitation still expires on its date, and a Zella Voice owner gets Open Switches (other admins are told to ask an
owner); nothing turns them on by itself; Settings, Business onboarding shows "Saved, not emailed"
  instead of Missing. Send again (business page and Settings, Business onboarding) changes nothing while they are off.
  The business app's Team page Send again changes nothing while they are off either (no 14 more days, D-187), even when
  they go off just after the press: its re-dating happens on the server only right before the email (D-199).
  Settings, Business onboarding's Send owner invite opens the same "Invitation emails are off" pop-up while they are off.
  The wait before sending again stays as it is: 5 minutes for the owner's invitation, 10 for staff invitations. Zella
  Voice's own admin invitations always send.
- **Member access:** an admin with `businesses.manage` can deactivate or reactivate one member's access to the
  business, with a reason; the business's only active owner can't be deactivated; the audit row keeps the status
  before and after (UI-06; built, needs the owner's approval to deploy).
- **Two step reset:** an admin with `businesses.manage` can remove a member's two step sign in after the identity
  check in `docs/ARCHITECTURE.md` (REQ-LC-19), with a reason; recorded first, never a Zella Voice admin's (UI-06;
  built, needs the owner's approval to deploy).
- **Packs:** an admin with `billing.manage` can grant one add on pack with a reason (not charged), as themselves, so
  the database checks their permission and records `billing.pack_granted`; a business with no current billing period
  is refused, never worked around (CFG-22; built, needs the owner's approval to deploy, and each real grant needs it
  too).
- **Business size:** Small, Medium, Large or not set, saved through the admin function (`business_size_save`,
  `businesses.manage`, two step sign in checked) with the before and after in the audit log; a change made by someone
  else meanwhile is refused (BIZ-08).
- **Automations:** every standard automation and industry rule, with one status language shared with the Automations
  page: Active, Paused, Turned off (`AUTOMATION_STATUS` in `web/src/automationCatalog.js`, OPS-22). Names always start
  with a capital (UI-09).
  One rule for when an automation runs (BIZ-07, `live.ts`): a business is live when it went live and is neither
  suspended nor cancelled. Once the owner turns on `ZELLA_AUTOMATIONS_START_ON_SAVE`, an automation turned on for a live
  business starts at once; one turned on while it is suspended starts again when it is reactivated; before go live it
  waits and starts at go live. Until the switch is on, saving behaves as before (built, off).
- **Locations** (`/businesses/<id>/locations`, one location at `/locations/<locationId>`, its close flow at
  `/locations/<locationId>/close`; owner decisions LO1 to LO15; **Partial**: the screens are built, the Locations
  database functions are built and not applied, and only the Locations pilot business can have more than one). The
  section shows only when the server says the business can have more than one location; while that read is loading or
  has failed, a chosen Locations page stays with its own loading or error state and Try again. The list sorts the
  locations by what needs action first, with tiles for locations, live, open now and waiting (a read that failed or
  came back empty shows "Couldn't load", never 0), number holds the owner decides, paid locations sent for approval,
  and closed locations with their history. One location's page shows its go live checks and next step, hours,
  number and texting, greeting, transfers, location knowledge, staff, address and time zone, and its history. What an
  admin with `businesses.manage` can do, each with a reason kept in the audit log: **Add location** (included, or a
  paid extra location sent to the Zella Voice owner (either of the two owners) for approval), **Rename**, **Make main**, **Pause**
  (until someone resumes it, or until a date, which starts at midnight on the location's own clock) and **Resume**,
  change a setting for this location or go back to the business's, choose and order its number, request a test call,
  go live, and **Close location**: a full page flow that moves future bookings and open callbacks to another live
  location (clashes are canceled only when chosen), moves team members who work only there, holds its number for 30
  days and needs the location's name typed to confirm. A reply that is lost says it can't be confirmed and reads the
  page again; a save of several people that stops part way says how many were saved.

---

### 9.1 Connected, answering and live (one definition)

Overview, AI agents, Integrations and the operations health count all read the same definition, from the database
(`zella_business_connections` and `zella_connection_counts`, `sql/zella_connection_state.sql`, built, not applied). Before it,
each page worked it out from the integrations table, which only the store connection writes, so the four pages gave
four answers about the same business (COM-01, OPS-07, UI-02).

| State | Means |
|---|---|
| Phone | The business has an active phone number (`business_phone_numbers`) |
| Voice linked | An active number has its Vapi number id |
| Answering | Zella Voice served the receptionist for a call to this business in the last 7 days (`assistant_deliveries`, outcome served). Shown on its own, never folded into Live: it can honestly be 0 until the numbers send their calls through voice-rules (a provider change that needs the owner's approval) |
| Calendar | An active Google or Outlook calendar connection |
| Leads | An enabled website form, a connected Meta account or an enabled Google lead key |
| Email | Not tracked: there is no mailbox connection to check, so no page says connected or not connected |
| Needs attention | Integrations in error or disconnected, calendars in error or disconnected, Meta accounts that need reconnecting |
| Live | The business is active (setup finished, switched on, not suspended or cancelled), its receptionist is switched on, and it has an active number linked to Vapi |

**Defaults taken (owner can change):** the 7 day answering window (`ANSWERING_DAYS` in the SQL); Live needs the
receptionist switched on and a number linked to Vapi, but not a recent answered call; a suspended or cancelled business
is never live. The real values in production still need an owner approved read only count.

## 10. Messaging and follow-ups

Every outbound message passes the same path: consent check, template, safe content, log, duplicate protection, the
live switch, then the provider. Off means dry run: the message is logged as "would have sent" and nothing leaves.

| Feature | Status |
|---|---|
| Appointment confirmations and reminders by text (Telnyx) | Built, off (`sms_live`) |
| Appointment confirmations and reminders by email (Resend) | Built, off (`email_live`) |
| Customer emails from the business's own address (owner, 26 Nov 2026): a verified business domain through Resend, or a connected Gmail or Outlook mailbox through the provider; until then customer email is not sent (owner decision D-263, 8 Dec 2026: "Don't send until connected", no fallback from a Zella Voice address; the fallback built earlier, the business name at Zella Voice's no reply address, is superseded and to be removed). A mailbox's daily cap (owner, 27 Nov 2026: 80% of the provider's limit, free Gmail 400, Google Workspace 1,600, Outlook.com 240, Microsoft 365 8,000, the lowest for its provider when the type isn't known) stops that day's mailbox sending and tells the business once (the earlier rule sent the rest through the Zella Voice fallback; superseded by D-263, what happens instead to be settled in the build plan); at most 20 a minute, the next one waits. Settings shows the type, the limits and today's count. The owner can also open a one time "Connect your mailbox" link a Zella Voice admin emailed them. A domain not verified within 7 days is removed (reminders on day 2 and day 5; a Zella Voice admin can remove one at once) | Data model, rules and sending through a verified domain built, not applied (`sql/zella_business_email.sql`, `sql/zella_business_email_send.sql`, n8n Email Sender and Follow up Emails not re-imported); Confirm, Reschedule and Cancel buttons, the Create Business setup screen, and the Gmail and Outlook connection (Settings > SMS, email and messages > Business email address, the owner or an admin signs in) and sending through it are built too, not applied or deployed; both routes behind `business_email_routes`, off. The limits and pacing (`sql/zella_business_email_caps.sql`, n8n Email Sender and Follow up Emails), the owner's link (`sql/zella_business_email_mailbox_link.sql`) and pending domains expiring (`sql/zella_business_email_pending_domains.sql`; its daily job created off) are built, not applied or deployed |
| Confirm, Reschedule and Cancel buttons in every confirmation and reminder email, on the message's own reschedule link (none without the app address) | Built, not applied or deployed (`sql/zella_email_action_buttons.sql`) |
| Follow-ups: no-show, thank-you, quote follow-up, reactivation (opted-in only), callback fallback, missed-call text, lead acknowledgement | Built, off |
| Text ↔ email switching when one channel can't reach the person | Built |
| "You might also need": after a service is completed, suggest a related service some days later (rules per business in Settings; marketing, so only to customers who opted in; one per appointment, the same rule at most once per customer every 90 days; `sql/zella_cross_sell.sql`). Chosen by the owner on 28 Oct 2026 | Built, off |
| Owner emails: daily summary, weekly review, warnings and urgent alerts, every kind on by default (there is no notification preferences page, owner, 28 Oct 2026) | Built, off |
| STOP / START / HELP keywords | Built |
| Opt-out wins, instantly and for that business (`NN-8`) | Built |
| Contact hours: calls in business hours, replies immediately, reminders 07:00–21:00, other service messages and marketing 09:00–19:00, in the recipient's time zone when known (D-03) | Built |
| Contact hours on the business's own clock (owner decisions AA20, AA21, AA22, AA25, AA26, 2 Dec 2026): every call, follow-up, offer and reminder keeps its window in the business's time zone, with the customer's night check on top (07:00 to 21:00 their time when their zone is known; calls 08:00 to 21:00). Work outside its window waits for the next allowed time and is never dropped. When the business's hours never meet the customer's 07:00 to 21:00 (or it is closed for more than 60 days), nothing is sent automatically: the item is skipped as "no allowed time" and staff get one task to contact the customer by hand. Replies and confirmations of a booking the customer just made go at once. A reminder that can't land in its window before the visit is kept as skipped, never sent at night. A waitlist offer is never sent once its slot has started, and its time to answer ends by the slot's start. Times in a message to a customer in another zone name the business's zone (for example "10:00 AM EST"). "Today", weeks and months in reports and owner notices are the business's own | Built, not applied (`sql/zella_contact_window.sql`, `sql/zella_business_clock.sql`) |
| Reminder times chosen by each business (owner decision, 1 Dec 2026): up to 3, each from 15 minutes to 7 days before the visit, else the industry's default, else the platform default (24 h and 2 h before when booked more than 48 h ahead); only between 07:00 and 21:00 in the customer's own time zone when recorded, otherwise the business's, moved earlier to 20:00 when needed; "1 day before" keeps the visit's clock time across daylight saving changes; reminders already waiting are recalculated when it is applied | Built on the branch, not applied (`sql/zella_reminder_times.sql`, `sql/zella_customer_timezone.sql`) |
| Frequency limits: one unprompted message a day, one check-in per visit, until plans set them (D-23) | Built |
| Templates fully editable except protected compliance content | Built |
| Marketing email, with a one-click unsubscribe link (`/u/<code>`) | Built, off: refused until the app address (`app_base_url`) is set, because the unsubscribe link needs it |
| Email delivery, bounce and complaint events | Built |
| Inbound email | Built, off |
| Two-way AI replies by text and email with staff takeover | Planned (§14.3 of the architecture) |
| Facebook, Instagram and WhatsApp (Meta) | Workers built; launch scope not decided (D-39) |
| Staff alerts by text for staff who don't sign in | Built, off |
| Customer texts go only from the business's own Zella Voice number, once its texting registration (10DLC) is approved; otherwise they are skipped and the reason is kept on the reminder or follow-up. They are never sent from another number or redirected to anyone. No notice to the owner is sent yet: owner decision D-263 adds one notice to the owner, not built. A STOP to the old shared number opts the person out of every business that texted that number in the last 90 days. A burst of texts to one number range pauses that range until an admin lifts it (owner decisions D1 and D8, `docs/admin/TEXTING_SENDER.md`) | Built, not applied (`sql/zella_texting_registration.sql`, `sql/zella_texting_sender.sql`, `sql/zella_texting_range_guard.sql`, `sql/zella_texting_inbound.sql`) |

---

## 11. Leads

| Feature | Status |
|---|---|
| Website forms and chat widget: allowed websites, spam checks, rate limits, duplicates, consent | Built |
| Google Ads lead forms with per-business keys; retries recognised | Built |
| Facebook and Instagram lead ads | Built, off |
| Lead rules: qualification questions, assignment, overdue alerts | Built |
| Speed-to-lead AI call | Built, off (`calls_live`) |
| Lead reactivation (opted-in only) | Built, off |

---

## 12. Spam protection

| Feature | Status |
|---|---|
| Calls, texts, emails and form posts scored when they arrive | Built |
| High-risk callers screened before any tool runs; medium risk goes to review, no callback | Built |
| Business block and allow lists | Built |
| Spam follow-up workflow (repeat offenders, weekly summary) | Built, off (`spam_workflow_live`) |
| AI opinion on ambiguous texts and emails | Built, off (`spam_ai_live`) |
| Platform view across businesses (admin Security & abuse) | Built |

---

## 13. Billing, plans and usage

**The plans (price list v11 with the owner's decisions; full detail in `docs/ARCHITECTURE.md` §17.0).** Every plan
includes the AI receptionist in English and Spanish, the 10 standard automations and the CRM. Screens show the price
list's counts (owner, 4 Dec 2026); the add-ons list's "9 Essentials" names a subset, not the screen count.

| | Core | Nova | Apex | Custom |
|---|---|---|---|---|
| Price | $239/month or $2,390/year | $499/month or $4,990/year | $1,099/month or $10,990/year | no public price: "For enterprise needs, contact Zella Voice"; agreed per business, no minimum (D-318) |
| Setup fee (one-time) | $199 | $349 | $799 | from $1,999 |
| AI minutes, texts, emails per month | 200, 400, 1,000 | 600, 800, 2,500 | 1,750, 1,750, 5,000 | 4,000, 3,500, 10,000 at the starting price |
| Users | 2 | 5 | unlimited | 10 or more |
| Locations and numbers | 1 | 1 | 3 | 5, up to 10 |
| Automations | 10 | 12 | 15 | 15 plus up to 10 custom workflows |
| CRM contacts | 1,000 | 10,000 | 50,000 | 100,000 |
| Recordings | add-on | 30 days | 90 days | 1 year |
| Two way AI texting (the AI answers customers' texts; its texts count against the plan's texts; in the price list v12, built, not applied; the texting itself is #851, not live, and nobody adds this add-on before it is) | add-on, $19/month, at most 1 | add-on, $19/month, at most 1 | included | decided per business in its Custom plan |
| Support | email | chat and email | priority, named manager | priority, named account manager |
| Web CRM (the app is on every plan) | no, app only | no, app only | yes | yes |
| Activation | 3 business days | 5 business days | 7 business days | 10 to 15 business days |

Custom is for at least 10 users **and** (4 or more locations **or** 3,000 or more minutes a month), counted on the business's real size,
with a written "Why Custom". A request that falls below the current minimum price by the time it is approved needs a
written reason; the approver may type it while approving (saved with their name and time, audited), otherwise the
approval is refused (owner, 4 Dec 2026). Upgrades start at once and pay the prorated plan fee plus the difference in setup fee; downgrades
start next period. The business owner changes plan and add-ons in the CRM; Zella Voice admins can change them too. Up to
20% of unused plan minutes roll over for one month; texts and emails never roll over.

**Rules that go with every plan (owner, 4 Dec 2026):** English and Spanish are included at no extra cost. Every total
says "Plus applicable sales tax". Every discount (Custom included) and every trial needs an approver: the Zella Voice owner or an
admin the owner chose (a trial also needs billing rights), never for their own request; the partner once the platform
approvers change is applied (D-79). Approving never shows costs. Trials: any plan, 5 days with 20 minutes, 5 texts and 5 emails, a card on the setup link, charged when it ends
unless cancelled. Refunds: within 24 hours of payment for the plan fee, the setup fee and unused packs too if no work has
started; usage is never refunded. Cost and profit are shown only to the two owners. **A failed plan payment**
(owner, 4 Dec 2026, D-63 closed, `BIL-6` changed): everything stops immediately, the AI answering calls included, and
resumed when the current period's invoice was paid (replaced 5 to 6 Dec 2026: it resumes by turning automatic payment back
on, D-153, or through the Pay to resume checkout, D-217); data is never deleted for non-payment inside the export window.
Callers reach the fallback number while stopped (D-76, decided 5 Dec 2026). **Decided later on 4 Dec
2026:** plan prices keep the 12-month hold, then 30 days' notice; add-on prices change after 30 days' notice at any
time, no hold; costs and profit are shown only to the two owners, never to delegated approvers; fair use over 3 times the
plan minutes two months in a row means the owner reviews and talks to the business, nothing is cut off; the lowest
margin is 55%, the target 60%, below 55% needs the owner's approval. **Also 4 Dec 2026:** the longest call is 10 minutes; cancelling keeps service to the end
of the paid period with no refund for the rest; data is deleted 30 days after cancelling, after an export offer.

| Feature | Status |
|---|---|
| Plans (owner, 4 Dec 2026) | Ready plans Core, Nova and Apex from the price list, Custom for bigger businesses through a request and approval; every plan includes the CRM. The business owner changes plan or add-ons in the CRM (Zella Voice admins can too); upgrades start at once with a prorated charge and the setup fee difference, downgrades at the next billing period. **Create Business plan step built on `claude/plan-step-ui` (PR #227, not merged or applied); the CRM side to build** (§17); the row below describes the per-business plan data that already exists |
| Plans, prices and allowances | **Database applied to production on 14 Nov 2026** with the owner's approval; message enforcement is on since 29 Nov 2026, call enforcement and the screens are still to come (`sql/zella_billing_allowances.sql`, step 2 of the billing build; policy: 12 Nov 2026, D-34, D-41): each business's own plan (`business_plans`), versioned, set only by a billing admin (`billing.manage`) with an audit record: the label (**Base** or **Pro**; replaced by Core, Nova, Apex and Custom on 4 Dec 2026 in the price catalog, built, not applied), price, setup fee, minutes, texts, emails, seats, numbers, locations, languages and trial; no preset prices or values. Monthly balances (`allowance_buckets`) with the 5-day trial (20 minutes, 5 texts, 5 emails), unused minutes rolled over for one month, capped at 20% of the plan's minutes and 20% of each minutes pack's size (D-42; packs replaced by P9 on 2 Dec 2026: 90 days, no rollover, built, not applied), a 5% buffer for appointment messages (D-43), and yearly plans reset monthly (D-46). Seats, numbers and languages are checked against the business's own plan. Tested on the isolated database, then checked in production by read only fingerprints. |
| Add-on packs | **Prices in the database, not applied** (catalog v11, `sql/zella_pricing_v11.sql`; the older `billing_pack_catalog` prices are set to the same list when it is applied); a billing admin can grant a pack with a reason (audited, not charged); buying one needs payments: minutes $30/100, $70/250, $130/500, $250/1,000; texts $18/500, $34/1,000, $80/2,500, $150/5,000; emails $10/10,000, $22/25,000, $40/50,000; automation runs $35/1,000. Each pack lasts 90 days and never rolls over |
| Add-ons and services (Add-ons v3, owner 1 Dec 2026) | **In the catalog, not applied; choosing them at setup is built, buying them needs payments.** **Owner, 4 Dec 2026:** only add-ons that work today are offered at launch (extra users, numbers; automation packs once dispatch is tested; advanced spam protection; daily owner summary; detailed reports); every other one has its own sellable switch, off until the owner turns it on (not built). Extra call lines, synced calendars and CRM contacts stay hidden until their limits are really enforced. On Custom the add-ons step shows only extra numbers ($15) and extra locations ($20, once locations are sold); the rest is in the contract. A live business adds add-ons from its CRM (business owner only), pays first, and the add-on starts once payment is confirmed (nothing while payments are off). Call recordings on a plan without them (Core): the CRM shows "Not included in your plan" with an Add button; the owner adds it, pays first, and then every call's recording and transcript is shown (round 3; replaces "bill only once recording is on"); it stays hidden until counsel and the owner approve recording (`PRV-4`, `AI-21`). Extra numbers picked in setup are added after go live, in Numbers. An add-on whose payment fails doesn't start; nothing is charged. On yearly plans add-ons bill monthly at the monthly price. On an upgrade an included add-on is credited at once for its unused part. Monthly add-ons over $100 on Core suggest Nova, over $200 on Nova suggest Apex. **Rounds 1 and 2 (owner, 4 Dec 2026):** extra call lines, synced calendars and CRM contacts get their limits built now, then are sold; a downgrade that loses a paid add-on stops it at the change unless the owner ticks "Keep as a paid add-on"; the spend cap counts only extra usage, not fixed add-on fees; the add-ons step can be skipped ("Continue without add-ons"); Nova has no cap on single automations (Core keeps 2 packs or 4 singles); the same plans and prices for all 28 industries, the business's own industry pack included, an extra industry pack being another industry's; the profit view includes add-on costs, for the two owners only; a Zella Voice admin can add an add-on to a live business, which makes a 48 hour bill on its Billing page with a Pay now email (only while email is live), and the add-on starts only once paid. Team decisions under the rules: setup's add-on first month is an estimate prorated from go live (Stripe's preview decides live charges); extra numbers and locations have one source of truth (AA24 extra lines); billing history is never deleted by a cascade; Core's minute-pack cap is enforced on every grant and purchase. Open: D-68 (counsel), D-73 (bills), D-75 (backend questions). D-72 is decided (costs only for the two owners); `claude/plan-step-ui` implements it (commit 8efb34cd), not merged or applied. A failed renewal of an add-on already on pauses only that add-on, at once; calls and the plan keep working (D-74 closed). No setup fee, one price on every plan, billed with the plan (first month prorated), stop any time. Automation add-ons: Follow-up Plus $19, Win-back and recall $29, Membership and package $19, extra industry pack $19, single automation $7, extra custom workflow $49 (Apex). Services: call recordings $19 (Core), longer recording storage $15, call intelligence $25, auto knowledge refresh $15, custom brand voice $39, extra call line $25, advanced spam protection $9, website and Google leads $19, Facebook and Instagram leads $39, inbound email assistant $39, online store $29, extra phone number $15, toll-free number $19, extra location $39, extra user $15, extra synced calendar $9, extra 10,000 CRM contacts $25, daily owner summary $15, detailed reports $29, extra connector $49, custom integration $149 (Apex). Which plan includes each one, and the limits per plan: `docs/ARCHITECTURE.md` §17.3 |
| Billing & Subscription page for owners (plan, usage, packs, auto-reload, invoices, cancel, refund request with server-side eligibility) | **Plan, usage, balances, packs and auto-reload built on the branch (not deployed)**: Settings > Billing and subscription > Current plan (price, allowances, usage bars for minutes, texts and emails with the reminder buffer, days left), Balances and packs (each balance with its expiry, the rollover rule, pack prices and how much of each could roll over), Auto-reload (owner only; saved, not active until payments; its monthly cap resets at midnight on the 1st in the business's time zone; a minutes, texts or emails line with no packs on offer shows a short note instead of the form; each limit stays within the spend cap), **Spend cap** (D-277, 9 Dec 2026; built, not applied or deployed: `sql/zella_spend_cap_owner.sql`): the owner sees the cap now, who set it (you, Zella Voice or the plan's default) and the plan's default ($100 Core, $300 Nova, $600 Apex), and sets any amount from $0 with no maximum; raising it shows "Charges above your plan are billed up to this amount each month." and asks to confirm; lowering it brings auto reload limits above it down to it, and $0 turns auto reload off; every change is audited with who, the old and the new value. Owner only, enforced by the database; staff see "Billing is for the business owner". Invoices, payment method, buying packs, cancel and refunds need payments (step 4) (architecture §17, REQ-BIL-05, REQ-BIL-45) |
| Paying inside the CRM on its own page (owner, 27 Nov 2026) | **Built switched off, not deployed** (`web/src/billing/BillingPayRoute.jsx`). Invoices and payments stays the overview; Pay now opens `/app/settings/billing/pay/<invoice id>` and Buy opens `/app/settings/billing/pack/<code>`, inside the CRM shell, with "Billing and subscription" to go back, the title "Pay for your plan" and a simple summary (the plan, what the payment covers, "Due today"; no invoice number or invoice details, which stay in the PDF; the invoice list shows the period, amount and status), the glass checkout filling the page and "Back to Billing and subscription" once paid. The emailed Pay now link redirects there. When nothing is open: "Next payment: $249 on Nov 30, 2026" and the Auto pay status, information only; paying early is not offered (owner decision). Tested locally only: `tests/browser/crm-payments.cjs` (navigation, deep link and reload, the emailed link, a team member refused) |
| Add ons on the Pay pages (owner decisions, 27 Nov 2026) | **Built switched off, not applied or deployed** (`sql/zella_stripe_owner_pay.sql`, `billing-api`, `web/src/billing/addons.js`, `ReceiptExtras.jsx`, `GlassCheckout.jsx`). The right panel is a receipt (plan, period, lines, Due today, no invoice number); under it an "Add ons" section lists the packs on offer from the server's catalogue as tick box rows grouped Minutes, Texts, Emails (for example "100 AI minutes", "Extra call time for your AI receptionist", "$29 one time"). Ticking adds a receipt line and the total and the Pay button follow ("Pay $278"); the change is announced politely. Onboarding: one single payment (the packs are lines of the same Checkout Session; a selection changed while the form is open goes back to Pay and the server expires the old session first; granted only from the verified first invoice, quarantined on any mismatch; not offered with a trial). CRM Pay now: one Pay button for the total; the plan payment first, then each add on is bought separately right after ("Add ons are charged right after your plan."); if one fails: "Plan paid. 100 minutes not added" with Try again for that pack only; the invoice is never charged again; a reload resumes them. Pack page: the same receipt panel. Tested locally only: `tests/stripe_owner_pay/stub_run.sh`, `billing-api/handle_test.ts`, `web/tests/addonsConsent.test.mjs`, `tests/browser/stripe-pay-screen.cjs`, `tests/browser/crm-payments.cjs` |
| Required "I agree" box before Pay (owner decision, 27 Nov 2026) | **Built switched off, not applied or deployed.** A real, labelled checkbox above Pay, unticked; Pay stays disabled until it is ticked, and pressing Pay first says "Please tick the box to continue." Words from the server's figures, Terms (`/terms`) and Privacy Policy (`/privacy`) open in a new tab: Auto pay on "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge this card $X today and $Y each renewal until I cancel."; off "... charge this card $X today."; Pay now with add ons "... charge $A to this card and $B for add ons to my saved card today, ..."; a pack "... charge $X today for this add on."; with add ons "Add ons are one time." Other words (a new total, Auto pay changed) untick it. The server rebuilds the words, refuses a different sha256 and records each agreement once (`billing_payment_consents`, the owner reads only their own). Terms version is a constant until the legal documents are published. Tested locally only |
| Card problems in every pay flow (owner question, 27 Nov 2026) | **Built switched off, not deployed** (`web/src/billing/declines.js`, `GlassCheckout.jsx`, `stripeEmbedded.js`). Wrong card details are shown under Stripe's fields before any charge (invalid number, expired, incomplete security code, incomplete ZIP) with Pay disabled and no last 4 on the card; a declined card shows why in the payment panel (a generic decline, also for a lost or stolen card; insufficient funds; an incorrect security code) with Try another card, keeping the receipt, the agree box and the same payment; the bank's own check opens in Stripe's window while the page says "Waiting for your bank to confirm" (failed or closed: "Your bank didn't confirm the payment. You weren't charged."); "You weren't charged" only when Stripe says so for certain, otherwise "Checking your payment…" and the server decides; a slow bank waits calmly. A pack purchase that ends cancelled says "This add on wasn't bought. You weren't charged." with Try again (a new purchase); a saved card that can't be looked up says "We couldn't load your saved card" with Try again (a purchase already made still shows the server's answer); Pay now waits for the saved Auto pay choice ("We couldn't load your Auto pay setting" with Try again, no Pay meanwhile); add ons that can't be loaded say "We couldn't load the add ons. You can still pay for your plan." with Try again. Stand in scenarios for each (`declined`, `insufficient`, `cvc`, `lost`, `bankverify`, `unknown`, `packdeclined`, `packcancelled`, `cardfail`, `autopayfail`, `catalogfail`, `demo`; onboarding `paydeclined`, `paybank`, `payunknown`). Tested locally only: `tests/browser/crm-payments.cjs`, `tests/browser/stripe-pay-screen.cjs` (every look), `web/tests/addonsConsent.test.mjs` |
| Card fields on screen and stored (owner decision, 27 Nov 2026) | the only card fields Zella Voice may store are the brand and last 4 digits that Stripe returns. On screen during a payment it may also show the expiry from Stripe's preview, the cardholder name the owner typed (in the browser's memory only), and the issuing bank's name when Stripe provides it; it never stores those. Never a full card number, a security code, or card details spoken on a call (`NN-9`). Tested locally only: `tests/browser/stripe-pay-screen.cjs`, `tests/browser/crm-payments.cjs` (the card shows no Zella Voice name, no input of ours) |
| Auto pay switch, on by default (owner decision, 27 Nov 2026) | **Built switched off, not applied or deployed** (`sql/zella_stripe_owner_pay.sql`, `billing-api` `autopay_set`, `web/src/billing/`). In the checkout (onboarding and Pay now): "Pay automatically each renewal", on by default, saying what each choice means (while billing emails are held: "Your invoice appears in the CRM; pay it there within 3 days"). In Payments › How you pay: an Auto pay switch for the owner, confirmed in a short dialog both ways; turning it on needs a working saved card (else Update card). Off: invoices are due 3 days after renewal and paid with Pay now. Audited, with a confirmation email (held while email is off). The page shows the change only once Stripe confirms it. A choice made in the checkout goes to the server with the payment, so closing the tab can't lose it. Tested locally only: `tests/browser/crm-payments.cjs` (on, off and the dialogs in every look at 1440 and 390), `tests/browser/stripe-pay-screen.cjs`, `web/tests/crmPayments.test.mjs`, `billing-api/handle_test.ts`, `tests/stripe_owner_pay/stub_run.sh` |
| Paying from inside the CRM: auto charge plus Pay now (owner decision, 27 Nov 2026) | **Built switched off, not applied or deployed** (`sql/zella_stripe_owner_pay.sql`, `billing-api`, `web/src/billing/`). **Changed 5 to 6 Dec 2026:** for the plan itself there is no open plan invoice with automatic payment off and no paying an invoice to resume; the Pay to resume checkout replaces them (D-217, D-218, D-153); Pay now below stays for other open invoices. Settings > Billing and subscription > Invoices and payments, and the owner's `/pay` page: "Your plan renews on <date>. We'll charge your Visa ending 4242" (auto charge stays the default); **Update card** on Stripe's own card page (Customer Portal, card update only); every invoice with its status, **Pay now** on an open one (Stripe's card fields and billing address on the invoice's own payment, so never paid twice; View on a paid invoice offers Download PDF; Stripe's hosted invoice page is offered only as an error fallback when Stripe's form can't load, owner 27 Nov 2026, and the invoice rows have no "On Stripe" link); **buying a pack** on the saved card, with Stripe's form only when the bank wants to confirm or the card is declined. The emailed Pay now link opens `/pay/invoice/<id>` after sign in, for the business's owner only. Every payment uses the glass checkout; paid shows only when the server confirms. Tested locally only: `tests/browser/crm-payments.cjs` in every look at 1440, 390 and 320, `web/tests/crmPayments.test.mjs`, `billing-api/handle_test.ts`, `tests/stripe_owner_pay/stub_run.sh` |
| Plan page safeguards in Create Business: profit warning with estimated cost and margin, sensible-limit warnings (e.g. over 10,000 minutes, $0 price), review screen with audit before the invite | **To change (owner, 4 Dec 2026):** ready plans fill in from the price list and only Custom values are typed (§17 row Plans); the new step is built on `claude/plan-step-ui` (PR #227, not merged or applied). Today on main: Database checks built, not applied (`zella_plan_evaluate`, `zella_admin_plan_save`: a warning needs a written reason; unit costs for texts, emails, numbers and registration are a platform setting the owner fills in, and are reported as missing until then); the **Plan and pricing** step of Create Business is built on the branch (not deployed): every value typed by hand, a live profit check from the database, red warnings, a review dialog that needs a reason for each warning, saved versions; finishing setup is refused by the server until a plan is saved (architecture §17.1a, REQ-BIL-55–57) |
| Stripe checkout, trial auto-charge, auto-reload, pay as you go and refunds | Checkout, the saved card trial, renewals, failed payment notices, the 5 day pause (built; to change: everything stops at once on a failed plan payment, owner 4 Dec 2026), packs and auto reload (server side), refund requests approved by the Zella Voice owner (server side; built for the old 30 day guarantee and 48 hour setup fee, to change to the 24 hours of 4 Dec 2026), cancel and continue synced to Stripe, invoices recorded and shown to admins on Plans & subscriptions (Payments: invoices, refunds, disputes), chargebacks that suspend the account while open, billing emails queued in the platform outbox (held while email_live is off), daily reconciliation with Stripe, upgrades (owner confirms Stripe's prorated amount) and downgrades at the period end built switched off (lane F); pay as you go charging is not built: until payments are switched on the Pay step says payment opens soon and the owner can continue, and going live doesn't wait for a payment (owner, 16 Nov 2026); once on, the owner onboarding Pay screen opens Stripe Checkout for the accepted plan and shows Payment received only after a verified, bound payment. Otherwise not built; needs the owner's approval to take real payments, and the Stripe account check in D-51. Integration reference written from Stripe's documentation (`docs/PAYMENTS_ARCHITECTURE.md` §16): Stripe charges the saved card for auto-reload and adds pay as you go to the renewal invoice |
| Failed payment stop (D-63, D-112, D-123, D-125; #169 rebuild R12) | **R12a built, not applied** (`sql/zella_payment_stop.sql`): the live switch "Stop for failed payments" (`payment_stop_live`, off; two owners to turn on), the one check (a past_due or paused plan subscription is stopped at once, and so is one the old daily payment job has moved to grace_period after 7 days unpaid; paying ends it) and the record of what it stopped or, while off, would have stopped. **R12b built, not applied** (`sql/zella_payment_stop_writes.sql`): while on, members can't add or change the business's data ("The Zella Voice plan payment failed, so nothing can be added or changed until it is paid. Nothing was saved. The owner can pay on the Billing page."); opt-outs, paying, notices, support, data requests, exports and cancelling stay open (D-132). **R12c built, not applied** (`sql/zella_payment_stop_calls.sql`): while on, callers are forwarded to the business's own fallback number ("Connecting you now."); with none, they hear the existing closed message and Zella Voice gets an urgent alert. **R12d built, not applied** (`sql/zella_payment_stop_automations.sql` and `sql/zella_payment_stop_sends.sql`, #682 rebuilt on production's state, 20 Dec 2026): while on, the business's texts and emails are refused (`message_only`), its callbacks go to a person and its follow-up calls are skipped, never dropped silently; the CRM says "Paused: plan payment needed" on a callback or follow up skipped during the pause. A queued social reply is cancelled (`payment_stopped`) and an approved review reply is skipped with its text kept (`payment_stopped`): neither goes out after payment on its own (the owner approves the review reply again); Send again is refused until paid. Those social and review rows carry the reason on the row; the CRM does not yet label them "Paused: plan payment needed". **R12e built, not applied** (`sql/zella_payment_stop_notice.sql` and the CRM banner, #683 rebuilt on production's state, 20 Dec 2026): while on, each owner and admin gets one urgent notification per stop (in the app, by email, and by text for whoever turned text alerts on); the CRM shows a banner in the UI Kit: owners "Your plan payment failed. Calls are being forwarded to your own phone." with Pay now (D-271), admins the same words and that an owner can pay, managers, staff and viewers a short notice without money words; while stopped the CRM hides the write actions the database refuses, and the receptionist reads "Paused for payment". The notification job is created switched off. **R12f built, held until the renewal checkout** (`sql/zella_payment_stop_renewal.sql`, #691 rebuilt, 20 Dec 2026; D-137 as changed by D-218): with automatic payment off, a renewal not completed by the renewal date stops service until the owner renews; owners and admins read "Your plan renewal wasn't paid. Calls are being forwarded to your own phone." with the date it stopped, and the owner's one button, Renew plan, opens the renewal checkout (not built yet: the file refuses to apply until it is). **Packs built, not applied** (`sql/zella_payment_stop_packs.sql`, D-210): no add-on pack or automatic top up can be bought while a business is paused. **Renewal checkout, server side part 1 built, not applied** (`sql/zella_renewal_checkout.sql`, D-217, D-218, D-318): the owner can renew from 7 days before renewal with automatic payment off, or pay to resume while stopped, at the server's price for the current plan, monthly or yearly; a Custom business renews at its own agreed amount and no one is shown a Custom starting price (Enterprise: contact Zella Voice); paying ends a stop at once and Stripe's own renewal invoice is settled from the payment, so nobody is charged twice. **Part 2 server side built, not applied or deployed** (`sql/zella_renewal_checkout_part2.sql`, billing-api's renewal actions): the payment form opens only for this checkout's own payment; the renewal link's hourly job is created switched off. **Plan change and add-ons built, not applied** (D-326): another plan or interval chosen while renewing early starts at the renewal date at the new plan's price, with no proration; while stopped it starts at once, a downgrade included; add-ons are charged and granted for the period paid for; a checkout left waiting is answered again only for the same plan, interval, add-ons and amount. The CRM screen (with the CRM rebuild) is still to build. |
| Usage ledger: one append-only entry per finalised call; our failures are never billable | Built |
| Usage limits that act (REQ-BIL-22, D-43): at 100% a new call is forwarded to the business's own number (pay as you go with a rate keeps answering; a call in progress is never cut; never dropped without a number) and routine texts and emails stop while appointment messages use the 5% reserve. Two switches, both off until the owner approves | Built and applied 15 Nov 2026 (`sql/zella_usage_enforcement.sql`; voice-rules v8 deployed); the messages switch is on since 29 Nov 2026 (owner's approval); the calls switch stays off until a staging call on a demo business proves the forward |
| No paid plan or trial, no messages (owner decision, 29 Nov 2026): a business without a paid plan or trial sends no texts or emails to customers (reminders included), refused with the reason "no active plan"; staff alerts still go. Acts only while the messages switch is on | **Live since 29 Nov 2026** (`sql/zella_message_gate_no_plan.sql`; the messages switch is on) |
| A failed charge that was listed for retry is never dropped for want of a billing period: when the hourly retry of such a listed problem finds no billing period for its call, text or email, the problem stays open and is retried on a growing wait; after 5 tries it is escalated once with a platform alert (`billing-no-period:<issue id>`) and still retried, so it is charged once a billing period covering the usage's time exists. Every text named on the problem is kept and retried, and it is closed as recorded only when everything found was counted. (Usage outside any paid or trial period is not listed as a problem and is not counted, as before) | **Live since 29 Nov 2026** (`sql/zella_billing_retry_escalation.sql`, tested on the isolated database, fingerprints checked on production before and after) |
| Minutes run out, owner decisions of 18 Nov 2026 (security audit M12): with the calls switch on, auto reload (or auto top up) keeps answering only while a reload can still happen (payments live, an active subscription, the pack sold, the month's reload spend within the owner's cap; the month is the business's own, so the cap resets at local midnight on the 1st in the business's time zone); pay as you go keeps answering with an overage price on the plan in force; otherwise, and when the allowance is unknown, the call is forwarded to the business's own number, or the caller hears "Sorry, we can't take your call right now. Please try again later." and the call ends. Owners get a reminder to buy minutes or turn on auto reload at most every 6 hours (in app; email once email is live); an unknown allowance alerts Zella Voice. Each business also has a limit on calls at the same time (10 unless set per business), whatever the switch | Built, not applied (`sql/zella_call_limits.sql`, voice-rules closed message). Turn the calls switch on only once every live business has an allowance set up: an unknown allowance now closes calls |
| Fallback number at Create Business (REQ-BIL-34): required on Phone and integrations, saved in E.164, copied into the receptionist's rules (`escalation_rules.fallback_number`; an admin's number from call routing is never replaced), and Finish setup is refused without it. Usage limits forward to it, never to the business's own phone, which may be the number that forwards to Zella Voice | Built (needs the owner-provision-business deploy and the usage limits migration) |
| Live usage on Today for owners: rings for minutes, texts and emails, refreshed every minute, on focus and as soon as an 80% or 100% notice arrives, with banners in the notification style. The owner's rule (14 Nov 2026, REQ-BIL-05) is that usage updates within seconds of a call ending or a message being sent | Built; the within seconds update is not built yet (it refreshes every minute) |
| Usage counting and alerts | Calls (whole minutes, under 15 seconds and spam not counted), texts (by part) and emails (one each) are subtracted once from the balances, with alerts at **80% and 100%** for minutes, texts and emails: applied to production on 14 Nov 2026 (`sql/zella_billing_allowances.sql`). A live call is never cut. Stopping routine texts and emails at 100% is **on since 29 Nov 2026** (owner's approval). **Not switched on** (live changes needing the owner's approval): calls going to the fallback number at 100%. The longest call is 10 minutes, then a transfer or a message (owner, 4 Dec 2026; replaces 20 minutes; also the live setting) |
| Voice cost estimates per business | Built |
| Payment provider webhook: signed, applied once and in order, never moves a subscription backwards | Built, off until the webhook secret is set |
| Scheduled cancellation and "Continue my plan" link | Built. When the date passes, the business is fully cancelled (AI receptionist and automations off, subscription cancelled, audited) by the hourly and daily jobs once `sql/zella_cancellations_scheduled.sql` is applied and the timed jobs are on (both pending the owner); until then it happens when an admin opens Overview or Businesses (BIZ-03) |
| Offers and promotions | Built |
| Card data | Never stored (`NN-9`) |

---

## 14. Calendar and integrations

| Integration | What it does | Status |
|---|---|---|
| Google Calendar, Outlook | Two-way: busy times block booking; Zella Voice bookings appear in the calendar. The sign in is single use, valid 5 minutes, and finished in the app by the person who started it (`sql/zella_oauth_states.sql`, not applied) | Built, off (`calendar_sync_live`) |
| Shopify | Order status for the receptionist, read-only scopes | Built |
| Google Ads lead forms | Leads into the CRM | Built |
| Meta (Facebook, Instagram, WhatsApp) | Leads and messages | Built, off |
| Website crawler | Reads the business's website for knowledge suggestions. Pages are read by the `website-fetch` edge function, which resolves the name and refuses private, loopback, link local, metadata and CGNAT addresses before it connects; wildcard DNS names such as nip.io are refused | Built, off (`website_crawl_live`); the new reader is not deployed |
| Vapi | Voice calls | Built; real-call authentication open |
| Telnyx | Texts and phone numbers | Built, off |
| Resend | Email | Built, off |
| Payment provider webhook (Stripe signatures) | Billing | Built, off. The provider is **Stripe** (D-34, Zella Voice is a Wyoming LLC). Rebuilt to the design (lane F, not deployed): `billing-webhook` checks the signature and the key's mode and only stores the event; `billing-worker` fetches each object from Stripe and the database applies it after the binding check, quarantining anything it can't bind. Off until the owner adds the keys and turns `payments_live` on (`docs/PAYMENTS_ARCHITECTURE.md` §16.7) |

Every provider request sits behind an explicit setting. Tokens and keys live in Supabase Vault or edge function
secrets, never in tables, code, logs or chat (`NN-2`).

---

## 15. Notifications

| Feature | Status |
|---|---|
| In-app notifications with playful wording and icons; money, service, error, urgent and security notices stay plain and serious (owner: 27 Nov 2026 plain and calm, changed 28 Nov 2026: playful notifications back, money and service serious) | Built |
| Live pop-ups for urgent events | Built |
| No notification preferences page (owner, 28 Oct 2026): pop ups, desktop notifications and urgent texts are built and on by default; the one personal switch is Notification sound (Settings, Appearance). Urgent texts are always on for team members: a member can't switch them off, only the business owner changes who receives them (owner, 25 Nov 2026) | Built; the owner's choice of who receives urgent texts is not built yet |
| Urgent texts while texting is off (owner, 4 Dec 2026): each alert that would be texted is recorded as a dry run with its reason (texting off, or no sender number), never left waiting to expire; one already waiting when texting is switched off is recorded the same way within minutes. Alerts that are not sent keep their reason (business not active, the 5 an hour limit). An emergency is never texted (email from Zella Voice and the in-app pop-up only, D-81); one still waiting from before this change is skipped and never texted | Built, not applied (`sql/zella_staff_sms_dry_run.sql`) |
| Celebrations for milestones (first call answered, first booking) | Built |
| On-call and scorecard nudges | Built |
| Business moments: a record day for bookings, a surge in calls, and gaps in the coming weekend's on call cover | Built and applied 15 Nov 2026 (`sql/zella_business_moments.sql`) |
| Five notification tones with a short label (Record, New lead, Still answering, On call, Urgent), worded in each industry's terms, no emoji | Built |
| Admin alerts bell | Built |
| Push notifications for the installed web app | Planned (D-40) |
| Emails from Zella Voice to businesses: 92 emails (account and setup, sign in, summaries, alerts, usage, service, billing) in one catalogue and layout, with an admin preview (Admin, Messaging, Emails to businesses). The outbox there filters by business, status and email; a row opens the email itself (sandboxed preview and plain text, each view audited), and an email held after 5 failed tries can be released (back in the queue, tries reset) or discarded (shown as Discarded) with a reason, under `comms.manage`, which also closes its held alert (COM-18, COM-22) | Built; sending not connected (`docs/BUSINESS_EMAILS.md`); release, discard and the email pop-up need `sql/zella_platform_email_actions.sql` (built, not applied) |
| Platform outbox for those emails: sent once per key, test mode while email sending is off, retries then held for a person | Built and applied 15 Nov 2026 (`sql/zella_platform_emails.sql`); empty until delivery is set up, email sending off |
| Email delivery for notifications (summaries, warnings, urgent alerts): written from the catalogue, queued once per person, sent through Resend by the `platform-emails` edge function, which the database wakes only when there is work; replaces the n8n Owner Emails path | Built, not applied or deployed (`sql/zella_email_delivery.sql`, `platform-emails`); sending also needs `email_live`, a sender address and the Resend key |
| Paying for an extra location or an extra phone number: once the Zella Voice owner or a partner approves the request, the business owner sees Stripe's prorated amount and confirms, and the extra is granted only once that invoice is paid at that amount; closing one ends it at the period end, with no refund | Built, not applied (`sql/zella_location_number_billing.sql`); needs payments switched on |
| Business emails in one layout (owner decision MA4): the Must emails (service, access and safety), usage emails at 80% and 100%, and the data deletion notice sent just before a purge; receipts and confirmations are links to a printable page (`/documents`) that opens without signing in for 7 days, never attachments | Built, not applied (`sql/zella_email_must.sql`, `sql/zella_email_documents.sql`, `sql/zella_email_purge_notice.sql`); sending needs `email_live`, a sender address and the Resend key |

---

## 16. Privacy, security and trust

| Feature | Status |
|---|---|
| No business ever sees another's data: row security on every table (163 of 163); business functions check the caller's membership and role; public-link functions (reschedule, waitlist offer, unsubscribe, continue plan) authorise by a private, hashed link code that opens one item only; public platform functions return platform-level facts only (`NN-1`) | Built and tested (cross-tenant suite) |
| Audit log of every privileged action, append-only | Built |
| Private fields (access codes, member IDs, children's details) kept apart and never read aloud | Built |
| Files on records checked after upload; refused files deleted | Built |
| Customer data export and erasure (consent and opt-out history is kept so opt-outs keep working; the retention basis is for counsel to confirm) | Built. Owner decision D-139 (5 Dec 2026): erasure erases everything about the customer, keeping only the consent and opt-out records (`contact_consents` untouched: opt-ins as well as opt-outs, with their number, email and evidence, so opt-outs keep working; the retention basis is for counsel to confirm), a minimal "deletion done" record and money amounts; late messages and Meta replies for an erased customer, and new rows linking them, are refused, a reply already claimed for sending is cancelled, and an email replying to their thread starts a new conversation (D-232) (`sql/zella_erase_customer_everything.sql`, built, not applied; follow-ups for provider copies in `docs/admin/DEPLOY_ORDER.md`; the follow-ups in #690, #692, #696, #698 and #700, open, erase call metadata, copies in exports, copies not keyed to the customer and other customers' links, and delete stored export files). Erasure also scrubs the resolution notes on the customer's requests (`sql/zella_erase_customer_resolution_note.sql`, PR #215, merged, built, not applied). Notes left on customers erased before it is applied: a separate one time clean up, run by an owner (either of the two owners) and applied after that migration (owner, 4 Dec 2026, `PRV-5`; `sql/zella_erased_notes_cleanup.sql`, built, not applied). A dry run counts the notes per business and shows no contents; the clean up needs the dry run's confirmation, clears only those notes, skips businesses on legal hold, is audited per business, and can't be undone, so a backup comes first |
| Two-person approval for risky actions | Built |
| Retention: recordings 30 days (owner, 13 Dec 2026, D-291, as `PRV-4` says; `sql/zella_retention_30_days.sql`, built, not applied) and transcripts 90 days, deleted automatically (owner, 18 Nov 2026 for both at 90 days; `sql/zella_privacy_retention.sql`, built, not applied: the daily job does nothing until the purge switch is on and the period is legally approved, and the copies at Vapi are queued for deletion, sent only once `vapi_deletion_live` is on), earlier proposal recordings 30 days, transcripts 90 days, message bodies 2 years, audit and security logs 7 years, cancelled business 30 days (D-27, pending legal review) | Partial: built, not deployed: each period stored separately (also replaced verification copies 30 days, owner identity files 90 days after verification, a cancelled business's documents 30 days), each "pending legal review" until a Zella Voice owner records otherwise; legal holds (security.manage places, only an owner releases). A legal hold always wins over deleting call copies at Vapi (owner, 4 Dec 2026; `sql/zella_legal_hold_deletions.sql` applied and the `provider-deletions` worker v7 deployed, 8 Dec 2026; `vapi_deletion_live` stays off): placing it cancels the business's queued deletions, its failed ones, and those the worker picked up but never let go to Vapi on their current try. One the worker let go and still waits on can't be recalled: it may have been sent, so a person is alerted that it may have been sent and its result is recorded; a failed answer for it is cancelled, also after the release, never retried without a person. A deletion queued during the hold is cancelled. Cancelled deletions are never sent later, also after the release. Only tries the worker let go to Vapi count toward a deletion's 10 tries (one of them may not have reached Vapi); after the tenth failed try the deletion stops, a Zella Voice admin alert says so, and only a Zella Voice owner (the owner or the partner) sends it again, with a fresh two step code (D-118). After the release, one the hold left waiting is never sent again by the worker; its answer is still recorded, and only an owner sends it again. Accepted by the owner (D-111, 5 Dec 2026): a deletion the worker authorized just before a legal hold can still reach Vapi; the hold alerts at once that it "may have been sent", a person follows up with Vapi, and nothing cancelled by a hold is ever retried after the release. This is the owner's acceptance, not counsel's: counsel still reviews retention and legal holds before launch. a dry run per kind lists what is past its period without deleting anything (Settings, Security and privacy > Data retention). The purge switch `retention_purge_enabled` is off and no job is scheduled. Purge runs (built, not deployed): security.manage asks for a run of exactly the rows the dry run lists (at most 1000), one Zella Voice owner who didn't ask for it approves it (owner decision, 4 Dec 2026), and the approver runs it with "PURGE <rows>" typed, only while the switch is on and the period is legally approved; recordings and message words are removed from their rows, transcripts are replaced by "Removed under the retention policy.", old audit rows are deleted, verification files are removed from storage and recorded; every step audited |
| Public status page and uptime alerts | Built |
| Consent capture per lead source for AI calls and automated texts | Decision open with counsel (D-04) |

---

## 17. Not built yet, or waiting on a decision

| Item | Waiting on |
|---|---|
| Self sign-up and the Zella Voice app (owner, 4 Dec 2026) | Planned (§8.10); decisions D-58 (look) and D-61 (store accounts); D-59 decided 4 Dec 2026: React Native, one shared codebase. D-60 and D-62 decided 4 Dec 2026: email and password plus Apple and Google; all 28 industries may sign up (the regulated six after their legal review, `BIZ-8`); no automatic trial; documents reviewed by hand first |
| Plan and pricing step: pick Core, Nova or Apex, Custom by request (owner, 4 Dec 2026) | Built on `claude/plan-step-ui` (PR #227, with `sql/zella_plan_step_guard.sql`), not merged or applied; main's step is locked and still asks for typed values. While a Stripe payment for the business is in progress the step is read only and says so (`checkout_in_progress`); a checkout that never reached Stripe can hold it until the owner starts one again (known issue, fixed in its own billing PR, D-121). Saving Core, Nova or Apex while a Custom request waits asks first: the dialog names the plan it saves and when the request it withdraws was sent; a Custom request waiting while another plan is in force stays in view. A save from a price list that changed meanwhile (prices or allowances) is refused and the new list is shown. Read only, the summary shows the plan in force at its saved prices. The owner's profit check shows the estimated monthly revenue and cost with the margin |
| While service is stopped for a failed plan payment, calls go to the fallback number (D-76, decided 5 Dec 2026) | Build: implementation pending; the stop itself is decided (D-63) |
| Owner changes plan or add-ons in the CRM, prorated upgrades, downgrades next period (owner, 4 Dec 2026) | Build, after the plan step |
| Owner onboarding: Stripe Checkout and the payment webhook (step 6), the identity provider's live connection (step 4) | Build after the owner sets up the Stripe and Persona accounts; the gates and the receiver are built (`sql/zella_owner_onboarding.sql`) |
| Billing build (plans in the database, usage rules, Billing & Subscription page, Stripe) | Build, in steps (architecture §17); open billing decisions D-45 to D-51 |
| Two-way AI messaging | Build (architecture §14.3) |
| Voicemails page, AI agents beyond the receptionist, marketing campaigns | Build; hidden from the sidebar until they exist |
| Meta channels in launch scope | Owner and counsel (D-39) |
| Calendar providers at launch | Owner (D-08) |
| Push notification provider | Owner (D-40) |
| Phone: "call in progress" strip and unread inbox counts (need live call status and read state) | Later, its own task (D-57, owner 25 Nov 2026) |
| Phone: owners choosing their own tabs | Later (D-56, owner 25 Nov 2026) |
| Self check-in | Later (D-15) |
| Call recording | Legal review (D-13) |
| Automatic deletion at end of retention | Built, not deployed, off: nothing is automatic. Purge runs approved by one Zella Voice owner who did not ask for them (Data retention; owner decision 4 Dec 2026, D-80: the asker never approves, and a non-owner admin's request needs an owner's approval), including a whole canceled business past its retention date (after a recorded final export offer at least 14 days old, refused while it has billing records, offer history or phone numbers, or while deleting would erase its audit history). Waits for legal review |

The full list of open decisions is in `docs/ARCHITECTURE.md` §23.2.

## 18. How a feature is "done"

A feature is done only when all of these hold (rulebook Part 21):

1. The database enforces its rules; the app only asks (`NN-6`).
2. It works for every industry through configuration, with no industry branch in code (`BIZ-10`).
3. Its live effects sit behind a switch that is off by default (`PRN-6`).
4. Tests pass in an isolated environment, including cross-tenant tests for anything that touches business data.
5. Migrations are version-guarded and have an exact rollback that deletes no data (`NN-10`).
6. The UI shows loading, error and unavailable states honestly; a failed load is never shown as zero or "all good".
7. This document, `docs/ARCHITECTURE.md` and `docs/MEMORY.md` are updated in the same pull request.
   `docs/BACKEND_SCHEMA.md` shows only what is live: it is regenerated in the pull request that records a migration as
   applied to production, never for built but unapplied work (owner, 4 Dec 2026).
8. CodeAnt AI has reviewed it (CodeRabbit before 5 Dec 2026, D-122), and the owner merged it or told Claude to merge it once the review was clean and the
   tests passed (`NN-5`).

## 19. Decided by the owner, not yet described above (4 and 5 Dec 2026)

These owner decisions change what a business, its customers or Zella Voice staff see or can do. Each is decided; most
are recorded on open pull requests and none of them is live yet. Details and status are in `docs/DECISIONS.md`.

| Area | What changes | Decision | Status |
|---|---|---|---|
| Costs | Plan prices and Zella Voice costs on the admin side are visible only to the two Zella Voice owners. No member of a business, owners included, ever sees Zella Voice's costs or profit; owners see their own plan and price in Billing. | D-85, D-94 | Decided, not built |
| Call costs | Each call's cost as Vapi reports it (total, transport, speech to text, model, voice, Vapi; the voice provider and characters) is kept under the call's own business, and the two Zella Voice owners read it per business and per voice provider with a two step sign in. A call whose end-of-call report was lost gets its cost too, from Vapi's call record when the call is reconciled; a cost Vapi never reported is never made up. Nobody at a business sees it. | D-310, D-309 | Built on an open PR (#824), not applied or deployed |
| Roles | Billing audit records (refunds, disputes, plan changes) are hidden from staff and viewers. Only managers, admins and owners assign work; staff never assign or claim records. Zella Voice admins set roles up to Manager only, only the business owner makes someone an Admin, and the business owner is told of every role change a Zella Voice admin makes. A Zella Voice admin can't move an existing Admin down or deactivate one; only the business owner can. A business's Security log shows Zella Voice staff as "Zella Voice admin", not their email. | D-86, D-91, D-115, D-172, D-173, D-181, D-183, D-184 | D-172, D-173 and D-181 built in merged #697; D-115 planned on open #296; D-86, D-91, D-183 and D-184 decided, not built |
| Google reviews | Only the business owner connects Google; one profile per business; unposted approved replies wait while Google is disconnected and show "Not posted: Google was disconnected" after 7 days. | D-90 | Built on open PRs, off |
| Email actions | Owners and admins can end Zella Voice support access, stop a number move until it completes, and ask for a texting registration to be resubmitted. The Texting registration card on Messaging setup says what happens to customer texts today: skipped, with the reason kept, until the registration is approved and the business has an active Zella Voice number, and never sent anywhere else; with both, "Not sent yet" while Zella Voice texting (`sms_live`) is off, and "couldn't check" when the server's answer can't be read (CodeAnt on #276). Ending support access applies to every read that starts after it. A stopped move is tried again only with the business's new consent, given after the stop (recorded to the minute, so from the minute after the stop's own). | D-93, D-133, D-234 | Partly built on open PRs |
| Numbers | A released number goes to another business only with a Zella Voice owner's approval and the 24 hour hold; returning one is still refused at the plan's number limit. | D-89, D-127 | Built on an open PR, not applied |
| Number orders | A business has at most one open order for its main number at a time (where two were already open before this change, only one of them is approved and bought); extra numbers (the extra phone number add-on) and each location's own number can be ordered alongside it. A number is ordered only while the business's plan and add-ons have room for it, checked when it is asked for, when it is approved and again just before it is bought, and from then until the purchase completes or fails it holds its place, so a number assigned by hand meanwhile can't take it; otherwise the admin is told to add the extra phone number add-on or move the business to a bigger plan. While a business has its own active number, another main number is approved and bought only when it was asked for as a replacement of that number, with a reason of 5 to 300 characters; the Numbers page's buy dialog offers "Replace this business's number" with a reason box once a business is chosen (owner, 15 Dec 2026, D-305). A business still in setup with no subscription is not limited today; once `sql/zella_plan_limits_closed.sql` is applied, a business with its own saved plan (`business_plans`) is limited by it with or without a subscription, and only one with neither is not. The setup panel follows the business's own main number order, however many orders other businesses have, and offers a main number only once it has read the business's own numbers (if that read fails it says so, with Try again, whatever state the order is in). The business's Phone tab always shows the same panel, which reads the numbers itself when the page couldn't. A failed number search is told in Zella Voice's own words, never the provider's. A request sent again with the same key must be the same request (purpose, business, reason and, for a release, its Vapi number id included); otherwise it is refused. | Owner, 14 Dec 2026 | Built, not applied or deployed (`sql/zella_number_orders_per_business.sql`, PR #832) |
| Port-out | A business asks for a port-out in its CRM; Zella Voice verifies it by a call to a number on record or a one-time email link, answers within 4 business hours, never blocks it for an unpaid bill; porting the last number cancels the plan at the end of the paid period. The PIN is shown once to the business owner. | D-97 to D-101 | Decided, not built |
| Cancellation | When a cancellation takes effect (end of the paid period) the business's numbers are released at once, after a plain warning to port out first; a port-out in progress holds its number. Replaces the 30-day release. | D-102 | Decided, not built |
| Contact limits | At most 2 call attempts per sequence and 1 after-visit check-in per visit, for every business; the "3 tries" and "after every visit" choices go away. When staff reschedule a callback whose 2 AI attempts are used up, the AI gets up to 2 more calls (audited). | D-103, D-104, D-192 | D-103 and D-192 built in merged #286, not applied; D-104 built on open #285, not applied |
| Plan limits | Calls at the same time come from the plan (Core 2, Nova 5, Apex 10, Custom set per business, 20 until set); the monthly spend cap starts at the plan's default ($100, $300, $600) and the business owner raises or lowers it, with no maximum (a Zella Voice owner can still set it); no limit on minute packs on Nova and Apex (price list v12; Core keeps 2 packs, 500 minutes). | D-105, D-106 (superseded for the cap), D-277 | D-105 and D-106 applied 8 Dec 2026; D-277 built, not applied |
| Receptionist problems | A business sees a plain apology when its receptionist can't be synced; the technical reason stays with Zella Voice admins. The AI model name is shown only to Zella Voice admins, and Zella Voice admins may change a business's AI model from the admin dashboard. | D-96, D-107, D-147 | D-107 built on an open PR, not applied; D-96 recorded on an open PR; D-147 decided, not built |
| Failed transfers | A refused or failed transfer makes exactly one urgent callback for the call; an emergency keeps its words even when the failure is reported late. | D-95, D-108 | Built on open PRs, not applied |
| Background work | Every automation, workflow, job and webhook takes the business from the stored record and refuses, records and alerts on mismatched data. Calendar sync checks an event belongs to the business before changing it. | D-109, D-120 | D-109 recorded with an isolation audit on an open PR; D-120 built on an open PR |
| Cross-business safety | A callback can never be linked to another business's call (the database refuses it). Every request, automation, job and webhook checks that each record and action belongs to the same business, and refuses and records a mismatch. | D-166, D-167 | D-166 applied 8 Dec 2026 (`zella_callback_call_tenant_fk`); for D-167 the mismatch record (`zella_tenant_mismatch_log`; nothing records into it yet: its only callers are the pending work envelope files (`zella_envelope_reminders`, `zella_envelope_followup_texts`), and no edge function or workflow posts to `zella_record_tenant_mismatch`; only the server role may read it, and no admin screen shows it yet) and the outgoing text and email destination check (`zella_dispatch_destination`) applied 8 Dec 2026, more fixes coming |
| Business exports | Only the business owner asks for an export, confirming with a fresh two step code; it runs at once with no Zella Voice approval, and the Zella Voice owners are told. A cancelled business's final export is prepared automatically and emailed; that link alone is enough, with no code (D-196). The owner can also open it in the CRM; transcripts and recordings are left out, and the screens say so, until the plan setting exists; one file per table; the owner sees each download. The export holds only the business's own data, from an explicit list of tables closed by default; Zella Voice's internal records about it (legal holds, internal alerts, billing quarantine, setup steps, staff audit entries) stay out unless counsel says a record must be included. | D-175 to D-177, D-185, D-196 | Being built |
| STOP to the shared number | A STOP sent to the shared Zella Voice texting number stops texts from every business that texted that person. | D-178 | Database part applied 8 Dec 2026 (`zella_shared_number_stop`); not in effect until the n8n Event Router is updated to call it (held: production's router is inactive) |
| Failed call reports | A failed call report is never dropped: with a known number the business gets an urgent callback task; with no number, Zella Voice admins get a platform alert. | D-180 | Decided, not built |
| Emergency emails | An emergency email queued while email was off, whose call was acknowledged later, is withdrawn when email is switched on. | D-110 | Built on an open PR, not applied |
| Unpaid plan | The business can sign in, see its data and pay, but can't add or change anything. Still allowed (D-124, D-132): opt-outs and consent, paying and billing, sign-in, two step setup and the person's own profile, marking notifications read, support tickets, customer data requests, exports, cancellation and deletion requests, and removing or deactivating a member. Team invitations are refused. Every business must have a fallback number, which callers are forwarded to. Staff, managers and viewers see only "Service is paused. Calls are going to the business's fallback number. Your owner has the details."; the stop's reason is shown to owners and admins only. While paused, a standalone add-on pack can't be bought (the Buy button comes back once paid; add-ons can still be chosen inside the resume checkout), owners and admins get Contact support in the payment alert, and Zella Voice sends no customer text or email, a manual "Send again" included, except what keeps opt-outs and consent right. The payment-stop switch stays off until every CRM page is swept; until then those pages show "Nothing was saved". A paused business resumes either by turning automatic payment back on (the card is charged for the current plan straight away, D-153) or through a prepaid checkout on its billing page, not by paying an invoice: Core, Nova, Apex and Custom plus add-ons, with a running total; paying resumes service at once on the chosen plan, a downgrade included; the payment emails link straight to that page. A standalone pack purchase and auto reload are refused while paused; add-ons chosen inside the checkout are allowed. Paying to resume cancels the earlier failed charge in the same step, so nobody is charged twice; a bill marked uncollectible comes back through the same checkout, with Contact support as a link (D-219, D-220). Social and review replies count as customer messages. Cancelling a pending invitation, disconnecting a calendar or integration, and the owner changing the fallback number stay allowed; an invitation sent before the pause can still be accepted, view only. A Zella Voice owner may give a goodwill grace period of any length; another Zella Voice admin at most 2 days. | D-112, D-124, D-126, D-131, D-132, D-152, D-154, D-206 to D-213, D-215 to D-217, D-219, D-220 | D-112, D-124, D-126, D-131 and D-132 planned on open #296; D-152, D-154, D-206 to D-213, D-215 to D-217, D-219 and D-220 decided, not built |
| Invitations | Until launch, business invitation emails sit behind their own live switch: while it is off, invitations are saved but not emailed, the screen says so, and "Send again" extends nothing and changes nothing, and shows a pop-up saying emails are off and where Zella Voice turns them on (D-187); staff resend them once it is on, with no special backlog feature (D-188). At launch the owner turns it on once, and from then on they always send. Zella Voice's own admin invitations always send and are never behind that switch. The business owner is always told when a Zella Voice admin invites someone to their business, and Zella Voice admins can't invite anyone to a business stopped for non-payment. | D-113, D-145, D-146, D-150, D-151, D-187, D-188, D-199 | D-113, D-150 and D-151 planned on an open PR; D-145 and D-146 decided, not built |
| Admin page | Plan changes from the admin business page pick Core, Nova or Apex; a hand-set price only through a Custom request. Overlapping closed days are refused (only the business owner sets them, D-163). | D-116, D-117 | Planned on an open PR |
| Closed days | A full closed day can't overlap any other entry on that date; several separate special-hours ranges on one date are allowed; overlapping or identical ranges are refused. Only the business owner sets closed days, in their own app; Zella Voice admins don't. | D-157, D-163 (D-158 superseded) | Decided, not built |
| Plan changes | A Zella Voice admin starts an upgrade only when the business asked (the reason is noted); the prorated bill is generated at once, the business owner pays it immediately in the app, and the plan changes only when it is paid. If Stripe permanently refuses that bill, the business stays on its paid plan with service on and a person is alerted with the exact amount; the upgrade completes once paid (D-182). Only the business owner downgrades, from their own CRM (the app for Core and Nova), from the next billing period; the admin dashboard doesn't start downgrades. A downgrade over the new plan's limits shows a pop-up with the benefits lost and the charge for keeping the extras, added to the bill if the owner accepts. | D-159 to D-162 | Decided, not built |
| Paid extras from admin | A paid extra (an extra seat or number) added from the admin dashboard is requested by the Zella Voice team, approved by a Zella Voice owner, and the business owner is told before being charged. | D-155 | Decided, not built |
| Refunds | No refund is ever made automatically. A business that wants one gets a call from Zella Voice first, and every refund is processed by a Zella Voice owner from the admin dashboard. | D-190 | Decided, not built |
| Number purchase approval | When a Zella Voice owner approves buying a phone number for a business, the approval shows the number's monthly cost and the business's plan room (for example "1 of 1 numbers used: this would be an extra, paid number"). | D-156 | Plan room built on an open PR; cost not built |
| Rollbacks | Undoing a security rule needs a Zella Voice owner's approval for that rollback. | D-119 | Built on open PRs, not applied |
| Reminders | A reminder refused for a rate limit waits 30 minutes before trying again. | D-129 | Built on an open PR, not applied |
| Customer erasure | Erasing a business's customer removes everything about them within 30 days, the "why they left" note included; only the opt-out list, a record of the deletion and tax amounts without names stay. | D-135, D-139 | Built, not applied (#684, #686 and its follow-ups #690, #692, #696, #698, #700, open) |
| Automatic payment | Zella Voice is prepaid. Automatic payment is on by default (turning it off asks for a reason, and turns auto top-up off). On: Stripe charges at renewal and service runs during the charge window, stopping only if the charge fails. Off: there is no plan bill; from 7 days before renewal the billing page offers the prepaid checkout (plans and add-ons, running total) and an emailed link; paying before the renewal date keeps service running on the chosen plan, and a checkout not paid by then stops service until paid (D-218). Once the early checkout is paid, an upgrade or extra line before renewal starts at once, with the prorated difference paid with the change. There are two ways back from a pause: turning automatic payment back on charges the card for the current plan straight away and resumes service (D-153, confirmed 6 Dec 2026; whether this also cancels the earlier failed charge and Stripe's remaining retries, or otherwise prevents a second charge, is unresolved (G-28, D-153 open)), or the owner pays through the Pay to resume checkout (D-217). With automatic payment on, the final notice email and text go out the day before Stripe's last automatic card retry; only the old day 5 notice (D5) is retired. Unpaid pay-as-you-go usage alone never stops service; it gets the normal unpaid-invoice reminders. | D-136 to D-138, D-140 to D-144, D-153, D-197, D-200, D-218 | Decided, not built |

## 20. Decided by the owner, not yet described above (6 and 7 Dec 2026)

Details and status are in `docs/DECISIONS.md` (D-235 to D-258). The Status column says which are applied to production.

| Area | What changes | Decision | Status |
|---|---|---|---|
| Callbacks | Two customers who share one phone each get their own callback. An unknown caller's requests combine only when the same caller ID shows them, or when the number is one staff typed in. Old open callbacks with no customer, not made by staff, whose number isn't their own call's caller ID are marked unverified once, only with the owner's approval at deploy. | D-235, D-236, D-238, D-239 | Applied to production 7 Dec 2026 (#725; the old-callback backfill skipped, no callbacks existed, D-257) |
| Lead forms that match a customer | A website, Facebook or Instagram form whose phone or email matches a customer on file never changes that customer. It makes a new lead for review, and nobody is contacted until staff confirm it. The form's consent counts only after that, never past an opt-out. Then staff call; the AI calls only when the owner is the business's only member. | D-237, D-240, D-241, D-243, D-244 | Built (#726 merged), not applied |
| Lead forms through support | A Zella Voice admin may resolve such a review through support, audited, with no opt-in and no call. | D-246 | Decided, not built |
| Lead form words for staff | Tasks, notifications and alerts use the owner's Version A words, for example "Return call requested: <name>" and "New lead needs review". | D-248 | Built (#726 merged), not applied |
| Lead forms from someone who opted out | A form is held when the details typed in it are blocked on every channel the form would use (its consent channels, plus calls if it asks for a call back), or anyone matching has asked not to be contacted at all. A held form keeps no details and gets no review, consent or call back. A partial opt-out keeps the normal review, and each blocked channel is skipped when staff confirm. With no customer on file, the form goes ahead but skips each blocked channel and a blocked call back. | D-254 | Built (#726 merged), not applied |
| Staff note when a call back is skipped | When a form's call back is skipped because calls are blocked, staff see "This customer previously asked not to be called, so we have not called them." | D-255 | Built (#726 merged), not applied |
| Reminders whose result was lost | When such a reminder is resolved, the booking's reminders are planned again for its current time, so a moved booking never gets an out-of-date text. | D-242 | Built (#677 merged), not applied |
| How to stop texts | Every text carries the exact standard stop line ("Reply STOP to opt out." or its Spanish equivalent). A text without it gets the line added when it is sent and in the preview; saving a template is never refused for it. Typed Inbox replies carry it at most once per conversation per day; team alert texts are exempt. | D-245, D-250 | Applied to production 7 Dec 2026 (#727); texting itself is not live yet |
| Merging customers | Merging two customers never undoes an opt-out on either one. | D-247 | Built on an open PR (#728), not applied |
| Phone number privacy | Records that need a phone number to match later keep only a keyed hash, made with one secret the owner enters in the vault before deploy. | D-249 | Applied to production for texts 7 Dec 2026 (#727, with the vault secret); #726 merged, not applied |
| Languages | Language follows the customer for every business, with no language setting and no per-language templates. The rule change (`AI-22`, `BIL-8`) is proposed for the owner's approval. | D-251 | Decided; earlier language setting to retire (D-253) |
| Voices | Only voices that speak both English and Spanish are offered, so one voice switches language with the caller. | D-252 | Decided, not built |
| Retiring the language setting | The language setting built before D-251 (the Zella Voice team's language choice, the plan's language limit, the plan step's languages field and the email about a language change) is removed in a follow-up pull request. Two parts are already in production, so they are removed by a new database change the owner approves. Screen changes need an owner-approved mock-up first. | D-253 | Decided, not built |
