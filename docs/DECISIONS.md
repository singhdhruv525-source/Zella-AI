# Zella Voice: owner decisions log

The single source for every owner decision (D-1 onward). Each decision is recorded twice: in the pull request that
builds it (`docs/ARCHITECTURE.md` decisions table and §23, `docs/MEMORY.md`, `docs/PRODUCT.md` where behavior
changes), and as a row here. A decision whose pull request is closed unmerged is not lost: it stays in this log.

Last checked: 7 Dec 2026 for D-235 to D-258 (except D-258's 8 Dec 2026 addendum, the owner's confirmation that it covers #736 and #737, which has not had that check yet), 6 Dec 2026 for D-219 to D-234, and 5 Dec 2026 for D-1 to D-218, against main, every remote branch and the owner's own messages. D-259 to D-263 were recorded on 8 Dec 2026, the day the owner decided them, and have not had that check yet. Main writes one-digit
numbers as D-01 to D-09; they are the same decisions as D-1 to D-9 here.

**How to add one:** take the next free number (check this file and every open branch first), add a row and a
paragraph here, and record it in the pull request that builds it. Only the owner decides; agents record what the
main session relays (`DEC-3`, `AGT-6`). Rule changes the owner has not approved go under
[Proposed rulebook updates](#proposed-rulebook-updates-owner-must-approve), never into `ZELLA_VOICE_RULES.md`.

**Status words:** Decided; Decided on a branch (open on main); Open (asked, not answered); Superseded; Not used;
Not found (no record anywhere).

## All decisions

| D | Date | Status | Decision | Where it is recorded or built |
|---|---|---|---|---|
| [D-1](#d-1) | 9 Nov 2026 | Decided | Lead calls are made by the AI | main (merged), ARCHITECTURE §13.3 |
| [D-2](#d-2) | 9 Nov 2026 | Decided | Lead call timing and attempts | main (merged), ARCHITECTURE §13.3 to §13.7 |
| [D-3](#d-3) | 9 Nov 2026 | Decided | Contact hours | main (merged), ARCHITECTURE §9.3, §23.1e |
| [D-4](#d-4) | 9 Nov 2026 | Open | Consent evidence for AI calls and texts to leads | open question (ARCHITECTURE §23.2) |
| [D-5](#d-5) | 9 Nov 2026 | Open | Public website and sales pipeline | open question (ARCHITECTURE §23.2) |
| [D-6](#d-6) | 9 Nov 2026 | Superseded | Who creates businesses | main (merged), ARCHITECTURE §10.3 |
| [D-7](#d-7) | 9 Nov 2026 | Decided | Phone numbers at registration | main (merged), ARCHITECTURE §10.10 |
| [D-8](#d-8) | 9 Nov 2026 | Open | Calendar providers at launch | open question (ARCHITECTURE §23.2) |
| [D-9](#d-9) | 9 Nov 2026 | Superseded | No plans or prices yet | main (merged), ARCHITECTURE §17 |
| [D-10](#d-10) | 9 Nov 2026 | Decided | Voicemail on lead calls | main (merged), ARCHITECTURE §13.7 |
| [D-11](#d-11) | 9 Nov 2026 | Decided | Callback after a provider-failed inbound call | main (merged), ARCHITECTURE §12 |
| [D-12](#d-12) | 9 Nov 2026 | Decided | Missed-call text and callbacks | main (merged), ARCHITECTURE §12 |
| [D-13](#d-13) | 9 Nov 2026 | Decided | Retention periods (with D-27) | main (merged), ARCHITECTURE §20, §23.1c |
| [D-14](#d-14) | 9 Nov 2026 | Decided | United States only at launch | main (merged), ARCHITECTURE header, §20 |
| [D-15](#d-15) | 9 Nov 2026 | Decided | Check-in | main (merged), ARCHITECTURE §15.2 |
| [D-16](#d-16) | 9 Nov 2026 | Open | Review requests: service or marketing | open question (ARCHITECTURE §23.2) |
| [D-17](#d-17) | 9 Nov 2026 | Open | What counts as "contacted" | open question (ARCHITECTURE §23.2) |
| [D-18](#d-18) | 18 Nov 2026 | Decided | Caller verification for booking changes by phone | main (merged), ARCHITECTURE §23.1b, REQ-ID-01 |
| [D-19](#d-19) | 26 Nov 2026 | Decided (its Zella Voice address fallback superseded by D-263) | Gmail and Outlook mailbox integration | main (merged), ARCHITECTURE §14 (email sending) |
| [D-20](#d-20) | 9 Nov 2026 | Decided | Lower-risk industries first | main (merged), ARCHITECTURE §22 |
| [D-21](#d-21) | 9 Nov 2026 | Decided | Brand: always "Zella Voice" | main (merged), all documents |
| [D-22](#d-22) | 9 Nov 2026 | Open | Engineering threshold: when a queue is stuck | open question (ARCHITECTURE §23.2, with D-26 and D-28) |
| [D-23](#d-23) | 9 Nov 2026 | Decided | Contact frequency | main (merged), ARCHITECTURE §9.3 |
| [D-24](#d-24) | 9 Nov 2026 | Open | Minimum knowledge before activation | open question (ARCHITECTURE §23.2) |
| [D-25](#d-25) | 9 Nov 2026 | Decided | No pause | main (merged), ARCHITECTURE §17.8, REQ-LC-20 |
| [D-26](#d-26) | 9 Nov 2026 | Open | Engineering threshold: call reconciliation delay | open question (ARCHITECTURE §23.2) |
| [D-27](#d-27) | 9 Nov 2026 | Decided | Call recording off until legal review | main (merged), ARCHITECTURE REQ-VOX-09, §23.1c |
| [D-28](#d-28) | 9 Nov 2026 | Open | Engineering threshold: calendar freshness | open question (ARCHITECTURE §23.2) |
| [D-29](#d-29) | 9 Nov 2026 | Open | Waitlist ranking and offers | open question (ARCHITECTURE §23.2) |
| [D-30](#d-30) | 9 Nov 2026 | Open | Expiry of abandoned Create Business drafts | open question (ARCHITECTURE §23.2) |
| [D-31](#d-31) | 9 Nov 2026 | Open | Monitoring and pager provider | open question (ARCHITECTURE §23.2) |
| [D-32](#d-32) | 9 Nov 2026 | Decided (20 Dec 2026) | No hourly cap on AI text replies: the texts the business has are the only limit | ARCHITECTURE REQ-MSG-42, #851 |
| [D-33](#d-33) | 9 Nov 2026 | Open | Default AI budget per business | open question (ARCHITECTURE §23.2) |
| [D-34](#d-34) | 13 Nov 2026 | Decided | Payment provider: Stripe | main (merged), ARCHITECTURE §17, §19, §39 |
| [D-35](#d-35) | 9 Nov 2026 | Open | Overriding a resource conflict | open question (ARCHITECTURE §23.2) |
| [D-36](#d-36) | 9 Nov 2026 | Open | Late arrival before a no-show prompt | open question (ARCHITECTURE §23.2) |
| [D-37](#d-37) | n/a | Not found | No record on any branch | none |
| [D-38](#d-38) | 9 Nov 2026 | Open (partly decided) | Platform contact ceiling values | open question (ARCHITECTURE §23.2) |
| [D-39](#d-39) | 9 Nov 2026 | Decided (25 Dec 2026): left out of launch | WhatsApp, Instagram and Messenger | ARCHITECTURE §23.2; the code stays, switched off |
| [D-40](#d-40) | 9 Nov 2026 | Open | Push notification service | open question (ARCHITECTURE §23.2) |
| [D-41](#d-41) | 12 Nov 2026 | Decided (revised 4 Dec 2026) | Commercial policy and plans | main (merged), ARCHITECTURE §17 |
| [D-42](#d-42) | 13 Nov 2026 | Decided (revised 2 Dec 2026) | Monthly refresh and pack rollover | main (merged), ARCHITECTURE §17.5 |
| [D-43](#d-43) | 13 Nov 2026 | Decided | Texts and emails at 100% | main (merged), ARCHITECTURE §17.6 |
| [D-44](#d-44) | 13 Nov 2026 | Decided | Minutes at 100% (overage) | main (merged), ARCHITECTURE §17.8 |
| [D-45](#d-45) | 4 Dec 2026 | Decided | Fair-use review | main (merged), ARCHITECTURE REQ-BIL-25 |
| [D-46](#d-46) | 9 Nov 2026 | Partly decided | Yearly plans | open question (ARCHITECTURE §23.2) |
| [D-47](#d-47) | 4 Dec 2026 | Decided | Price hold | main (merged), ARCHITECTURE REQ-BIL-35 |
| [D-48](#d-48) | 9 Nov 2026 | Open | Trial limits | open question (ARCHITECTURE §23.2) |
| [D-49](#d-49) | 9 Nov 2026 | Open | HIPAA add-on | open question (ARCHITECTURE §23.2) |
| [D-50](#d-50) | 13 Nov 2026 | Open | Sales tax | open question (ARCHITECTURE §23.2) |
| [D-51](#d-51) | 13 Nov 2026 | Open | Stripe account verification | open question (ARCHITECTURE §23.2) |
| [D-52](#d-52) | 27 Nov 2026 | Decided | Calls whose number and phone ID name two businesses | main (merged), ARCHITECTURE REQ-VOX-ISO-06 |
| [D-53](#d-53) | 28 Nov 2026 | Decided | Workflow failure emails | main (merged), ARCHITECTURE §23.2 |
| [D-54](#d-54) | 13 Nov 2026 | Decided | Variable charges in USD | main (merged), PAYMENTS_ARCHITECTURE §6.4, §6.9 |
| [D-55](#d-55) | n/a | Not found | No record on any branch | none |
| [D-56](#d-56) | 25 Nov 2026 | Decided (later work) | Owners choosing their own phone tabs | main (merged), ARCHITECTURE §23.1d |
| [D-57](#d-57) | 25 Nov 2026 | Decided (later work) | Live call strip and unread counts | main (merged), ARCHITECTURE §23.1d |
| [D-58](#d-58) | 4 Dec 2026 | Decided (by D-328, 20 Dec 2026) | The Zella Voice app's look: the Zella Voice colours, tokens and Geist with a modern interface | ARCHITECTURE §23.2 (answered) |
| [D-59](#d-59) | 4 Dec 2026 | Decided | How the app is built | main (merged), ARCHITECTURE §23.2 |
| [D-60](#d-60) | 4 Dec 2026 | Decided | Sign-in methods | main (merged), ARCHITECTURE §10.3 |
| [D-61](#d-61) | 4 Dec 2026 | Open | Store accounts | open question (ARCHITECTURE §23.2) |
| [D-62](#d-62) | 4 Dec 2026 | Decided | Self sign-up details | main (merged), ARCHITECTURE REQ-LC-03 |
| [D-63](#d-63) | 4 Dec 2026 | Decided | Failed plan payment stops service at once | main (merged), ARCHITECTURE REQ-BIL-33 |
| [D-64](#d-64) | 4 Dec 2026 | Decided | Downgrade and a lost paid add-on | main (merged), ARCHITECTURE §17.3 |
| [D-65](#d-65) | 4 Dec 2026 | Decided | Spend cap and add-on fees | main (merged), ARCHITECTURE §17.3 |
| [D-66](#d-66) | 4 Dec 2026 | Decided | Who buys add-ons in the CRM | main (merged), ARCHITECTURE §17.3 |
| [D-67](#d-67) | 4 Dec 2026 | Decided | Skipping the add-ons step | main (merged), ARCHITECTURE §17.3 |
| [D-68](#d-68) | 4 Dec 2026 | Open | Add-ons that need counsel | open question (ARCHITECTURE §23.2) |
| [D-69](#d-69) | 4 Dec 2026 | Decided | Nova automation cap | main (merged), ARCHITECTURE §17.3 |
| [D-70](#d-70) | 4 Dec 2026 | Decided | Industry packs | main (merged), ARCHITECTURE §17.3 |
| [D-71](#d-71) | 4 Dec 2026 | Decided | Add-on costs in the margin view | main (merged), ARCHITECTURE §17.3 |
| [D-72](#d-72) | 4 Dec 2026 | Decided | Who sees costs | main (merged) (records it); code on [#227](https://github.com/singhdhruv525-source/Zella-AI/pull/227) (merged) |
| [D-73](#d-73) | 4 Dec 2026 | Open | Bills | open question (ARCHITECTURE §23.2) |
| [D-74](#d-74) | 4 Dec 2026 | Decided | A failed add-on renewal | main (merged), ARCHITECTURE §17.3 |
| [D-75](#d-75) | 4 Dec 2026 | Open | Backend questions on limits | open question (ARCHITECTURE §23.2) |
| [D-76](#d-76) | 5 Dec 2026 | Decided (reconfirmed 5 Dec 2026) | What callers hear while service is stopped for non-payment | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open); ARCHITECTURE §23.1g |
| [D-77](#d-77) | 4 Dec 2026 | Decided (changed by D-278) | Smaller plans and the web CRM | main (merged), ARCHITECTURE REQ-MOB-01a |
| [D-78](#d-78) | 4 Dec 2026 | Decided (16 Dec 2026, D-315 point 4) | Web CRM access after a downgrade to Core (D-278): it closes at the next page load | ARCHITECTURE §23.2, D-316 |
| [D-79](#d-79) | 4 Dec 2026 | Decided | Who approves Custom prices, discounts and trials | main (merged), rulebook header, ARCHITECTURE §23.2 |
| [D-80](#d-80) | 4 Dec 2026 | Decided | Two Zella Voice owners | main (merged); code [#247](https://github.com/singhdhruv525-source/Zella-AI/pull/247) (merged) |
| [D-81](#d-81) | 4 Dec 2026 | Decided | Emergency when passing calls to a person is off | main (merged); email [#248](https://github.com/singhdhruv525-source/Zella-AI/pull/248) (merged) |
| [D-82](#d-82) | 4 Dec 2026 | Decided | Phone designs start from UXKIN | main (merged), ARCHITECTURE REQ-MOB-18 |
| [D-83](#d-83) | 4 Dec 2026 | Decided | Emergency outside transfer hours with passing calls on | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-84](#d-84) | 4 Dec 2026 | Decided | Business data exports | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-85](#d-85) | 4 Dec 2026 | Decided | Plan costs in admin | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-86](#d-86) | 4 Dec 2026 | Decided | Billing history inside a business | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-87](#d-87) | 4 Dec 2026 | Decided | Google Business Profile sign-in | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); built in [#267](https://github.com/singhdhruv525-source/Zella-AI/pull/267) (open), [#268](https://github.com/singhdhruv525-source/Zella-AI/pull/268) (open), [#270](https://github.com/singhdhruv525-source/Zella-AI/pull/270) (open), [#271](https://github.com/singhdhruv525-source/Zella-AI/pull/271) (open) |
| [D-88](#d-88) | 4 Dec 2026 | Decided (approval step superseded by D-175) | Who receives a business export | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-89](#d-89) | 4 Dec 2026 | Decided | Reusing a released phone number | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); built in [#266](https://github.com/singhdhruv525-source/Zella-AI/pull/266) (open) |
| [D-90](#d-90) | 4 Dec 2026 | Decided | Google sign-in details | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); built in [#267](https://github.com/singhdhruv525-source/Zella-AI/pull/267) (open) to [#271](https://github.com/singhdhruv525-source/Zella-AI/pull/271) (open) |
| [D-91](#d-91) | 4 Dec 2026 | Decided (narrowed by D-231) | Who assigns work | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-92](#d-92) | 4 Dec 2026 | Decided (extended by D-176, D-177; 24 hours, not 7 days: D-368) | Export download link | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-93](#d-93) | 4 Dec 2026 | Decided (refined by D-234) | Actions promised in emails | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); plan [#273](https://github.com/singhdhruv525-source/Zella-AI/pull/273) (open); support access [#274](https://github.com/singhdhruv525-source/Zella-AI/pull/274) (open) |
| [D-94](#d-94) | 5 Dec 2026 | Decided | Costs hidden from businesses | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-95](#d-95) | 5 Dec 2026 | Decided | One callback per failed transfer | [#278](https://github.com/singhdhruv525-source/Zella-AI/pull/278) (open) |
| [D-96](#d-96) | 5 Dec 2026 | Decided | Where the AI model name may be shown | [#281](https://github.com/singhdhruv525-source/Zella-AI/pull/281) (open) |
| [D-97](#d-97) | 5 Dec 2026 | Decided | How a port-out starts (PO1) | [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open) |
| [D-98](#d-98) | 5 Dec 2026 | Decided (refined by D-233) | Port-out PIN (PO2, PO3) | [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open) |
| [D-99](#d-99) | 5 Dec 2026 | Decided | Port-out response time (PO4) | [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open) |
| [D-100](#d-100) | 5 Dec 2026 | Decided | Unpaid bills never block a port-out (PO5) | [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open) |
| [D-101](#d-101) | 5 Dec 2026 | Decided | Porting out the last number (PO6) | [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open) |
| [D-102](#d-102) | 5 Dec 2026 | Decided | Numbers after cancellation (PO7) | [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open) |
| [D-103](#d-103) | 5 Dec 2026 | Decided | At most 2 call attempts per sequence (PL2) | [#286](https://github.com/singhdhruv525-source/Zella-AI/pull/286) (merged) |
| [D-104](#d-104) | 5 Dec 2026 | Decided | At most 1 check-in per visit (PL7) | [#285](https://github.com/singhdhruv525-source/Zella-AI/pull/285) (open) |
| [D-105](#d-105) | 5 Dec 2026 | Decided | Calls at the same time come from the plan (PL3) | [#287](https://github.com/singhdhruv525-source/Zella-AI/pull/287) (open) |
| [D-106](#d-106) | 5 Dec 2026 | Superseded (by D-277 for the spend cap, 9 Dec 2026) | Auto-reload cap comes from the plan (PL4) | [#289](https://github.com/singhdhruv525-source/Zella-AI/pull/289) (open) |
| [D-107](#d-107) | 5 Dec 2026 | Decided | Plain apology when the receptionist can't be synced | [#291](https://github.com/singhdhruv525-source/Zella-AI/pull/291) (open) |
| [D-108](#d-108) | 5 Dec 2026 | Decided | The one callback when an emergency transfer fails late | [#292](https://github.com/singhdhruv525-source/Zella-AI/pull/292) (open) |
| [D-109](#d-109) | 5 Dec 2026 | Decided | Background work verifies the business from the stored record | [#290](https://github.com/singhdhruv525-source/Zella-AI/pull/290) (open) |
| [D-110](#d-110) | 5 Dec 2026 | Decided | Emergency email queued while email was off | [#288](https://github.com/singhdhruv525-source/Zella-AI/pull/288) (open) |
| [D-111](#d-111) | 5 Dec 2026 | Decided | Legal hold and a Vapi deletion already in flight | [#232](https://github.com/singhdhruv525-source/Zella-AI/pull/232) (merged) |
| [D-112](#d-112) | 5 Dec 2026 | Decided | No read-only stage for non-payment | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (plan; built as R12) |
| [D-113](#d-113) | 5 Dec 2026 | Decided (scoped by D-146) | Business invitation emails switch | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) |
| [D-114](#d-114) | 5 Dec 2026 | Decided | When a number release request expires | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) |
| [D-115](#d-115) | 5 Dec 2026 | Decided (admin path superseded by D-173) | Role changes from the admin business page | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) |
| [D-116](#d-116) | 5 Dec 2026 | Decided | Changing plan from the admin business page | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) |
| [D-117](#d-117) | 5 Dec 2026 | Decided (narrowed by D-163) | Overlapping closed days | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) |
| [D-118](#d-118) | 5 Dec 2026 | Decided | Who retries a stuck call deletion | [#232](https://github.com/singhdhruv525-source/Zella-AI/pull/232) (merged) |
| [D-119](#d-119) | 5 Dec 2026 | Decided | Rollback of a security rule needs an owner's approval | [#358](https://github.com/singhdhruv525-source/Zella-AI/pull/358) (open), [#491](https://github.com/singhdhruv525-source/Zella-AI/pull/491) (open) |
| [D-120](#d-120) | 5 Dec 2026 | Decided | Calendar sync verifies an event before changing it | [#605](https://github.com/singhdhruv525-source/Zella-AI/pull/605) (open) |
| [D-121](#d-121) | 5 Dec 2026 | Decided | A checkout that never reached Stripe releases the plan | [#604](https://github.com/singhdhruv525-source/Zella-AI/pull/604) (open) |
| [D-122](#d-122) | 5 Dec 2026 | Decided | CodeAnt AI replaces CodeRabbit | [#297](https://github.com/singhdhruv525-source/Zella-AI/pull/297) (merged) |
| [D-123](#d-123) | 5 Dec 2026 | Decided | How a failed payment stops service | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12) |
| [D-124](#d-124) | 5 Dec 2026 | Decided | Writes refused while unpaid | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12) |
| [D-125](#d-125) | 5 Dec 2026 | Decided | Payment stop behind a live switch | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12) |
| [D-126](#d-126) | 5 Dec 2026 | Decided (refined by D-228) | Fallback number is mandatory | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12c) |
| [D-127](#d-127) | 5 Dec 2026 | Decided | Returning a released number at the plan's number limit | [#266](https://github.com/singhdhruv525-source/Zella-AI/pull/266) (open) |
| [D-128](#d-128) | 5 Dec 2026 | Decided | Linking a message from an unrecognized caller | [#262](https://github.com/singhdhruv525-source/Zella-AI/pull/262) (merged) (records it; build is its own PR) |
| [D-129](#d-129) | 5 Dec 2026 | Decided | Reminder emails and texts retry like follow-ups | [#677](https://github.com/singhdhruv525-source/Zella-AI/pull/677) (open) |
| [D-130](#d-130) | n/a | Not used | Never used | none |
| [D-131](#d-131) | 5 Dec 2026 | Decided (refined by D-228) | Fallback number enforced by the database | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) |
| [D-132](#d-132) | 5 Dec 2026 | Decided | What stays allowed while stopped for non-payment | [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12b) |
| [D-133](#d-133) | 5 Dec 2026 | Decided | Ending support access and reads in flight | [#274](https://github.com/singhdhruv525-source/Zella-AI/pull/274) (open) |
| [D-134](#d-134) | 5 Dec 2026 | Decided (being recorded) | Sample data in the release rehearsal | branch stacked on [#284](https://github.com/singhdhruv525-source/Zella-AI/pull/284) (open), being recorded by another agent |
| [D-135](#d-135) | 5 Dec 2026 | Decided | Erasing a customer clears the "why they left" note | being built on top of [#680](https://github.com/singhdhruv525-source/Zella-AI/pull/680) (open) |
| [D-136](#d-136) | 5 Dec 2026 | Decided (refined by D-142) | Stripe charges only when automatic payment is on | not built; a payments review is checking the code |
| [D-137](#d-137) | 5 Dec 2026 | Decided (changed by D-218) | Automatic payment off: service stops at renewal until paid | not built; a payments PR will implement it |
| [D-138](#d-138) | 5 Dec 2026 | Decided (updated by D-218) | Prepaid: the renewal bill is issued 7 days early | not built; payments PR |
| [D-139](#d-139) | 5 Dec 2026 | Decided (refined by D-232) | Erasing a customer removes everything | [#686](https://github.com/singhdhruv525-source/Zella-AI/pull/686) (open), follow-ups [#690](https://github.com/singhdhruv525-source/Zella-AI/pull/690), [#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692), [#696](https://github.com/singhdhruv525-source/Zella-AI/pull/696), [#698](https://github.com/singhdhruv525-source/Zella-AI/pull/698), [#700](https://github.com/singhdhruv525-source/Zella-AI/pull/700) (open); not applied |
| [D-140](#d-140) | 5 Dec 2026 | Decided | Automatic payment on by default | not built; payments PR |
| [D-141](#d-141) | 5 Dec 2026 | Decided | No auto top-up without automatic payment | not built; payments PR |
| [D-142](#d-142) | 5 Dec 2026 | Decided (refines D-136) | Service keeps running during Stripe's charge window | not built; payments PR |
| [D-143](#d-143) | 5 Dec 2026 | Decided (changed by D-218) | Plan change inside the 7 days before renewal | not built; payments PR |
| [D-144](#d-144) | 5 Dec 2026 | Decided (changed by D-218) | Upgrade after the next period was paid early | not built; payments PR |
| [D-145](#d-145) | 5 Dec 2026 | Decided | Business invitation switch until launch | not built yet |
| [D-146](#d-146) | 5 Dec 2026 | Decided | Zella Voice admin invitations always send | not built yet |
| [D-147](#d-147) | 5 Dec 2026 | Decided | Zella Voice admins may change a business's AI model | not built yet |
| [D-148](#d-148) | 5 Dec 2026 | Decided | Admin dashboard first, then the CRM redesign | working plan (agents' conduct notes); no PR |
| [D-149](#d-149) | 5 Dec 2026 | Decided (reconfirmed 5 Dec 2026) | Every screen is built by a 4-step team | working process for every screen; no PR |
| [D-150](#d-150) | 5 Dec 2026 | Decided | No admin invitations to a business stopped for non-payment | being built in R8 of the #169 rebuild ([#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)) |
| [D-151](#d-151) | 5 Dec 2026 | Decided | Owner told when a Zella Voice admin invites someone | being built in R8 of the #169 rebuild ([#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)) |
| [D-152](#d-152) | 5 Dec 2026 | Decided | What staff see while a business is paused for payment | not built yet |
| [D-153](#d-153) | 5 Dec 2026 | Decided (confirmed 6 Dec 2026) | Turning automatic payment back on while paused | not built; payments PR |
| [D-154](#d-154) | 5 Dec 2026 | Decided | Goodwill grace period for a paused business | not built yet |
| [D-155](#d-155) | 5 Dec 2026 | Decided | Paid extras added from the admin dashboard | not built yet |
| [D-156](#d-156) | 5 Dec 2026 | Decided | Number purchase approval shows cost and plan room | plan room in [#688](https://github.com/singhdhruv525-source/Zella-AI/pull/688) (open); cost in a follow-up PR, not built |
| [D-157](#d-157) | 5 Dec 2026 | Decided | Closed days overlap rule | not built yet (refines D-117, [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)) |
| [D-158](#d-158) | 5 Dec 2026 | Superseded | Owner told when a Zella Voice admin changes closed days | not built yet |
| [D-159](#d-159) | 5 Dec 2026 | Decided (refined by D-161) | Admin-started upgrade confirmed by the business owner | not built yet |
| [D-160](#d-160) | 5 Dec 2026 | Decided | Downgrades only by the business owner, from the next period | not built yet |
| [D-161](#d-161) | 5 Dec 2026 | Decided | Admin-started upgrades only on the business's request, paid at once | not built yet |
| [D-162](#d-162) | 5 Dec 2026 | Decided | Downgrade over the new plan's limits | not built yet |
| [D-163](#d-163) | 5 Dec 2026 | Decided | Closed days are set only by the business owner | not built yet; changes the admin closed-days part of [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) |
| [D-164](#d-164) | 5 Dec 2026 | Decided | The design rule is the current DESIGN_SYSTEM.md; mock-ups use real components | working process; ARCHITECTURE §23.1g on [#693](https://github.com/singhdhruv525-source/Zella-AI/pull/693) (open) |
| [D-165](#d-165) | 5 Dec 2026 | Decided | Industry-based CRM design, 28 mock-ups | not started (after the admin dashboard) |
| [D-166](#d-166) | 5 Dec 2026 | Decided | Callback linked to another business's call: full fix | built in [#710](https://github.com/singhdhruv525-source/Zella-AI/pull/710) (merged), not applied |
| [D-167](#d-167) | 5 Dec 2026 | Decided | Tenant isolation everywhere | audit PR coming (`docs/archive/TENANT_ISOLATION_AUDIT.md`) |
| [D-168](#d-168) | 5 Dec 2026 | Decided | Resend wording | design system word table (main); sweep as needed |
| [D-169](#d-169) | 5 Dec 2026 | Decided | A dedicated tenant isolation specialist | working process; audit PR coming |
| [D-170](#d-170) | 5 Dec 2026 | Decided | Build business export delivery now | being built by the screen team; no PR yet |
| [D-171](#d-171) | 5 Dec 2026 | Decided | Main asks CodeAnt to review every changed head | working process |
| [D-172](#d-172) | 5 Dec 2026 | Decided | Owner told when a Zella Voice admin changes a member's role | [#697](https://github.com/singhdhruv525-source/Zella-AI/pull/697) (merged) |
| [D-173](#d-173) | 5 Dec 2026 | Decided | Zella Voice admins set roles up to Manager only | [#697](https://github.com/singhdhruv525-source/Zella-AI/pull/697) (merged) |
| [D-174](#d-174) | 5 Dec 2026 | Decided | R8 v2 staff invitations mock-up approved | R8 of the #169 rebuild ([#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)), being built |
| [D-175](#d-175) | 5 Dec 2026 | Decided | Exports need no Zella Voice approval | being built (D-170) |
| [D-176](#d-176) | 5 Dec 2026 | Decided (confirmed by D-196) | Final export prepared on cancelling | being built (D-170) |
| [D-177](#d-177) | 5 Dec 2026 | Decided | Opening an export in the CRM; what it holds | being built (D-170) |
| [D-178](#d-178) | 5 Dec 2026 | Decided | STOP to the shared Zella Voice texting number | its own fix PR, not built yet |
| [D-179](#d-179) | 5 Dec 2026 | Decided | G4 work envelope rollout | G4 work, being built |
| [D-180](#d-180) | 5 Dec 2026 | Decided | A failed call report is never dropped (F-17) | not built yet |
| [D-181](#d-181) | 5 Dec 2026 | Decided | Zella Voice admins can't move a business Admin down | [#697](https://github.com/singhdhruv525-source/Zella-AI/pull/697) (merged) |
| [D-182](#d-182) | 5 Dec 2026 | Decided | A failed top-up bill for an upgrade | not built; payments PR |
| [D-183](#d-183) | 5 Dec 2026 | Decided | Only the business owner deactivates a business Admin | its own small PR, not built yet |
| [D-184](#d-184) | 5 Dec 2026 | Decided (words changed by D-363) | Zella Voice staff shown as "Zella Voice admin" in a business's Security log | built with D-363, not applied |
| [D-185](#d-185) | 5 Dec 2026 | Decided | A business export holds only the business's own data (F-18) | not built yet (audit finding F-18) |
| [D-186](#d-186) | 5 Dec 2026 | Decided | The model-name check blocks new commits only | [#279](https://github.com/singhdhruv525-source/Zella-AI/pull/279) (open) |
| [D-187](#d-187) | 5 Dec 2026 | Decided (made exact by D-199) | "Send again" while invitation emails are off | [#704](https://github.com/singhdhruv525-source/Zella-AI/pull/704) (open) |
| [D-188](#d-188) | 5 Dec 2026 | Decided | No backlog feature for invitations saved before launch | nothing to build |
| [D-189](#d-189) | 5 Dec 2026 | Decided | CodeAnt's chat answer counts as its final review | working process |
| [D-190](#d-190) | 5 Dec 2026 | Decided | No automatic refunds; retention first, owner processes every refund | not built yet; the built `zella_extra_line_refund_late` still refunds a late extra-line payment on its own and must change before payments go live |
| [D-191](#d-191) | 5 Dec 2026 | Decided | AI model names in old migrations stay as history | [#717](https://github.com/singhdhruv525-source/Zella-AI/pull/717) (open) |
| [D-192](#d-192) | 5 Dec 2026 | Decided | A staff reschedule gives the AI a new callback sequence | [#286](https://github.com/singhdhruv525-source/Zella-AI/pull/286) (merged) |
| [D-193](#d-193) | 5 Dec 2026 | Decided | Export file purge stays off until go-live | [#700](https://github.com/singhdhruv525-source/Zella-AI/pull/700) (open) |
| [D-194](#d-194) | 5 Dec 2026 | Decided | A PR is done only when CodeAnt finds no issues | working process |
| [D-195](#d-195) | 5 Dec 2026 | Decided | D-103's data change also stops AI calls on used-up callbacks | [#286](https://github.com/singhdhruv525-source/Zella-AI/pull/286) (merged) |
| [D-196](#d-196) | 5 Dec 2026 | Decided (24 hours, not 7 days: D-368) | A cancelled business's automatic export: the link alone is enough | being built (D-170) |
| [D-197](#d-197) | 5 Dec 2026 | Decided | Keep the D4 final notice; retire only D5 | [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open) |
| [D-198](#d-198) | 5 Dec 2026 | Decided | One-time hand edit of the call intelligence workflow | [#717](https://github.com/singhdhruv525-source/Zella-AI/pull/717) (open) |
| [D-199](#d-199) | 5 Dec 2026 | Decided | "Send again" changes nothing unless emails are on at the last check | [#704](https://github.com/singhdhruv525-source/Zella-AI/pull/704) (open) |
| [D-200](#d-200) | 5 Dec 2026 | Decided | Unpaid pay-as-you-go usage never stops service on its own | [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open) |
| [D-201](#d-201) | 5 Dec 2026 | Decided | The renewal hour belongs to the new period | [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open) (design) and [#703](https://github.com/singhdhruv525-source/Zella-AI/pull/703) (open) |
| [D-202](#d-202) | 5 Dec 2026 | Decided (updated by D-220) | Wording for an uncollectible plan bill | [#702](https://github.com/singhdhruv525-source/Zella-AI/pull/702) (open) |
| [D-203](#d-203) | 5 Dec 2026 | Decided | Revoke default function grants to anon and authenticated | queued as a small PR; not built yet |
| [D-204](#d-204) | 5 Dec 2026 | Decided | Entry-point authentication gaps fixed after the payment-stop series | queued after the payment-stop PRs |
| [D-205](#d-205) | 5 Dec 2026 | Superseded (by D-276, 9 Dec 2026) | One Vapi assistant per business for outbound calls (G-45) | un-held and widened by D-276; nothing built |
| [D-206](#d-206) | 5 Dec 2026 | Decided | Add-on packs can't be bought while paused | not built yet |
| [D-207](#d-207) | 5 Dec 2026 | Decided (updated by D-220) | Contact support from the payment alert | not built yet |
| [D-208](#d-208) | 5 Dec 2026 | Decided | Sweep the remaining CRM pages before the payment stop is switched on | follow-up PR, not built yet |
| [D-209](#d-209) | 5 Dec 2026 | Decided | No customer texts or emails while paused | not built yet |
| [D-210](#d-210) | 5 Dec 2026 | Decided (updated by D-217) | No pack purchases or auto reload while paused | not built yet |
| [D-211](#d-211) | 5 Dec 2026 | Decided | An invitation sent before the pause can still be accepted | not built yet |
| [D-212](#d-212) | 5 Dec 2026 | Decided | Cancelling invitations and disconnecting integrations while paused | not built yet |
| [D-213](#d-213) | 5 Dec 2026 | Decided | The owner can change the fallback number while paused | not built yet |
| [D-214](#d-214) | 5 Dec 2026 | Decided (changed by D-218) | No early-bill promise in the Auto pay off dialog yet (replaced 8 Dec: keep a pay-early line, ship with the D-218 early checkout) | [#702](https://github.com/singhdhruv525-source/Zella-AI/pull/702) (open) |
| [D-215](#d-215) | 5 Dec 2026 | Decided | Social and review replies count as customer messages while paused | not built yet |
| [D-216](#d-216) | 5 Dec 2026 | Decided (updated by D-217) | Choosing a plan to resume while paused | not built yet |
| [D-217](#d-217) | 5 Dec 2026 | Decided | A paused business resumes through a prepaid checkout | its own PR after the payment-stop series; not built yet |
| [D-218](#d-218) | 5 Dec 2026 | Decided | The early bill is the same prepaid checkout | not built; payments PR |
| [D-219](#d-219) | 6 Dec 2026 | Decided | Paying to resume cancels the earlier failed charge | not built; payments PR |
| [D-220](#d-220) | 6 Dec 2026 | Decided | An uncollectible bill comes back through Pay to resume | not built; payments PR |
| [D-221](#d-221) | 6 Dec 2026 | Decided (clarified by D-226) | No sidebar; all navigation on top | TopTabs shell built for admin pages (REQ-ADM-23); CRM after the admin dashboard (D-148) |
| [D-222](#d-222) | 6 Dec 2026 | Decided (scope set by D-225) | Settings: one row of category tabs, pages in a dropdown | DESIGN_SYSTEM follow-up in [#683](https://github.com/singhdhruv525-source/Zella-AI/pull/683) (open); not built yet |
| [D-223](#d-223) | 6 Dec 2026 | Decided | No separate text for the C10 email | [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open) at 6e951236 (REQ-BIL-28 and the BILLING_EMAILS text section reworded there) |
| [D-224](#d-224) | 6 Dec 2026 | Decided | Paused-for-payment screens and the Settings dropdown approved | [#683](https://github.com/singhdhruv525-source/Zella-AI/pull/683) (open) and the payment-stop screens |
| [D-225](#d-225) | 6 Dec 2026 | Decided | The Settings dropdown applies to both apps | [#683](https://github.com/singhdhruv525-source/Zella-AI/pull/683) (open) (business app); admin dashboard PR later |
| [D-226](#d-226) | 6 Dec 2026 | Decided | "No sidebar" means no second sidebar inside pages | TopTabs shell (REQ-ADM-23); CRM after the admin dashboard (D-148) |
| [D-227](#d-227) | 6 Dec 2026 | Decided | A mock-up the owner approves before every visible change | working process |
| [D-228](#d-228) | 6 Dec 2026 | Decided | When the database checks the fallback number | [#681](https://github.com/singhdhruv525-source/Zella-AI/pull/681) (open) |
| [D-229](#d-229) | 6 Dec 2026 | Decided | Written TEN-10 exception for export purge records | the export file purge work (#700) |
| [D-230](#d-230) | 6 Dec 2026 | Decided | A customer erasure never stops a business export in progress | [#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692) (open) |
| [D-231](#d-231) | 6 Dec 2026 | Decided (widened by D-361) | Staff work only on items assigned to them personally | [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open) |
| [D-232](#d-232) | 6 Dec 2026 | Decided | Late details for an erased customer are thrown away | [#686](https://github.com/singhdhruv525-source/Zella-AI/pull/686) (open), [#690](https://github.com/singhdhruv525-source/Zella-AI/pull/690) (open), [#696](https://github.com/singhdhruv525-source/Zella-AI/pull/696) (open), [#698](https://github.com/singhdhruv525-source/Zella-AI/pull/698) (open) |
| [D-233](#d-233) | 6 Dec 2026 | Decided (applied unless the owner objects) | Port-out PIN: never kept readable; the owner hands it over | [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open) |
| [D-234](#d-234) | 6 Dec 2026 | Decided (applied unless the owner objects) | Number move consent counts only after the stop | [#273](https://github.com/singhdhruv525-source/Zella-AI/pull/273) (open), `sql/zella_business_number_moves.sql` (not applied) |
| [D-235](#d-235) | 6 Dec 2026 | Decided | Two customers sharing one phone each get their own callback | [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged) |
| [D-236](#d-236) | 6 Dec 2026 | Decided | An unknown caller's messages merge only when the same caller ID shows them | [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged) |
| [D-237](#d-237) | 6 Dec 2026 | Decided | A lead form matching an existing customer makes a new lead and a duplicate review | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-238](#d-238) | 6 Dec 2026 | Decided | One-time backfill marks old unlinked callbacks unverified, only with owner approval | [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged), `sql/zella_callback_customer_backfill.sql` (not applied) |
| [D-239](#d-239) | 6 Dec 2026 | Decided | A number staff typed into a callback counts as trusted | [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged) |
| [D-240](#d-240) | 6 Dec 2026 | Decided | No automatic contact for a matched lead-form lead until staff check | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-241](#d-241) | 6 Dec 2026 | Decided | Lead-form consent is kept as evidence and counts only after staff confirm | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-242](#d-242) | 6 Dec 2026 | Decided | Resolving an unknown reminder replans for the booking's current time | [#677](https://github.com/singhdhruv525-source/Zella-AI/pull/677) (merged) |
| [D-243](#d-243) | 6 Dec 2026 | Decided | Lead-form opt-in is recorded once a staff-or-above member confirms the match | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-244](#d-244) | 6 Dec 2026 | Decided (amended the same day) | After a lead-form match is confirmed, staff call; the AI calls only when the owner is the only member | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-245](#d-245) | 6 Dec 2026 | Decided (save refusal replaced by D-250) | Every text tells people how to stop | [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026) |
| [D-246](#d-246) | 6 Dec 2026 | Decided (not built yet) | A Zella Voice admin may resolve a lead-form review through support, with no opt-in and no callback | not built; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) refuses non-members |
| [D-247](#d-247) | 6 Dec 2026 | Decided | A customer merge never undoes an opt-out | [#728](https://github.com/singhdhruv525-source/Zella-AI/pull/728) (open) |
| [D-248](#d-248) | 6 Dec 2026 | Decided | Staff words for lead-form tasks, notifications and alerts (Version A) | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-249](#d-249) | 7 Dec 2026 | Decided | One vault secret key for phone-derived hashes | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied), [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026) |
| [D-250](#d-250) | 7 Dec 2026 | Decided | Only the exact standard stop line counts; it is added at send time if missing | [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026) |
| [D-251](#d-251) | 7 Dec 2026 | Decided (rule change proposed: `AI-22`, `BIL-8`) | Language follows the customer, not per-language templates or a business setting | [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026) (its template default-locale part); this log's pull request proposes the rule text |
| [D-252](#d-252) | 7 Dec 2026 | Decided (rule change proposed: `AI-22`) | Only voices that speak both English and Spanish are offered | not built; no business needs moving; the six one-language Cartesia voices leave the catalog in the D-253 follow-up |
| [D-253](#d-253) | 7 Dec 2026 | Decided (not built yet) | Retire the per-business language setting built before D-251 (two parts applied: a new migration and owner approval needed) | follow-up pull request, not started |
| [D-254](#d-254) | 7 Dec 2026 | Decided | A lead form is held when its typed details are blocked on every channel it would use, or anyone matching has do-not-contact | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-255](#d-255) | 7 Dec 2026 | Decided | The staff note when a form's callback is skipped because calls are blocked | [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied) |
| [D-256](#d-256) | 7 Dec 2026 | Decided (applied) | Deploy order A: #678, then #725, now; #235 and the emergency alert email rebuilt later on top of #678 and #725 (#235's guards before #733: `zella_ai_voice` `923639e6`, `zella_create_callback` `f9221c13` or `d64861c5`; production's are now `cf2dacc9` and `da0bf254`) | #678 and #725 applied to production 7 Dec 2026; follow-up PRs for `sql/zella_tool_policy_shared.sql` (#235: #733) and `sql/zella_emergency_alert_email.sql` (#734), both merged 8 Dec 2026, not applied; neither can be deployed until the AI evaluation set exists (`AI-15`) |
| [D-257](#d-257) | 7 Dec 2026 | Decided (applied: backfill skipped) | Skip #725's one-time callback backfill while production has 0 callbacks | production had 0 callbacks at deploy; `sql/zella_callback_customer_backfill.sql` not run |
| [D-258](#d-258) | 7 Dec 2026 | Decided | Rebuild the merged, unapplied files that refuse after #678, #725 and #727, so they apply on top of them | the five rebuild pull requests, all merged 8 Dec 2026 (not applied): #730 `sql/zella_live_switches.sql`, #731 contact window, #732 texting sender, #733 tool policy, #734 emergency alert email; with #735 to #737 for the same cause |
| [D-259](#d-259) | 8 Dec 2026 | Decided (not built yet; mock-up first, D-227) | A merged-away customer is read only on the profile screen, with a note and an Open link to the kept customer | mock-up made 8 Dec 2026, waiting for the owner's approval; then its own pull request |
| [D-260](#d-260) | 8 Dec 2026 | Decided | The card details rule tells the caller in the language of the call, not in a fixed English sentence | `sql/zella_no_card_details.sql` changed in place (built, not applied); pull request #288 (`claude/pending-migration-conflicts`; CodeAnt on #288) |
| [D-261](#d-261) | 8 Dec 2026 | Decided | Merges made before #728 get the same opt-out carry, through a one-time backfill applied only with the owner's approval | [#728](https://github.com/singhdhruv525-source/Zella-AI/pull/728) (open), `sql/zella_merge_opt_out_backfill.sql` (built, not applied) |
| [D-262](#d-262) | 8 Dec 2026 | Decided (not started; after the open pull requests close) | Screen work: the admin dashboard settings reviewed first, then the whole build team reviews and redesigns the CRM and dashboard screens | screen work in HANDOFF's build list, mock-ups first (D-227) |
| [D-263](#d-263) | 8 Dec 2026 | Decided (not built; grace mapping to confirm) | The owner's answers on the admin dashboard settings review: two-owner deletion switch, two-person legal publishing, prices only through the owner's price list, two menus stay, grace only on request, sender identity | admin settings rebuild, after the mock-ups are approved (D-262) |
| [D-264](#d-264) | 8 Dec 2026 | Decided | Exports holding an erased customer are deleted first, on the purge worker's next run; export download links work for 24 hours (the emailed link: D-368) | [#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692) (open, ends the export), [#700](https://github.com/singhdhruv525-source/Zella-AI/pull/700) (open, the deletion) |
| [D-265](#d-265) | 8 Dec 2026 | Decided (done: the files still pending got the lock in #875, 20 Dec 2026; the rest are applied) | Start building the lock sweep now, before the open pull requests close | #742 (closed 20 Dec 2026), #875 |
| [D-266](#d-266) | 8 Dec 2026 | Decided (done: a plan only, nothing touched production) | One dedicated deploy agent plans the deploy of every pending file | the deploy plan of 8 Dec 2026 (cards P17, 0, 01 to 13, D1 to D6); not in the repository yet |
| [D-267](#d-267) | 8 Dec 2026 | Decided (built on an open pull request, not live) | Google reviews: only the 200 most recently updated are imported at first connection | [#270](https://github.com/singhdhruv525-source/Zella-AI/pull/270) (open) |
| [D-270](#d-270) | 9 Dec 2026 | Decided | Any new link on a staff member's assigned work counts as giving access to private details | [#255](https://github.com/singhdhruv525-source/Zella-AI/pull/255) (open) |
| [D-272](#d-272) | 9 Dec 2026 | Decided | A number move to a business paused or canceled after approval is canceled when completed; the number stays and an admin is alerted | [#607](https://github.com/singhdhruv525-source/Zella-AI/pull/607) (open), `sql/zella_number_move_closed_destination.sql` |
| [D-273](#d-273) | 9 Dec 2026 | Decided | A Zella Voice number can never be another business's fallback number, whatever that business's state; "Keep my account" never fails over an old clash | [#681](https://github.com/singhdhruv525-source/Zella-AI/pull/681) (open), `sql/zella_fallback_number_required.sql` |
| [D-277](#d-277) | 9 Dec 2026 | Decided | Plan limits v1 against price list v11: keep v11, except no limit on minute packs on Nova and Apex, and the business owner raises their own spend cap with no maximum (supersedes D-106 for the spend cap) | [#758](https://github.com/singhdhruv525-source/Zella-AI/pull/758) (open), `sql/zella_pricing_v12.sql`, `sql/zella_spend_cap_owner.sql` (built, not applied) |
| [D-275](#d-275) | 9 Dec 2026 | Decided | One file per change for the deploy order, the deploy steps, pending schema status rows and new memory entries, so open pull requests stop conflicting | [#753](https://github.com/singhdhruv525-source/Zella-AI/pull/753) (open) |
| [D-276](#d-276) | 9 Dec 2026 | Decided (built in stacked pull requests #757 to #772, not applied; switch off) | Every business gets its own saved Vapi assistant, created when it is ready to go live, used for its incoming and outgoing calls on its own number, updated automatically on publish, removed when the business is closed | `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md` [#757](https://github.com/singhdhruv525-source/Zella-AI/pull/757) (open) |
| [D-278](#d-278) | 10 Dec 2026 | Decided | Nova gets the web CRM as well as the app; only Core is app only (reconfirmed 15 Dec 2026; the gate built, not applied: D-307) | ARCHITECTURE REQ-MOB-01a |
| [D-279](#d-279) | 12 Dec 2026 | Decided | The 16 ready held database files go in with the shared schema lock (added in #776 itself, #742's lines) | `claude/held-db-fixes` |
| [D-280](#d-280) | 12 Dec 2026 | Decided | Stripe practice (sandbox) runs on production, with a test business only; no staging project | `docs/PAYMENTS_ARCHITECTURE.md` §14, §16.7 |
| [D-286](#d-286) | 13 Dec 2026 | Decided (built, not applied; waiting for the owner's approval to apply and deploy) | One shared definition of an answered call: a person took it (transfer put through) or the AI handled it (the caller spoke, longer than the missed-call line, a normal provider end reason); the caller-spoke fact is recorded; every place that says answered, missed or handled uses it | `sql/zella_call_answered.sql`, `sql/zella_call_answered_readers.sql`, `docs/superpowers/specs/2026-12-13-answered-call-definition.md`, [#805](https://github.com/singhdhruv525-source/Zella-AI/pull/805) |
| [D-290](#d-290) | 13 Dec 2026 | Decided (built, switched off, not applied) | Only the business owner changes the plan, in the web CRM or by phone after a code check; upgrades start when paid (the provider's prorated amount, no setup fee difference); downgrades from the period end, cancellable; a plan version is written only when it takes effect | `claude/owner-plan-change`: `sql/zella_plan_change_on_effect.sql`, `sql/zella_owner_plan_change.sql`; `docs/PAYMENTS_ARCHITECTURE.md` §6.6b; `docs/ARCHITECTURE.md` §17.1b |
| [D-292](#d-292) | 14 Dec 2026 | Decided (built, not applied; waiting for the owner's approval to apply and deploy) | The admin dashboard never shows a customer's phone number, not even its last 4 digits; support still searches by them | owner |
| [D-293](#d-293) | 14 Dec 2026 | Decided (being built: #820 to #822 and this one) | Outside services are run from the admin dashboard: numbers picked, approved by the other owner in a popup, bought and assigned there; each business has its own Telnyx messaging profile; the Telnyx daily spend cap follows the plans; texting registration built alongside; Cartesia per business voice and usage | `sql/zella_number_order_assign.sql`, `sql/zella_messaging_profiles.sql`, `web/src/wizard/NumberOrderPanel.jsx`, `web/src/admin/ApprovalPopup.jsx` |
| [D-305](#d-305) | 15 Dec 2026 | Decided (built, not applied or deployed) | A second main number for a business that has one is approved and bought only as a replacement, with a reason | `sql/zella_number_orders_per_business.sql`, PR #832 |
| [D-307](#d-307) | 15 Dec 2026 | Decided (built, not applied; needs the owner's approval) | The web CRM gate: the server decides by plan (`zella_web_crm`), the web client refuses Core with `WEB_CRM_NOT_IN_PLAN`, not yet enforced on the server; no saved plan keeps the web CRM | ARCHITECTURE REQ-MOB-01a, `sql/zella_web_crm_gate.sql` |
| [D-308](#d-308) | 15 Dec 2026 | Decided (built, not applied) | Create Business, the team step: one database rule for every writer of a team member (a name, a role, a US phone, an email), named refusals, and a save that switches off only members the screen loaded | `sql/zella_team_save_rules.sql` (PR #840) |
| [D-309](#d-309) | 15 Dec 2026 | Decided (built, not applied) | A call whose end-of-call report was lost gets its cost when it is reconciled from Vapi's call record, by the same rules as the live report | `sql/zella_call_costs.sql` (PR #824) |
| [D-310](#d-310) | 14 Dec 2026 | Decided (built, not applied or deployed) | Each call's cost as Vapi reports it is kept under the call's own business, so each business's voice use and cost is counted on its own through one account | `sql/zella_call_costs.sql`, voice-rules (PR #824) |
| [D-312](#d-312) | 16 Dec 2026 | Decided (4: in #823; 1 to 3: not built, a follow-up pull request) | Messaging profiles, what comes next: a number goes on its business's profile when it is assigned and when it moves, each number's profile is kept and read back from Telnyx, and PRODUCT.md describes the Texting card now | #823 (point 4); a follow-up pull request (points 1 to 3) |
| [D-313](#d-313) | 15 Dec 2026 | Decided (built, not applied) | Two way AI texting is in the price list v12 itself: Core and Nova add it for $19 a month (at most one), Apex includes it, Custom decides it per business; its texts count against the plan's text allowance | [#758](https://github.com/singhdhruv525-source/Zella-AI/pull/758) (open), `sql/zella_pricing_v12.sql` |
| [D-314](#d-314) | 16 Dec 2026 | Decided (built, not applied) | Two way AI texting, how the AI answers: any time, a new number saved as a lead, keyword replies held while the AI answers, and an undo that keeps every text | `sql/zella_ai_texting.sql`, PR #851 |
| [D-315](#d-315) | 16 Dec 2026 | Decided (1 and 2: built in #758, not applied; 3 and 4: recorded) | Spending caps and auto reload: a business paused for a failed payment still changes its cap and stays paused; a lower cap lowers auto reload; #758 and #851 go live together; after a move down to Core the web CRM closes at the next page load | [#758](https://github.com/singhdhruv525-source/Zella-AI/pull/758), [#851](https://github.com/singhdhruv525-source/Zella-AI/pull/851), [#774](https://github.com/singhdhruv525-source/Zella-AI/pull/774) |
| [D-316](#d-316) | 20 Dec 2026 | Decided (server block: not built, comes with the app's first pull request) | The web CRM is blocked for Core on the server when the Zella Voice app ships; until then, once the gate is applied, the server decides and the web client refuses | ARCHITECTURE REQ-MOB-01a, D-307, PR #774 |
| [D-317](#d-317) | 20 Dec 2026 | Decided (built on a branch, not merged) | An empty or not set value shows one small en dash instead of words such as "Not set" or "Not available"; a value that failed to load still says so in words | `claude/empty-value-dash` (`web/src/lib/format.js` EMPTY, `admin/adminOps.jsx` EmptyValue, `check-dashes.mjs`) |
| [D-318](#d-318) | 20 Dec 2026 | Decided (part 1 built, not applied) | Custom has no public price and no minimum: Enterprise is "contact Zella Voice", an admin agrees any Custom price, and a business already on Custom renews at its own agreed amount, monthly or yearly as agreed | `sql/zella_renewal_checkout.sql` (part 1), `sql/zella_custom_no_minimum.sql`; the CRM checkout screen with the CRM rebuild |
| [D-319](#d-319) | 20 Dec 2026 | Decided (mock-up only, not built) | Self sign-up runs on the website and in the app together, with the same steps; changes PRODUCT §8.10, which said the app only | the self sign-up mock-up (`claude/self-signup-mockup`) |
| [D-320](#d-320) | 20 Dec 2026 | Decided (mock-up only, not built) | Every self sign-up waits for a Zella Voice owner's approval on the admin dashboard; no number is bought and nothing goes live until it is approved; replaces the first number bought at once after payment and the ID check (REQ-LC-03, REQ-LC-10) | the self sign-up mock-up |
| [D-321](#d-321) | 20 Dec 2026 | Decided (mock-up only, not built) | The photo ID check comes right after payment, on the setup checklist screen, before the owner's approval | the self sign-up mock-up |
| [D-322](#d-322) | 20 Dec 2026 | Decided (mock-up only, not built; updated by D-332: forwarding at sign-up, moving the number later) | "Transfer my current number" is offered at launch; the team does each transfer by hand, and the request shows as under review | the self sign-up mock-up |
| [D-323](#d-323) | 20 Dec 2026 | Decided (order updated by D-324; mock-up only, not built) | Self sign-up: no call costs money before payment (review, payment, then the checklist: photo ID, one test call of up to 2 minutes, the Zella Voice review); features a plan lacks show with a plan label, never hidden; declining a paid sign-up refunds everything, setup fee included, and sends the reason | the self sign-up mock-up |
| [D-324](#d-324) | 20 Dec 2026 | Decided (mock-up only, not built) | The sign-up order, the same on the app and the website: welcome (see how it works), account (Apple, Google or an emailed code, no password), a consent screen about calls, business, a quick AI receptionist, plan, review, payment, then the checklist (ID, phone setup, one test call, the review); messaging, integrations and common questions become "Finish setting up" cards after go live; updates D-323 | the self sign-up mock-up |
| [D-325](#d-325) | 20 Dec 2026 | Decided | Design sources: the web app's screens come from the owner's shadcn UI Kit; the Zella Voice app's screens are designed from UXKIN references, with the owner's Stitch file as their own reference | every screen from now on |
| [D-326](#d-326) | 20 Dec 2026 | Decided (updated by D-330 for upgrades; built, not applied) | Another plan or interval in the renewal checkout starts at the renewal date, paid at the new plan's price for the next period, no proration, nothing charged twice; while stopped it starts at once, a downgrade included | `sql/zella_renewal_checkout.sql` |
| [D-327](#d-327) | 20 Dec 2026 | Decided (built, not applied) | The renewal stop treats a paid renewal checkout that covers now as paid, so a late Stripe event never stops a business that paid | `sql/zella_payment_stop_renewal.sql` |
| [D-328](#d-328) | 20 Dec 2026 | Decided | The Zella Voice app keeps the Zella Voice colours, tokens and Geist with a modern interface; answers D-58 | the app's screens |
| [D-329](#d-329) | 20 Dec 2026 | Decided (built, not applied) | Automatic payment is on by default for every business; turning it off or back on happens only through a consent pop up the owner agrees to, recorded with who, when, the words and the direction | `sql/zella_autopay_consent.sql`, billing-api |
| [D-330](#d-330) | 20 Dec 2026 | Decided (credit changed by D-350; built, not applied) | An upgrade in the renewal checkout starts at once with a new period (the due date moves), the unused time of the old plan credited against the new price | `sql/zella_renewal_checkout.sql` |
| [D-331](#d-331) | 21 Dec 2026 | Decided (built, not applied) | With automatic payment off, an add-on that keeps running is paid in the renewal with the plan, switched on by default; switched off, it stops at the end of the period already paid for | `sql/zella_renewal_checkout.sql`, the Renew plan page |
| [D-332](#d-332) | 21 Dec 2026 | Decided (architecture written, not built) | Self sign-up on the web: the complete architecture (ARCHITECTURE §10.21) and the owner's four answers: the review "usually takes 5 to 10 minutes" with an instant alert to the owners; the test call is recommended, not required; unpaid drafts get reminders on day 1 and day 3 and are removed after 30 days; at sign-up the existing number is kept by forwarding and moved in later (updates D-322) | ARCHITECTURE §10.21, REQ-LC-03, REQ-LC-10, `BIZ-9` |
| [D-333](#d-333) | 21 Dec 2026 | Decided (mock-ups approved; database part built, not applied) | Self sign-up mock-ups approved after rounds 2 to 4 (Teach Ava step, the existing voice carousel, Stripe's Payment Element with Apple Pay and Google Pay and a brand-only card picture, one split sign-in design for everyone, smooth steps and warm wording, the industry as a dropdown); an email that already has an account is told so at once (the owner's explicit choice, knowing it shows which emails are customers) and then gets "Add another business" (staff of another business too, roles separate); duplicates of name, website, phone, address or email domain are flagged for the reviewer, never blocked or shown; many sign-ups at once must work (no global lock, constraints, load test) | ARCHITECTURE §10.21, `sql/zella_self_signup.sql`, `BIZ-8`, `BIZ-14`, `SEC-12`, `PRV-6` |
| [D-334](#d-334) | 21 Dec 2026 | Decided (recorded, not built) | Self sign-up: review within 10 minutes at any hour; owners set up two-step sign-in (an authenticator code) before using a live business; the call-handling consent and legal texts approved with counsel (owner's statement); the sign-in code email wording |
| [D-335](#d-335) | 21 Dec 2026 | Decided (built, not applied) | Cartesia voices only, never ElevenLabs; Katie is the default voice; voice cards get preview lines and Write your own | `sql/zella_cartesia_only_voices.sql`, `voice-sample` |
| [D-336](#d-336) | 21 Dec 2026 | Decided (designed, not built) | On approval, one provisioning job connects everything on its own: Stripe, Telnyx, Vapi, n8n, Resend, then the go-live checks; each step behind its live switch |
| [D-337](#d-337) | 21 Dec 2026 | Decided (mock-ups updated, not built) | Self sign-up: two-step sign-in is optional for owners (replaces D-334's "required"); a Zella Voice admin chooses the AI model for each business when approving its sign-up |
| [D-338](#d-338) | 21 Dec 2026 | Decided (owner, 21 Dec 2026; built, not applied) | Self sign-up approval: a Zella Voice owner decides each sign-up with a fresh authenticator code; reasons are picked from a list, never typed; while changes are asked only the steps named reopen; a decline refunds everything and cancels the subscription | `sql/zella_signup_approval.sql`, `web/src/admin/signups/` |
| [D-339](#d-339) | 21 Dec 2026 | Decided (built, not applied) | Self sign-up: after payment the owner can still edit the business, Teach Ava, the receptionist and the consents until approval; the plan stays locked; the owner calls Ava for the test call | `sql/zella_self_signup.sql`, `sql/zella_signup_checklist.sql`, `web/src/signup/` |
| [D-340](#d-340) | 21 Dec 2026 | Decided (built, not applied) | Self sign-up redesign: a quick Teach Ava before payment (the seven cards move to the checklist); a card hold captured only at approval instead of charge and refund, released on decline or after 6 days without a decision (the owner told, can pay again); clean sign-ups approved automatically | ARCHITECTURE §10.21.15, PAYMENTS_ARCHITECTURE §16.5 and §16.8, PRODUCT §8.10; replaces D-323's refund on decline; built in `sql/zella_signup_hold.sql`, tests `tests/signup_hold/run.sh` |
| [D-341](#d-341) | 21 Dec 2026 | Decided (mock-ups approved; built, not applied) | The Zella Voice Help chat: a message icon on every sign-up step; the Zella Voice assistant (AI, always labeled) answers anything about Zella Voice from a public help library; it never advertises a person; the team is offered only when asked and called at once when critical; "Usually 5 to 10 minutes" | ARCHITECTURE §10.22, PRODUCT §8.11; `sql/zella_support_chat.sql`, `support-assistant`, tests `tests/support_chat/run.sh` |
| [D-342](#d-342) | 21 Dec 2026 | Decided (mock-ups approved; built, not applied) | Opening a chat in Support shows everything about that business beside it, each section behind its own permission, no customer data | ARCHITECTURE §10.22.6; `zella_admin_support_chat_context` |
| [D-343](#d-343) | 21 Dec 2026 | Decided (built, not applied) | The Zella Voice assistant knows how all of Zella Voice works, from a public help library by topic with a source note each; only the articles that fit a question go to the model | ARCHITECTURE §10.22.7; `docs/help/`, `help_articles` |
| [D-344](#d-344) | 21 Dec 2026 | Decided (built, not applied) | The assistant never shares or confirms anything about another business, even asked by name or with a claimed authority; its only private input is the person's own sign-up; messages can't change its rules | ARCHITECTURE §10.22.7; `support-assistant`, `zella_support_assistant_claim` |
| [D-345](#d-345) | 21 Dec 2026 | Decided (built, not applied) | Abusive messages get a polite, firm answer and are flagged; 3 in a chat pause the assistant and mark the chat "Abusive language" for the team; a threat of harm is always urgent | ARCHITECTURE §10.22.3; `zella_support_chat_abuse`, `zella_support_chat_abuse_handle` |
| [D-346](#d-346) | 21 Dec 2026 | Decided (built, not applied: the database, the Test mode and the Help assistant page) | The admin dashboard controls the assistant's knowledge (articles: drafts, publish by a Zella Voice owner, versions, restore) and behavior (greeting, chips, wait text, critical toggles, limits, model from the platform list); the protected rules are not settings | ARCHITECTURE §10.22.12; `help_articles`, `zella_admin_help_*`, `zella_admin_assistant_settings*`; mock-ups `web/src/dev/KitHelpAssistant.jsx` |
| [D-347](#d-347) | 21 Dec 2026 | Decided (built, not applied) | The help chat hides only real card numbers: a run that passes the Luhn check, including a card glued to more digits; order numbers that fail the check stay visible | ARCHITECTURE §10.22.3; `zella_support_mask_cards`, `support-assistant/logic.ts` |
| [D-348](#d-348) | 21 Dec 2026 | Decided (built, not applied; the defaults below can change; layout amended the same day) | Every business that starts signing up shows under Businesses, Signups (a sub item of Businesses; one list with status tabs; a signup opens with the business page's look; a signup is in All businesses only once approved, with Came from); owners and support staff may continue any draft through the business's own step functions; the business confirms each step the team filled in before Submit; unpaid drafts get reminders after 1 and 3 days and are removed 30 days after the last change, which any change restarts; deleting needs a reason and releases a hold first | ARCHITECTURE §10.21.16; `sql/zella_signup_drafts.sql` |
| [D-349](#d-349) | 21 Dec 2026 | Decided (built, not applied) | The Help assistant is its own admin sidebar item right below Support, with Live chat (moved from Support), Knowledge, Behavior and Test; Support is tickets only; old Support chat links redirect | ARCHITECTURE §10.22.8, §10.22.12; `navigation/adminSections.js`, `helpAssistantNav.js` |
| [D-350](#d-350) | 21 Dec 2026 | Decided (built, not applied) | An upgrade renewing early is priced at Stripe's exact total (its invoice preview, unused time by the second), shown before the owner agrees and charged to the cent; a few cents from the seconds between the quote and the switch are absorbed by Zella Voice | PAYMENTS_ARCHITECTURE §16.8; `sql/zella_renewal_checkout.sql`, `billing-api` `renewal_quote` |
| [D-351](#d-351) | 22 Dec 2026 | Decided (built, not applied) | Setting up after approval runs Create Business's own saves with the signup's answers; the owner's answers: the day by day hours picker, the signup's approval buys the first number, the applicant is the owner at once, automations on from the start | ARCHITECTURE §10.21.6; `sql/zella_signup_provision.sql` |
| [D-352](#d-352) | 22 Dec 2026 | Decided (menu built 22 Dec 2026; merged pages still open from links, not tabs) | Every business's CRM menu has six groups: Home; Customers; Schedule; the industry's own work, named for it; the receptionist's own name and growth ("Siva and growth" until the business names it, D-365); Business | ARCHITECTURE §18.4a.2 |
| [D-353](#d-353) | 22 Dec 2026 | Decided (menu built 22 Dec 2026; what is inside Calls changed by D-367) | Calls and texts stay separate: Calls (calls, missed calls, callbacks, with voicemails and transcripts as tabs) and Messages (texts and emails) are two items in Customers; Needs attention stays a combined view on Home | ARCHITECTURE §18.4a.2 |
| [D-354](#d-354) | 22 Dec 2026 | Decided (docs only, not built) | New CRM pages come from the shadcn UI Kit templates: Orders (E-commerce template) for e-commerce, Classes (Academy template) for education, childcare and fitness, a Jobs board (Kanban app) for the trades; quotes and estimates have no kit template and are not planned now | ARCHITECTURE §18.4a.4, §18.4a.5 |
| [D-355](#d-355) | 22 Dec 2026 | Decided (design only, not built) | No show deposits are optional: off by default, each salon, spa or clinic can switch them on and set the amount; paid through the existing Stripe path | ARCHITECTURE §18.4a.5 |
| [D-356](#d-356) | 22 Dec 2026 | Decided (built, not applied) | An automatic approval is shown as "Zella Voice automatic approval", never as the owner who switched it on; the audit keeps that owner accountable (`user_id` unchanged, `enabled_by` in the detail); the signup's first number is searched for and ordered by a worker (area code, then the same city and state, then the same state), and a signup with no number found waits with an alert and a Pick a number action | ARCHITECTURE §10.21.6; `sql/zella_signup_provision.sql`, `signup-number-worker` |
| [D-357](#d-357) | 22 Dec 2026 | Decided (built, not deployed) | The CRM base design is approved, with the UI Kit's Customize panel: each person picks the CRM's theme color, chart colors, font, scale, corners and layout for themselves only; the default stays Zella Voice's own look | DESIGN_SYSTEM §12; ARCHITECTURE §18.4b; `web/src/crmLook.js` |
| [D-358](#d-358) | 22 Dec 2026 | Decided (built, not deployed) | The theme palettes are exactly the kit's; the nine lighter colors (orange, amber, yellow, lime, green, emerald, teal, cyan, sky) get dark button text | DESIGN_SYSTEM §12; `web/tests/crmThemes.test.mjs` |
| [D-359](#d-359) | 22 Dec 2026 | Decided (built, not deployed) | Today becomes Home, in the approved layout; the AI model is never shown there | PRODUCT §8.1; ARCHITECTURE §18.4b |
| [D-360](#d-360) | 22 Dec 2026 | Decided (built, not deployed) | Phones keep a bottom bar as well as the menu: Home, Calls, Messages, Calendar for every industry; Home's count is only what is urgent (a caller asking for a person, a late callback) | PRODUCT §8.9; `web/src/navigation/phoneTabs.js` |
| [D-361](#d-361) | 23 Dec 2026 | Decided | Staff may finish work nobody is assigned to | [#255](https://github.com/singhdhruv525-source/Zella-AI/pull/255) (open) |
| [D-363](#d-363) | 23 Dec 2026 | Decided (built, not applied) | A business sees "Zella Voice" on what our people did, never a name, email or id | `sql/zella_support_identity_hidden.sql` |
| [D-364](#d-364) | 23 Dec 2026 | Decided (built, not applied) | Deleting a business deletes its account emails that aren't about money; billing notices stop the deletion | [#958](https://github.com/singhdhruv525-source/Zella-AI/pull/958) (open) |
| [D-366](#d-366) | 23 Dec 2026 | Decided (built, not applied) | The admin chooses each industry's CRM dashboard and parts on a CRM tab of the industry's page | ARCHITECTURE §18.4a.7, REQ-ADM-17; `sql/zella_industry_crm_dashboard.sql` |
| [D-365](#d-365) | 23 Dec 2026 | Decided (built, not applied or deployed) | The AI receptionist's starting name is Siva, replacing Ava; a business's own name for it always comes first | ARCHITECTURE §18.4b; `web/src/receptionistName.js`, `sql/zella_receptionist_name.sql` |
| [D-367](#d-367) | 23 Dec 2026 | Decided (built, not deployed) | Calls is one screen: To do, All calls, Missed, Voicemail (once there are any) and Spam on top, the list left, the open call right, no second sidebar; before a page is designed, what should be there is listed first | ARCHITECTURE §18.4b; replaces D-353's tabs for Calls |
| [D-368](#d-368) | 23 Dec 2026 | Decided (confirmed by the owner in the pull request session, 25 Dec 2026; built, not merged) | An emailed export link works for 24 hours after it is sent, and stops at once when a customer in the export is erased | [#269](https://github.com/singhdhruv525-source/Zella-AI/pull/269) (open, the link), [#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692) (open, ends the export) |
| [D-369](#d-369) | 23 Dec 2026 | Decided (built, not applied) | With AI texting Siva answers texts by itself and a person can take over; after that, or without AI texting, it only suggests replies a person sends; suggestions are for every business | ARCHITECTURE §14.3; `sql/zella_message_suggestions.sql` |
| [D-370](#d-370) | 24 Dec 2026 | Decided (built, not deployed) | Tasks is a day board (next up, the day, columns by day), one page for every industry, and does not reuse the Calls and Messages layout | ARCHITECTURE §18.4b; `sql/zella_task_board.sql` |
| [D-371](#d-371) | 24 Dec 2026 | Decided (built, not deployed) | Clients and Leads are one page with their own look (groups, people as cards, leads along steps), and one person is a full page instead of a pop up | ARCHITECTURE §18.4b; `sql/zella_clients.sql` |
| [D-372](#d-372) | 24 Dec 2026 | Decided | The CRM uses short, professional, standard words everywhere: no chatty labels, small talk or praise | `docs/WRITING.md` |
| [D-373](#d-373) | 24 Dec 2026 | Decided (built, not deployed) | A new text written at night waits until 9 AM; answers go at once | ARCHITECTURE §9.6 and §18.4b; `sql/zella_crm_messages.sql` |
| [D-374](#d-374) | 24 Dec 2026 | Decided (built, not deployed) | Typed texts and emails, and the AI's own texts, get their own sender | ARCHITECTURE §18.4b; `sql/zella_typed_sends.sql` |
| [D-375](#d-375) | 24 Dec 2026 | Decided (built, not deployed) | The Customers page uses each industry's own words, and shows regulars, birthdays and the months only where they mean something | ARCHITECTURE §18.4b; `web/src/clients/clientModel.js` |
| [D-376](#d-376) | 24 Dec 2026 | Decided (built, not deployed) | The Calendar is one page for every industry: the week with how full each day is, then the day by person or by table, week, month and list | ARCHITECTURE §18.4b; `sql/zella_calendar_page.sql` |
| [D-377](#d-377) | 24 Dec 2026 | Decided (built, not deployed) | An open task stays closable after its customer is erased; finishing any task needs the two step code | ARCHITECTURE §18.4b; `sql/zella_task_board.sql` |
| [D-378](#d-378) | 24 Dec 2026 | Decided (built, not deployed) | A Call, Text, Email or Message button that can't be used is greyed out and says why in a small popup above it; it never just disappears | `web/src/crm/ContactLink.jsx`; ARCHITECTURE §18.4b |
| [D-379](#d-379) | 24 Dec 2026 | Decided (design approved 25 Dec 2026; built, not applied or deployed) | One Billing page replaces Money, with two tabs: plan and usage, and customer payments | REQ-BIL-05; ARCHITECTURE §18.4b; `sql/zella_billing_page.sql` |
| [D-380](#d-380) | 24 Dec 2026 | Decided (built, not deployed) | The Siva page is built like the other CRM pages: overview, call rules, knowledge base, versions | UX-3, AI-4 |
| [D-382](#d-382) | 24 Dec 2026 | Decided (built, not deployed) | A business never sees the name of the company behind a voice; the admin dashboard does | PRV-8 |
| [D-383](#d-383) | 24 Dec 2026 | Decided (built, not deployed) | The Staff page is the UI Kit's Users list, and one person is the kit's Profile page | REQ-CRM-23 |
| [D-384](#d-384) | 24 Dec 2026 | Decided (built, not applied) | An opt out holds for every record in the business with the same number or address, in sending too | `sql/zella_shared_opt_outs.sql`; ARCHITECTURE §18.4b |
| [D-385](#d-385) | 24 Dec 2026 | Decided (built, not deployed) | Settings has eight tabs across the top, no second sidebar, with what a setting does beside it | `web/src/settings/crm/`; ARCHITECTURE §18.4b |
| [D-386](#d-386) | 25 Dec 2026 | Decided (built, not deployed) | The page behind the cards is white, not cream | `web/src/styles/tokens.css` `--zella-bg`; DESIGN_SYSTEM colours |
| [D-387](#d-387) | 25 Dec 2026 | Decided (built, not applied or deployed) | The Integrations tab is complete: figures, a small card with the service's own logo for each connection, a side panel, Add integration, recent activity, Using another CRM, Request an integration; the admin sees the CRMs businesses use and their requests | `web/src/settings/crm/`; ARCHITECTURE §18.4b; `sql/zella_integrations_page.sql` |

## Each decision

### D-1

**Lead calls are made by the AI.** Lead calls are made by the AI receptionist. If the person asks for a human, the call is transferred to the owner or the people the business chooses. _(9 Nov 2026; Decided; rules: AI-14, AI-20; main (merged), ARCHITECTURE §13.3)_

### D-2

**Lead call timing and attempts.** The first lead call goes about 1 minute after an eligible lead arrives (or at the next opening). Attempts per sequence come from the plan (2 until plans exist), about 2 to 3 hours apart, with one contextual message after each unsuccessful attempt. Then the lead is Unreachable with a staff task; it is never deleted and can be reopened. _(9 Nov 2026; Decided; rules: COM-4, COM-14; main (merged), ARCHITECTURE §13.3 to §13.7)_

### D-3

**Contact hours.** Calls in business hours (08:00 to 21:00 for businesses open all day); replies and messages the customer caused go at once; follow-ups after a call in the calling window; reminders 07:00 to 21:00, moved earlier; other service messages and marketing 09:00 to 19:00. Changed 2 Dec 2026 (AA20, AA21, AA25): every window runs on the business's (or location's) clock, with a 07:00 to 21:00 night check in the recipient's zone when known. _(9 Nov 2026; Decided; rules: COM-3, DB-10; main (merged), ARCHITECTURE §9.3, §23.1e)_

### D-4

**Consent evidence for AI calls and texts to leads.** Which consent evidence each lead source must provide for AI voice calls and automated texts under US rules. Waiting on the owner and counsel. _(9 Nov 2026; Open; rules: COM-1, COM-14; open question (ARCHITECTURE §23.2))_

### D-5

**Public website and sales pipeline.** Where the Zella Voice public website is hosted and the scope of the Zella Voice sales pipeline. The Growth page is later (16 Nov 2026). _(9 Nov 2026; Open; open question (ARCHITECTURE §23.2))_

### D-6

**Who creates businesses.** Was: businesses are created by the Zella Voice team; self sign-up is a later phase. Replaced on 4 Dec 2026: a business is created by the team or signs itself up (see D-62 and ARCHITECTURE §10.3). No demo data is ever loaded into production. _(9 Nov 2026; Superseded; rules: BIZ-9; main (merged), ARCHITECTURE §10.3)_ Owner's words: "we will create from admin panels and then we will send the link to them" (4 Dec 2026).

### D-7

**Phone numbers at registration.** At registration a business chooses a new Zella Voice number (Telnyx) or forwarding its existing number. Every business and location has its own dedicated number, used for outgoing calls and texts. _(9 Nov 2026; Decided; rules: COM-11; main (merged), ARCHITECTURE §10.10)_

### D-8

**Calendar providers at launch.** Which calendar providers launch first. Apple Calendar is decided: not at launch. _(9 Nov 2026; Open; open question (ARCHITECTURE §23.2))_

### D-9

**No plans or prices yet.** Was: no plans, prices or minute allowances yet. Superseded by D-41. AI usage and cost are still tracked per business. _(9 Nov 2026; Superseded; rules: BIL-9; main (merged), ARCHITECTURE §17)_

### D-10

**Voicemail on lead calls.** Leave a short, professional voicemail where permitted, with no sensitive details, then one contextual message. _(9 Nov 2026; Decided; rules: COM-14; main (merged), ARCHITECTURE §13.7)_

### D-11

**Callback after a provider-failed inbound call.** Not decided separately: missed-call rules apply only when the caller's number is known (REQ-MC-12). _(9 Nov 2026; Decided; rules: COM-13; main (merged), ARCHITECTURE §12)_

### D-12

**Missed-call text and callbacks.** An immediate missed-call text (consent permitting); an AI callback 2 to 5 minutes later after verification; attempts from the plan (2 until plans exist), 2 to 3 hours apart, with a contextual text between them. Withheld numbers become a staff task; medium-risk spam goes to a review queue with no callback. _(9 Nov 2026; Decided; rules: COM-13; main (merged), ARCHITECTURE §12)_

### D-13

**Retention periods (with D-27).** Recording stays off until legal review. Recordings 90 days (owner, 18 Nov 2026; was 30 days; 30 days again from 13 Dec 2026, D-291), transcripts 90 days, message bodies 2 years, audit and security logs 7 years, a cancelled business's data 30 days after cancellation; legal review before launch. The owner confirmed the 30-day deletion of a cancelled business's data again on 5 Dec 2026 (with D-139). _(9 Nov 2026; Decided; rules: PRV-4; main (merged), ARCHITECTURE §20, §23.1c)_

### D-14

**United States only at launch.** United States only at launch; the platform stays ready for more countries; India is not enabled until reviewed. _(9 Nov 2026; Decided; rules: BIZ-8; main (merged), ARCHITECTURE header, §20)_ Owner's words: "we are launching this app in us" (4 Dec 2026).

### D-15

**Check-in.** Staff-managed check-in first; customer self check-in is designed for later. _(9 Nov 2026; Decided; main (merged), ARCHITECTURE §15.2)_

### D-16

**Review requests: service or marketing.** Whether a review request counts as a service or a marketing message. Waiting on counsel. _(9 Nov 2026; Open; rules: COM-2, COM-5; open question (ARCHITECTURE §23.2))_

### D-17

**What counts as "contacted".** Which conversation outcomes count as contact for a lead. _(9 Nov 2026; Open; rules: COM-14; open question (ARCHITECTURE §23.2))_

### D-18

**Caller verification for booking changes by phone.** Every booking has a 6 character confirmation code. Cancelling or moving a booking by phone needs the code; hearing appointment details needs the name on the booking and its date from the number it was made with. Without them the receptionist offers a message. _(18 Nov 2026; Decided; rules: AI-3, AI-5, SEC-21; main (merged), ARCHITECTURE §23.1b, REQ-ID-01)_

### D-19

**Gmail and Outlook mailbox integration.** Build it: a business on Gmail or Outlook connects its mailbox to send customer email from its own address; until then email goes from a Zella Voice address with the business's Reply-To. Built, not applied (the mailbox sign-in `sql/zella_business_email_mailbox.sql`, sending through it `sql/zella_business_email_send.sql`, its limits `sql/zella_business_email_caps.sql`; ARCHITECTURE §14.4; CodeAnt on #729). **That fallback is superseded by D-263 (owner, 8 Dec 2026): no customer email from a Zella Voice address; until the business's own email is connected, customer email is not sent ("Don't send until connected"); the mailbox integration itself stands.** _(26 Nov 2026; Decided; rules: PRV-8; main (merged), ARCHITECTURE §14 (email sending))_

### D-20

**Lower-risk industries first.** Lower-risk industries launch first; regulated industries launch after legal review, with stricter settings. _(9 Nov 2026; Decided; rules: BIZ-8; main (merged), ARCHITECTURE §22)_

### D-21

**Brand: always "Zella Voice".** The brand is always written in full, "Zella Voice", everywhere. _(9 Nov 2026; Decided; rules: NN-12, BRD-1; main (merged), all documents)_ Owner's words: "first make sure we use zella voice everywhere" (9 Nov 2026).

### D-22

**Engineering threshold: when a queue is stuck.** How many wake-ups without change mark a queue as stuck. An engineering threshold, still open. _(9 Nov 2026; Open; rules: ARC-4, AUT-5; open question (ARCHITECTURE §23.2, with D-26 and D-28))_

### D-23

**Contact frequency.** Quantities come from the business's plan, inside a platform contact ceiling no plan can raise. Until plans exist: 2 attempts per sequence (one message after each), one unprompted message per day, one check-in per visit. Replies are never capped. _(9 Nov 2026; Decided; rules: COM-4, BIL-8; main (merged), ARCHITECTURE §9.3)_

### D-24

**Minimum knowledge before activation.** The minimum set of knowledge a business needs before its receptionist goes live. _(9 Nov 2026; Open; rules: SUP-4; open question (ARCHITECTURE §23.2))_

### D-25

**No pause.** There is no pause. A business that stops using Zella Voice cancels and can return later. Zella Voice stops a business only for non-payment. _(9 Nov 2026; Decided; rules: SUP-5, BIL-6; main (merged), ARCHITECTURE §17.8, REQ-LC-20)_

### D-26

**Engineering threshold: call reconciliation delay.** How soon calls without a final report are reconciled with the provider (15 minutes is written in REQ-VOX-08). Listed as an open engineering threshold. _(9 Nov 2026; Open; rules: ARC-4; open question (ARCHITECTURE §23.2))_

### D-27

**Call recording off until legal review.** Call recording stays off until recording consent and caller disclosures are legally reviewed. Retention: see D-13. _(9 Nov 2026; Decided; rules: PRV-4; main (merged), ARCHITECTURE REQ-VOX-09, §23.1c)_

### D-28

**Engineering threshold: calendar freshness.** How old an external calendar's busy times may be before a slot is offered. _(9 Nov 2026; Open; rules: DB-9; open question (ARCHITECTURE §23.2))_

### D-29

**Waitlist ranking and offers.** How waitlist entries are ranked, when an offer expires, and whether broadcast mode is used. _(9 Nov 2026; Open; open question (ARCHITECTURE §23.2))_

### D-30

**Expiry of abandoned Create Business drafts.** Built default: flag after 30 days, alert once, never delete automatically. The owner has not confirmed it. _(9 Nov 2026; Open; open question (ARCHITECTURE §23.2))_

### D-31

**Monitoring and pager provider.** Which monitoring and pager provider to use. _(9 Nov 2026; Open; rules: OBS-2, PRV-8; open question (ARCHITECTURE §23.2))_

### D-32

**AI replies per conversation per hour.** No hourly cap (owner, 20 Dec 2026: "there is nothing like hourly limit it is depends on how many text business have"). The AI answers every text it may answer; the texts the business has (plan, packs, overage, checked by the message gate before every reply) are the only limit, and each inbound text gets at most one reply (REQ-MSG-42). The setup's "Most AI replies an hour" setting is removed (#851, #846). _(9 Nov 2026; Decided 20 Dec 2026; rules: COM-12, REQ-MSG-42)_

### D-33

**Default AI budget per business.** The default internal monthly AI budget per business and its alert thresholds (75% and 90% proposed). _(9 Nov 2026; Open; rules: CST-2; open question (ARCHITECTURE §23.2))_

### D-34

**Payment provider: Stripe.** Stripe (Checkout Sessions with Stripe's card fields inside the Pay page, cards from any country, prices in USD, saved cards and Billing subscriptions; no card data stored by Zella Voice). Changed from Razorpay (12 Nov 2026) because Zella Voice is a Wyoming LLC. Subject to the account check in D-51. _(13 Nov 2026; Decided; rules: NN-9, VEN-6; main (merged), ARCHITECTURE §17, §19, §39)_

### D-35

**Overriding a resource conflict.** Whether a business may ever override a booking resource conflict. The default is never. _(9 Nov 2026; Open; rules: DB-9; open question (ARCHITECTURE §23.2))_

### D-36

**Late arrival before a no-show prompt.** How many minutes late before staff are asked to mark a no-show. _(9 Nov 2026; Open; open question (ARCHITECTURE §23.2))_

### D-37

No document on main or on any remote branch uses D-37. It may have been skipped or lost. The main session should confirm. _(Not found; none)_

### D-38

**Platform contact ceiling values.** The values of the platform contact ceiling that no plan can exceed. D-103 (2 call attempts per sequence) and D-104 (1 check-in per visit) decide two of them; unprompted messages per day is still open. _(9 Nov 2026; Open (partly decided); rules: COM-4; open question (ARCHITECTURE §23.2))_

### D-39

**WhatsApp, Instagram and Messenger.** Whether Meta messaging channels are in launch scope.

**Decided (owner, 25 Dec 2026): left out of launch.** Asked while the Integrations page was drawn ("why whatsapp do we hanle whatsapp automations as well?"), the owner chose "Leave them
out". The first customers are US small businesses, where texts and email are the channels. What is built (the Meta workers, the reply window, WhatsApp templates, `whatsapp` as an
automation channel) stays in the code, switched off, and no page offers it: Settings, Integrations shows no WhatsApp card, and Facebook and Instagram are there for lead ads only
(REQ-LEAD-05, a separate feature). It comes back if businesses ask for it ("Request an integration"), with counsel's read of Meta's terms then.
_(9 Nov 2026, decided 25 Dec 2026; rules: PRV-8; ARCHITECTURE §23.2; mock-up `/dev/mockups/integrations-page`)_

### D-40

**Push notification service.** Web Push directly or a push provider. _(9 Nov 2026; Open; rules: UX-24, PRV-8; open question (ARCHITECTURE §23.2))_

### D-41

**Commercial policy and plans.** Was: custom per-business plans with no preset prices. Revised 4 Dec 2026: ready plans Core, Nova and Apex from the price list, plus Custom plans for bigger businesses by approval. Optional trial; monthly or yearly in advance in USD; fixed add-on prices; the usage, rollover, alert, refund and cancellation rules of ARCHITECTURE §17. _(12 Nov 2026; Decided (revised 4 Dec 2026); rules: BIZ-7, BIL-1, BIL-8; main (merged), ARCHITECTURE §17)_ Owner's words: "base and pro will not exist only core,apex,nove and the customize prizing setup zella voice follows right now will also be there for enterprise" (2 Dec 2026); "Pick a plan or if a customer want customised we can customise as well" (4 Dec 2026).

### D-42

**Monthly refresh and pack rollover.** Allowances refresh every billing month; up to 20% of plan minutes roll over for one period (P7). Since 2 Dec 2026 (P9) minute, text and email packs last 90 days from purchase and never roll over. _(13 Nov 2026; Decided (revised 2 Dec 2026); rules: BIL-2; main (merged), ARCHITECTURE §17.5)_ Owner's words: "Rollover are fir monthlyb plans as well" (2 Dec 2026).

### D-43

**Texts and emails at 100%.** At 100% marketing and routine messages stop; confirmations and reminders continue inside an unbilled 5% buffer that resets monthly; everything stops at 105%. _(13 Nov 2026; Decided; rules: BIL-5; main (merged), ARCHITECTURE §17.6)_

### D-44

**Minutes at 100% (overage).** At 100% of minutes the owner chooses stop (fallback number), auto-reload, or pay as you go at a per-business rate; one monthly spending limit; minutes of a call already in progress when calls stop are free. _(13 Nov 2026; Decided; rules: BIL-4, BIL-5; main (merged), ARCHITECTURE §17.8)_

### D-45

**Fair-use review.** 3 times the plan minutes two months in a row triggers a review; the owner talks to the business; nothing is cut off automatically. _(4 Dec 2026; Decided; rules: BIL-5; main (merged), ARCHITECTURE REQ-BIL-25)_

### D-46

**Yearly plans.** Decided 13 Nov 2026: yearly plans are charged once a year and allowances reset on the same day each month, with the same rollover and buffer. Still listed as open: the annual discount and rollover on downgrade, probably answered by the price list v11 (10 months' price for 12, 4 Dec 2026) and P7 (the lower plan's 20%); the owner has not confirmed closing it. Main has two D-46 rows for these two parts (§23.1 "D-46 (part)" and §23.2). _(9 Nov 2026; Partly decided; open question (ARCHITECTURE §23.2))_

### D-47

**Price hold.** Plan prices keep a 12-month hold, then 30 days' notice; add-ons have no hold and 30 days' notice at any time. _(4 Dec 2026; Decided; rules: BIL-1; main (merged), ARCHITECTURE REQ-BIL-35)_

### D-48

**Trial limits.** One trial per business, phone number and card (proposed). _(9 Nov 2026; Open; rules: BIL-1; open question (ARCHITECTURE §23.2))_

### D-49

**HIPAA add-on.** Price, and business associate agreements with every vendor handling the data. Owner and counsel. _(9 Nov 2026; Open; rules: BIZ-6, BIZ-8; open question (ARCHITECTURE §23.2))_

### D-50

**Sales tax.** US state sales tax on software for the Wyoming LLC (Stripe Tax can collect it). Owner and accountant. _(13 Nov 2026; Open; open question (ARCHITECTURE §23.2))_

### D-51

**Stripe account verification.** Verify the Stripe account (EIN, identity, address, US bank account), enable Billing, make sandbox keys, then the sandbox proofs. _(13 Nov 2026; Open; rules: NN-9; open question (ARCHITECTURE §23.2))_

### D-52

**Calls whose number and phone ID name two businesses.** Refuse and alert: the call belongs to neither business, is treated as a call for an unknown number, and Zella Voice admins get one urgent alert. _(27 Nov 2026; Decided; rules: NN-1, TEN-11, TEN-12; main (merged), ARCHITECTURE REQ-VOX-ISO-06)_

### D-53

**Workflow failure emails.** The separate migration was dropped; the workflow_failed alert rule decides (bell only unless urgent; urgent alerts always email). _(28 Nov 2026; Decided; rules: AUT-9, OBS-2; main (merged), ARCHITECTURE §23.2)_

### D-54

**Variable charges in USD.** Closed with the move to Stripe: auto-reload and yearly pay as you go are off-session charges on the saved card; monthly pay as you go is an item on the renewal invoice. _(13 Nov 2026; Decided; rules: BIL-3; main (merged), PAYMENTS_ARCHITECTURE §6.4, §6.9)_

### D-55

No document on main or on any remote branch uses D-55. It may have been skipped or lost. The main session should confirm. _(Not found; none)_

### D-56

**Owners choosing their own phone tabs.** Later work, not now. _(25 Nov 2026; Decided (later work); main (merged), ARCHITECTURE §23.1d)_

### D-57

**Live call strip and unread counts.** Live call status for the phone's live strip and unread inbox counts are later, as their own task. _(25 Nov 2026; Decided (later work); main (merged), ARCHITECTURE §23.1d)_

### D-58

**The Zella Voice app's look.** The current Zella Voice theme or a new one from the Stitch file. _(4 Dec 2026; Decided by D-328 on 20 Dec 2026: the app keeps the Zella Voice colours, tokens and Geist with a modern interface; rules: UX-13; ARCHITECTURE §23.2)_ Owner's words: "we will decide theme later"; "wer will decide theme and everything first update the docs" (4 Dec 2026).

### D-59

**How the app is built.** React Native, one shared codebase; the look (D-58) is decided before app work starts; the written trade-off ARC-10 requires goes in the app's first pull request. _(4 Dec 2026; Decided; rules: ARC-10; main (merged), ARCHITECTURE §23.2)_

### D-60

**Sign-in methods.** Email and password, plus Sign in with Apple and Google (each a sub-processor). _(4 Dec 2026; Decided; rules: PRV-8, SEC-19; main (merged), ARCHITECTURE §10.3)_

### D-61

**Store accounts.** App Store and Google Play developer accounts and the publisher name. _(4 Dec 2026; Open; open question (ARCHITECTURE §23.2))_ Owner's words: "where will i find the duns number" (4 Dec 2026).

### D-62

**Self sign-up details.** All 28 industries may sign themselves up (the six regulated ones only after legal review); a self sign-up never starts a trial on its own; documents are reviewed by hand first, an ID service later only with the owner's approval. _(4 Dec 2026; Decided; rules: BIZ-8, BIZ-9, PRV-8; main (merged), ARCHITECTURE REQ-LC-03)_

### D-63

**Failed plan payment stops service at once.** Everything stops immediately, the AI answering included. Current way back (5 and 6 Dec 2026): turning automatic payment back on, which charges the card for the current plan (D-153; whether this also cancels the earlier failed charge and Stripe's remaining retries, or otherwise prevents a second charge, is unresolved (G-28, D-153 open)), or the Pay to resume checkout (D-217); superseded wording: "service is back as soon as the current period's invoice is paid". Refined by D-112, D-123 to D-126, D-136 to D-138 and D-142. _(4 Dec 2026; Decided; rules: BIL-6 (changed on main); main (merged), ARCHITECTURE REQ-BIL-33)_

### D-64

**Downgrade and a lost paid add-on.** It stops at the change unless the owner ticks "Keep as a paid add-on". _(4 Dec 2026; Decided; rules: BIL-8; main (merged), ARCHITECTURE §17.3)_

### D-65

**Spend cap and add-on fees.** The spending cap counts only extra usage, not fixed add-on fees. _(4 Dec 2026; Decided; rules: BIL-5; main (merged), ARCHITECTURE §17.3)_

### D-66

**Who buys add-ons in the CRM.** The business owner role only, paying first. _(4 Dec 2026; Decided; rules: TEN-9; main (merged), ARCHITECTURE §17.3)_

### D-67

**Skipping the add-ons step.** Yes: "Continue without add-ons". _(4 Dec 2026; Decided; main (merged), ARCHITECTURE §17.3)_

### D-68

**Add-ons that need counsel.** 1-year recording storage, custom brand voice consent, call intelligence in regulated industries, toll-free verification, new sub-processors, automation packs in regulated industries. _(4 Dec 2026; Open; rules: PRV-8, BIZ-8; open question (ARCHITECTURE §23.2))_

### D-69

**Nova automation cap.** No cap on Nova; Core keeps 2 packs or 4 single automations. _(4 Dec 2026; Decided; main (merged), ARCHITECTURE §17.3)_

### D-70

**Industry packs.** The same plans and prices for all 28 industries; a business's own industry pack comes with its plan. _(4 Dec 2026; Decided; rules: BIZ-4; main (merged), ARCHITECTURE §17.3)_

### D-71

**Add-on costs in the margin view.** The profit view includes add-on costs, for the two Zella Voice owners only. _(4 Dec 2026; Decided; main (merged), ARCHITECTURE §17.3)_

### D-72

**Who sees costs.** Only the two Zella Voice owners, everywhere, never delegated approvers. Extended by D-85 and D-94. _(4 Dec 2026; Decided; main (merged) (records it); code on [#227](https://github.com/singhdhruv525-source/Zella-AI/pull/227) (merged))_

### D-73

**Bills.** How long a bill stays open, whether the business owner can cancel an admin-made bill, how the owner is told, and whether the quoted amount holds when paid later. _(4 Dec 2026; Open; open question (ARCHITECTURE §23.2))_

### D-74

**A failed add-on renewal.** Only that add-on pauses at once; calls and the plan keep working; it switches back on when a payment succeeds. _(4 Dec 2026; Decided; main (merged), ARCHITECTURE §17.3)_

### D-75

**Backend questions on limits.** Contacts limit (refuse only manual adds and imports, never calls), the extra synced calendar allowance, the seed list of each industry pack. _(4 Dec 2026; Open; open question (ARCHITECTURE §23.2))_

### D-76

**What callers hear while service is stopped for non-payment.** During a payment stop, calls go to the fallback number given at creation or sign-up, through the path the call gate already has (R12). The owner reconfirmed this on 5 Dec 2026. ARCHITECTURE now records it in §23.1g and REQ-BIL-33 (no longer in the open lists). _(5 Dec 2026; Decided (reconfirmed 5 Dec 2026); rules: BIL-6, P1; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open); ARCHITECTURE §23.1g)_

### D-77

**Smaller plans and the web CRM.** As first decided, the web CRM was only for Apex and Custom, with Core and Nova app only, to be blocked on the server. That server block was never built: it comes with the app (D-307 option 2, D-316), and until `sql/zella_web_crm_gate.sql` is applied (built, not applied) the web client opens the CRM for every plan. Changed on 10 Dec 2026 by D-278 (reconfirmed 15 Dec 2026): Nova gets the web CRM too; only Core is app only. _(4 Dec 2026; Decided (changed by D-278); rules: NN-6, UX-3; main (merged), ARCHITECTURE REQ-MOB-01a)_ Owner's words: "yes they cant access the crm" (4 Dec 2026).

### D-78

**Web CRM access after a downgrade to Core.** When access ends and what the business is told; its data stays either way. D-160 (5 Dec 2026) makes every downgrade take effect from the next billing period. The web CRM gate built by D-307 (15 Dec 2026, built, not applied) follows the plan version in force and is asked when a web CRM workspace opens, so from the period end, when the Core version takes effect, the web CRM no longer opens; a workspace already open stays usable until it is reloaded (not yet enforced on the server). Decided by the owner on 16 Dec 2026 (D-315 point 4, on #758): the web CRM closes at the next page load, and an open session is not cut off mid-use. What the business is told before then is still open. _(4 Dec 2026; Decided 16 Dec 2026; ARCHITECTURE §23.2, D-316)_

### D-79

**Who approves Custom prices, discounts and trials.** An approver: either Zella Voice owner or an admin an owner chose, never for their own request. Approving never grants cost visibility. _(4 Dec 2026; Decided; rules: BIL-1, SEC-18; main (merged), rulebook header, ARCHITECTURE §23.2)_

### D-80

**Two Zella Voice owners.** The partner is an owner with exactly the same platform rights. Two-person rules need both owners, nobody approves their own request, and the system always keeps at least one owner. _(4 Dec 2026; Decided; rules: SEC-18, DEC-1; main (merged); code [#247](https://github.com/singhdhruv525-source/Zella-AI/pull/247) (merged))_ Owner's words: "therw are two owner so both are owner and partner" (4 Dec 2026).

### D-81

**Emergency when passing calls to a person is off.** No override and no transfer. The AI directs the caller to emergency services, records the emergency, and alerts the business with an email from Zella Voice and the app and CRM pop-up, never a text. Other urgent alerts are unchanged. _(4 Dec 2026; Decided; rules: AI-4, AI-20; main (merged); email [#248](https://github.com/singhdhruv525-source/Zella-AI/pull/248) (merged))_ Owner's words: "do one thing not text email buisness will get alert email from zella voice" (4 Dec 2026).

### D-82

**Phone designs start from UXKIN.** Every phone design decision starts from real app references in the UXKIN tools, named in the pull request, studied as patterns and never copied. _(4 Dec 2026; Decided; rules: UX-21, UX-24; main (merged), ARCHITECTURE REQ-MOB-18)_ Owner's words: "Everything related to phone design should be handled by uxkin plugin"; "Use uxkin plugi. For phone interface" (4 Dec 2026).

### D-83

**Emergency outside transfer hours with passing calls on.** The AI still tries the on-call person. If nobody answers, the business gets the emergency alert email, the pop-up and one callback. With passing calls off, D-81 applies. _(4 Dec 2026; Decided; rules: AI-4, AI-20; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_

### D-84

**Business data exports.** A business's own export includes everything, in sensitive industries too: call summaries and notes always, transcripts and recordings when its plan includes them. Zella Voice staff can never open it. Every export is audited. The export worker still needs a code change. _(4 Dec 2026; Decided; rules: PRV-3, PRV-5; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_

### D-85

**Plan costs in admin.** Plan-save records holding prices and Zella Voice costs are visible on the admin side only to the two Zella Voice owners. Extends D-72. _(4 Dec 2026; Decided; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_

### D-86

**Billing history inside a business.** Billing audit records (refunds, disputes, plan changes) are hidden from a business's staff and viewers; owners, admins and managers see them. _(4 Dec 2026; Decided; rules: TEN-9; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_

### D-87

**Google Business Profile sign-in.** Build the Google sign-in now, as its own pull request with a plan first for the owner's approval (plan approved 4 Dec 2026). A business's Google Business Profile is linked only by the business owner signing in to Google; the location comes from Google's list; one business per location; the refresh token only in Vault; the shared Zella Voice Google login is retired. Reviews stay off until it is done. #259 records the first part and #267 the second, as two different D-87 rows. _(4 Dec 2026; Decided; rules: NN-1, TEN-4, TEN-11, SEC-1; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); built in [#267](https://github.com/singhdhruv525-source/Zella-AI/pull/267) (open), [#268](https://github.com/singhdhruv525-source/Zella-AI/pull/268) (open), [#270](https://github.com/singhdhruv525-source/Zella-AI/pull/270) (open), [#271](https://github.com/singhdhruv525-source/Zella-AI/pull/271) (open))_

### D-88

**Who receives a business export.** A Zella Voice owner may approve that an export runs but never opens or downloads it. Only the business owner who asked gets it, by a secure expiring email link, then sees "Your export has been mailed." Only the business owner can ask for an export. Not built yet. D-175 removes the Zella Voice approval step; D-176 and D-177 add the cancellation export and opening it in the CRM. _(4 Dec 2026; Decided (approval step superseded by D-175); rules: PRV-3, SEC-18, TEN-6; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_

### D-89

**Reusing a released phone number.** A released number goes to a different business only with a Zella Voice owner's approval, through the number move (consent, approval, 24 hour hold). Back to the same business needs no approval. _(4 Dec 2026; Decided; rules: COM-11, NN-1; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); built in [#266](https://github.com/singhdhruv525-source/Zella-AI/pull/266) (open))_

### D-90

**Google sign-in details.** Only the business owner connects, changes or disconnects Google; the Google user must manage a verified profile; one profile per business (per location later); approved but unposted replies wait while disconnected, post only to the same profile, and after 7 days show "Not posted: Google was disconnected". The broader permission is accepted, used only to read and post approved replies. _(4 Dec 2026; Decided; rules: TEN-9, AI-18; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); built in [#267](https://github.com/singhdhruv525-source/Zella-AI/pull/267) (open) to [#271](https://github.com/singhdhruv525-source/Zella-AI/pull/271) (open))_

### D-91

**Who assigns work.** Staff can never assign or claim any record or job. Only managers, admins and owners assign work; staff still work on and close what is assigned to them (to them personally, not their team: D-231). _(4 Dec 2026; Decided (narrowed by D-231); rules: TEN-9; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_

### D-92

**Export download link.** One-click link with no extra sign-in, opening a Zella Voice page with one "Download your export" button (so mail scanners can't download it); valid 7 days (24 hours since D-368), one business and one export, stored only as a hash; removed from the stored copy of the email; each download audited. _(4 Dec 2026; Decided (extended by D-176, D-177); rules: SEC-16, SEC-20; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_ Owner's words: "No extra signin" (4 Dec 2026).

### D-93

**Actions promised in emails.** The business owner and admins may end a Zella Voice support access grant, stop a number move until Zella Voice completes it (new consent to try again), and ask for a failed texting registration to be resubmitted (by hand). Impersonation is not built now. Refined by D-234: consent for a new number move counts only if it is given after the stop. _(4 Dec 2026; Decided (refined by D-234); rules: SUP-2, COM-10; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open); plan [#273](https://github.com/singhdhruv525-source/Zella-AI/pull/273) (open); support access [#274](https://github.com/singhdhruv525-source/Zella-AI/pull/274) (open))_ The owner approved the Support access card on Settings, Audit history from screenshots (23 Dec 2026, "Approve and hide email"; the email part is D-363, its own pull request).

### D-94

**Costs hidden from businesses.** Business owners never see Zella Voice's costs or profit. Plan-save records holding them are hidden from every member of the business; owners see their own plan and price in Billing. _(5 Dec 2026; Decided; rules: NN-1, TEN-9; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_ Owner's words: "Why buisness owner will see zella voice cost and profit on their plan" (5 Dec 2026).

### D-95

**One callback per failed transfer.** A refused or failed transfer creates exactly one callback for that call, never two: urgent, keeping an emergency's words, with the other reason added to its note. _(5 Dec 2026; Decided; rules: AI-20; [#278](https://github.com/singhdhruv525-source/Zella-AI/pull/278) (open))_ Owner's words: "It should only create 1" (5 Dec 2026).

### D-96

**Where the AI model name may be shown.** Only to Zella Voice platform admins (AI and phone > Receptionists; Security and abuse). Never in the business CRM, the business app, or to callers and customers. _(5 Dec 2026; Decided; rules: AI-19, REL-11; [#281](https://github.com/singhdhruv525-source/Zella-AI/pull/281) (open))_ Owner's words: "Admin cab see that not buisness crm and app" (5 Dec 2026).

### D-97

**How a port-out starts (PO1).** The business requests a port-out in its CRM; it reaches the admin dashboard; Zella Voice support calls the business from a number in its records to verify and ask the reason, or emails the owner a signed one-time link (Confirm or "This wasn't me"); only then is it accepted. A carrier request with no accepted request is rejected 4 hours before Telnyx's deadline. Every step audited. _(5 Dec 2026; Decided; rules: COM-11, SEC-18, SEC-20; [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open))_ Owner's words: "From admin dashboard if any buisness ask to port out that number that has been built or not" (5 Dec 2026).

### D-98

**Port-out PIN (PO2, PO3).** Only the business owner sees the PIN, once; stored only as a hash; a lost PIN means a new one; one PIN per number, never shared across businesses. Refined by D-233: Zella Voice never keeps the PIN in a readable form, emails the business owner the steps, and the owner gives the PIN to the new carrier. _(5 Dec 2026; Decided (refined by D-233); rules: NN-1, SEC-1; [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open))_

### D-99

**Port-out response time (PO4).** A genuine request is approved within 4 business hours; Zella Voice never waits for Telnyx to approve on silence. _(5 Dec 2026; Decided; [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open))_

### D-100

**Unpaid bills never block a port-out (PO5).** The balance stays owed and is collected separately; the approver sees it as information only. _(5 Dec 2026; Decided; rules: BIL-6; [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open))_

### D-101

**Porting out the last number (PO6).** It cancels the Zella Voice plan through the normal cancellation path, at the end of the paid period, with no refund; the owner is notified. _(5 Dec 2026; Decided; rules: SUP-5; [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open))_

### D-102

**Numbers after cancellation (PO7).** When the cancellation takes effect (end of the paid period), the numbers are released at once and only records are kept. The business is warned to port out first. A port-out in progress holds the number; a rejected port-out keeps it 7 days. Replaces the 30-day release (REQ-BIL-50). _(5 Dec 2026; Decided; rules: PRV-4, COM-11; [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open))_

### D-103

**At most 2 call attempts per sequence (PL2).** For every business, now. The choice of 3 tries is removed; saved values above 2 become 2, backed up, with an audit row per business (data change approved). _(5 Dec 2026; Decided; rules: COM-4, DB-5; [#286](https://github.com/singhdhruv525-source/Zella-AI/pull/286) (merged))_ Owner's words: "Callbacks allow 3 attempts; your rule says at most 2" (owner relaying the conflict, 5 Dec 2026).

### D-104

**At most 1 check-in per visit (PL7).** For every business; the "after every visit" choice is removed. A saved value stays but has no effect. _(5 Dec 2026; Decided; rules: COM-4, DB-5; [#285](https://github.com/singhdhruv525-source/Zella-AI/pull/285) (open))_

### D-105

**Calls at the same time come from the plan (PL3).** Core 2, Nova 5, Apex 10; Custom set per business (20 until a Zella Voice owner sets it). Businesses without one of these tiers keep 10 until the price list v11 is applied. _(5 Dec 2026; Decided; rules: BIL-8; [#287](https://github.com/singhdhruv525-source/Zella-AI/pull/287) (open))_

### D-106

**Auto-reload cap comes from the plan (PL4).** $100 Core, $300 Nova, $600 Apex; only a Zella Voice owner raises it for one business, audited. Saved higher limits are not rewritten. _(5 Dec 2026; Decided; rules: BIL-5, BIL-8; [#289](https://github.com/singhdhruv525-source/Zella-AI/pull/289) (merged; applied 8 Dec 2026))_ **Superseded by [D-277](#d-277) for the spend cap (9 Dec 2026):** the plan's amount is now only where the cap starts; the business owner raises it, with no maximum, and a Zella Voice owner keeps the ability to set it.

### D-107

**Plain apology when the receptionist can't be synced.** The business sees "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible." The technical reason stays with Zella Voice admins; the database stops sending it to members. _(5 Dec 2026; Decided; rules: SEC-14, UX-3, UX-10; [#291](https://github.com/singhdhruv525-source/Zella-AI/pull/291) (open))_

### D-108

**The one callback when an emergency transfer fails late.** The one open callback keeps "EMERGENCY" words and urgent priority, in either order of events. _(5 Dec 2026; Decided; rules: AI-20; [#292](https://github.com/singhdhruv525-source/Zella-AI/pull/292) (open))_

### D-109

**Background work verifies the business from the stored record.** Every automation, workflow, scheduled job, webhook and background task takes the business from the trusted stored record, never the payload; every record it touches and every external action must belong to that business; mismatches are refused, recorded, alerted and never guessed. _(5 Dec 2026; Decided; rules: NN-1, TEN-3, TEN-12, TEN-13; [#290](https://github.com/singhdhruv525-source/Zella-AI/pull/290) (open))_ Owner's words: "make sure all the zella voice iautomation workflow scheduled and job and webhooks and background tasks verify tge buisness associated with every event using the trusted record ... reject mismatched or unverfiable business data" (5 Dec 2026).

### D-110

**Emergency email queued while email was off.** If the call was acknowledged afterwards, the email ends withdrawn ("the emergency call was acknowledged") when email is switched on, never sent stale. Every other old email still ends as a dry run. _(5 Dec 2026; Decided; rules: ARC-4, ARC-8; [#288](https://github.com/singhdhruv525-source/Zella-AI/pull/288) (open))_

### D-111

**Legal hold and a Vapi deletion already in flight.** The owner accepts the gap: no lock is held across the call to Vapi; the hold alerts at once that a deletion "may have been sent", a person follows up, and nothing cancelled by a hold is retried after release. _(5 Dec 2026; Decided; rules: PRV-4, NN-11; [#232](https://github.com/singhdhruv525-source/Zella-AI/pull/232) (merged))_ Owner's words: "yes do both, accept the gap with alert" (5 Dec 2026).

### D-112

**No read-only stage for non-payment.** When a plan payment fails, automations and the receptionist stop at once (D-63). The business can sign in, see its data and pay, and sees a clear alert; it can't add or change anything until it pays. _(5 Dec 2026; Decided; rules: BIL-6; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (plan; built as R12))_

### D-113

**Business invitation emails switch.** auth_invite_emails_live is a normal live switch (two people to turn on, one to turn off), covers every business invitation email (to business staff and business owners), and is added off. Invitations to Zella Voice's own admins are outside it and always send (D-146); turning it on is a separate owner approval right after the apply. _(5 Dec 2026; Decided (scoped by D-146); rules: ARC-8, NN-3; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open))_

### D-114

**When a number release request expires.** On its own only while number_orders_enabled is off; while it is on, a person decides. _(5 Dec 2026; Decided; rules: ARC-8; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open))_

### D-115

**Role changes from the admin business page.** Admin, manager, staff and viewer only; making or removing a business owner waits for the ownership transfer feature. For Zella Voice admins this is superseded by D-173: they set roles up to Manager only, and only the business owner makes someone an Admin. _(5 Dec 2026; Decided (admin path superseded by D-173); rules: TEN-9, SEC-18; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open))_

### D-116

**Changing plan from the admin business page.** Included in the #169 rebuild as its own small pull request (R11): Stripe businesses pick Core, Nova or Apex; a hand-set price only through a Custom request. _(5 Dec 2026; Decided; rules: BIL-8; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open))_

### D-117

**Overlapping closed days.** Refused everywhere (admin page and business app) by one shared database rule. Narrowed by D-157 (the exact overlap rule) and D-163 (only the business owner sets closed days, in the app). _(5 Dec 2026; Decided (narrowed by D-163); rules: NN-6, ARC-7; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open))_

### D-118

**Who retries a stuck call deletion.** Only the two Zella Voice owners, with a fresh two-step code, never during a legal hold, audited. _(5 Dec 2026; Decided; rules: ARC-4, AUT-5, SEC-18; [#232](https://github.com/singhdhruv525-source/Zella-AI/pull/232) (merged))_

### D-119

**Rollback of a security rule needs an owner's approval.** A guarded rollback runs only after a Zella Voice owner approved that specific rollback with a fresh two-step code and a reason; the approval lasts 24 hours, is used once, and is audited. Never a free-text bypass. _(5 Dec 2026; Decided; rules: NN-10, SEC-18, DB-4; [#358](https://github.com/singhdhruv525-source/Zella-AI/pull/358) (open), [#491](https://github.com/singhdhruv525-source/Zella-AI/pull/491) (open))_

### D-120

**Calendar sync verifies an event before changing it.** Before updating or deleting a Google or Outlook event, Zella Voice checks it exists and belongs to that business's connection; otherwise nothing changes and the item fails visibly. _(5 Dec 2026; Decided; rules: NN-1, TEN-13; [#605](https://github.com/singhdhruv525-source/Zella-AI/pull/605) (open))_

### D-121

**A checkout that never reached Stripe releases the plan.** A "preparing" checkout that is refused or stops is released; a sweep releases ones older than an hour that sent nothing to Stripe; anything that may have reached Stripe keeps the hold. The release time (1 hour) was delegated by the owner to the payments team, which chose 1 hour. _(5 Dec 2026; Decided; rules: BIL-3, ARC-4; [#604](https://github.com/singhdhruv525-source/Zella-AI/pull/604) (open))_

### D-122

**CodeAnt AI replaces CodeRabbit.** CodeAnt AI reviews pull requests, with its rules in .codeant/review.json. It receives code and pull request text only, never customer data or secrets. _(5 Dec 2026; Decided; rules: VEN-6, PRV-8, NN-5; [#297](https://github.com/singhdhruv525-source/Zella-AI/pull/297) (merged))_ Owner's words: "i have deleted organisation on coderabbit"; "codeant?" (5 Dec 2026).

### D-123

**How a failed payment stops service.** At once: a past_due plan subscription counts as stopped straight away, through one database check used by the call gate, automation claims and the write guard. _(5 Dec 2026; Decided; rules: BIL-6; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12))_

### D-124

**Writes refused while unpaid.** Members' writes to business data are refused; opt-outs and consent, paying and billing, sign-in, two-step setup and the person's own profile stay allowed. _(5 Dec 2026; Decided; rules: BIL-6, NN-8; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12))_

### D-125

**Payment stop behind a live switch.** payment_stop_live, off by default; while off it only records what it would have stopped. _(5 Dec 2026; Decided; rules: ARC-8, NN-3; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12))_

### D-126

**Fallback number is mandatory.** Every business gets a fallback (forwarding) number when it is created. If one is missing anyway, the call gate ends the call politely and raises a platform alert. _(5 Dec 2026; Decided (refined by D-228); rules: BIL-6, OBS-2; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12c))_

### D-127

**Returning a released number at the plan's number limit.** Keep refusing it; an admin pauses another number or raises the plan first. A returned number is not exempt from the limit. _(5 Dec 2026; Decided; rules: BIL-8; [#266](https://github.com/singhdhruv525-source/Zella-AI/pull/266) (open))_

### D-128

**Linking a message from an unrecognized caller.** It links to an existing customer only when the caller gives that customer's number and one more matching detail (full name, booking confirmation code, or a booking's date, time or service). The AI never reads details out; the database checks the match. Otherwise it becomes a new contact for staff to link. _(5 Dec 2026; Decided; rules: AI-5, SEC-21, NN-6, TEN-11; [#262](https://github.com/singhdhruv525-source/Zella-AI/pull/262) (merged) (records it; build is its own PR))_ Owner's words: "she needs to confirm the number and the booking confirmation or her number her full name any thing realted to that booking" (5 Dec 2026).

### D-129

**Reminder emails and texts retry like follow-ups.** A reminder refused for a rate limit (429) waits 30 minutes before its next try; a timeout is recorded as "No answer from the provider"; other refusals keep the usual 10 minute wait. _(5 Dec 2026; Decided; rules: ARC-4, ARC-7, VEN-4; [#677](https://github.com/singhdhruv525-source/Zella-AI/pull/677) (open))_ Owner's words: "whatever code ant is finding its good to fix" (5 Dec 2026).

### D-130

This number was never given to a decision. _(Not used; none)_

### D-131

**Fallback number enforced by the database.** A live business always has a valid fallback number; it can be replaced but never cleared; business creation refuses a business without one; checked on write. _(5 Dec 2026; Decided (refined by D-228); rules: NN-6, DB-8; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open))_

### D-132

**What stays allowed while stopped for non-payment.** Marking notifications read, support tickets, customer data requests, exports, cancel and delete requests stay allowed; team invitations are refused, except removing or deactivating a member. _(5 Dec 2026; Decided; rules: BIL-6, PRV-5; [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open) (R12b))_

### D-133

**Ending support access and reads in flight.** "End it now" applies to every support read that starts after it; a read already past its check finishes its one page (at most 50 rows). _(5 Dec 2026; Decided; rules: SUP-1, SUP-2; [#274](https://github.com/singhdhruv525-source/Zella-AI/pull/274) (open))_

### D-134

**Sample data in the release rehearsal.** The release rehearsal may load sample data on its isolated copy, and removes it after every run. _(5 Dec 2026; Decided (being recorded); rules: QA-1, QA-5, BIZ-9; branch stacked on [#284](https://github.com/singhdhruv525-source/Zella-AI/pull/284) (open), being recorded by another agent)_

### D-135

**Erasing a customer clears the "why they left" note.** Erasing a customer also clears customers.lost_reason. _(5 Dec 2026; Decided; rules: PRV-5; being built on top of [#680](https://github.com/singhdhruv525-source/Zella-AI/pull/680) (open))_

### D-136

**Stripe charges only when automatic payment is on.** With automatic payment on, Stripe charges and retries; with it off, Stripe doesn't charge. Either way service is stopped while the current plan invoice is unpaid and back as soon as it is paid. The automatic payment setting exists today and only the business owner changes it. Refined by D-142: with automatic payment on, an unpaid renewal invoice stops service only when Stripe's charge fails, not during the charge window. _(5 Dec 2026; Decided (refined by D-142); rules: BIL-6, NN-9; not built; a payments review is checking the code)_ Owner's words: "Stripe tries to charge only if auto charge is on. If it's not, it will not do anything, and in the meantime Zella Voice services won't work. Once the payment goes through, the service will be live again." (5 Dec 2026).

### D-137

**Automatic payment off: service stops at renewal until paid.** Current rule (with D-218): with automatic payment off, service stops on the renewal date if the prepaid checkout for the new period has not been paid, and resumes as soon as it is paid. The owner chose this knowing such a business is off at each renewal until it pays. The checkout can be paid from 7 days before renewal (D-138). Superseded wording, before D-218: "if the new plan invoice is unpaid". _(5 Dec 2026; Decided (changed by D-218); rules: BIL-6; not built; a payments PR will implement it)_

### D-138

**Prepaid: the renewal bill is issued 7 days early.** Zella Voice is prepaid. Current rule (with D-218): with automatic payment off, from 7 days before renewal the billing page offers the prepaid checkout for the next period, the same checkout as D-217, and Zella Voice emails a link to it; it can be paid then; not paid by the renewal date means service stops until paid (D-137). Replaces the 27 Nov 2026 "no paying early" rule. Superseded wording, before D-218: "next period's plan bill is issued 7 days before renewal". _(5 Dec 2026; Decided (updated by D-218); rules: BIL-6; not built; payments PR)_ Owner's words: "it's a prepaid service" (5 Dec 2026).

### D-139

**Erasing a customer removes everything.** When a business's customer asks to be deleted, everything about them is erased within 30 days: staff notes, their messages, call notes, appointment notes, addresses and so on. Kept: the opt-out list, a short record that the deletion was done, and payment amounts for taxes with names and descriptions removed. The owner also confirmed that a cancelled business's data is deleted 30 days after it cancels (D-13). Refined by D-232: late details that arrive for an already erased customer are thrown away automatically. _(5 Dec 2026; Decided (refined by D-232); rules: PRV-5, NN-8, PRV-4; built in [#686](https://github.com/singhdhruv525-source/Zella-AI/pull/686) (open), follow-ups [#690](https://github.com/singhdhruv525-source/Zella-AI/pull/690), [#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692), [#696](https://github.com/singhdhruv525-source/Zella-AI/pull/696), [#698](https://github.com/singhdhruv525-source/Zella-AI/pull/698), [#700](https://github.com/singhdhruv525-source/Zella-AI/pull/700) (open); not applied)_

### D-140

**Automatic payment on by default.** Automatic payment is on by default at onboarding; turning it off asks the owner for a reason. _(5 Dec 2026; Decided; rules: BIL-6, UX-12; not built; payments PR)_

### D-141

**No auto top-up without automatic payment.** With automatic payment off, auto top-up (auto-reload) is off too. _(5 Dec 2026; Decided; rules: BIL-5; not built; payments PR)_

### D-142

**Service keeps running during Stripe's charge window.** With automatic payment on, service keeps running during Stripe's charge window (about 1 hour after renewal) and stops at once only if the charge fails. This refines D-136 (service stopped while the plan invoice is unpaid): during the charge window the invoice is unpaid but service stays on. _(5 Dec 2026; Decided (refines D-136); rules: BIL-6, P1; not built; payments PR)_

### D-143

**Plan change inside the 7 days before renewal.** With automatic payment off, a plan change inside the 7 days before renewal voids the early bill and issues a new one for the new plan. Changed by D-218: there is no early bill to void; the owner picks the plan inside the checkout. _(5 Dec 2026; Decided (changed by D-218); rules: BIL-3, BIL-8; not built; payments PR)_

### D-144

**Upgrade after the next period was paid early.** With automatic payment off and the next period already paid early through the prepaid checkout (D-138, D-218), an upgrade or an extra line before renewal is allowed at once, prorated. The difference for the rest of the period is paid at the same time as the change. Superseded wording, before D-218: "the next period's bill already paid early". _(5 Dec 2026; Decided (changed by D-218); rules: BIL-3, BIL-8; not built; payments PR)_ Owner's words: "build prorate for that, the amount will be calculated on that and the rest of the amount he will pay at the same time" (5 Dec 2026).

### D-145

**Business invitation switch until launch.** Business invitation emails stay behind their switch (D-113) only until launch. While the switch is off, invitations are saved but not emailed, and the screen says so; staff use Resend once it is on. At launch the owner turns the switch on once, and from then on business invitations always send. _(5 Dec 2026; Decided; rules: ARC-8, NN-3, UX-1, UX-2; not built yet)_

### D-146

**Zella Voice admin invitations always send.** Invitations to Zella Voice's own admins always send and are never behind the business invitation switch (see D-113 and D-145). _(5 Dec 2026; Decided; rules: ARC-8, SEC-17; not built yet)_

### D-147

**Zella Voice admins may change a business's AI model.** The Zella Voice admin dashboard has the authority to change the AI model for a business. The model name stays visible to Zella Voice admins only (D-96) and comes from settings. _(5 Dec 2026; Decided; rules: AI-15, AI-19, SEC-18; not built yet)_ Owner's words: "Admin dashboard should have the authority to change the model as well for that buisness" (5 Dec 2026).

### D-148

**Admin dashboard first, then the CRM redesign.** Finish the Zella Voice admin dashboard first; the business CRM gets a full redesign after that. Until then CRM screens get functional and truthfulness fixes only, no visual polish. _(5 Dec 2026; Decided; rules: UX-1, BIZ-1; working plan (agents' conduct notes); no PR)_ Owner's words: "ohk keep like that once we are complete with the admin dashbord we will move to crf redesign" (5 Dec 2026).

### D-149

**Every screen is built by a 4-step team.** Reconfirms the owner's instructions of 2 Dec and 4 Dec 2026. Every screen is built in this order: (1) an owner-controls reviewer, a senior SaaS admin with 30 years of experience acting as the owner, says what to add, build or remove; (2) a dashboard designer designs it with the dashboard-design plugin, the superpowers skills, the Zella Voice theme and design rules, and UXKIN for phone; (3) UX and content (frontend-design plugin) writes every word and makes a clickable phone and desktop mock-up that the owner approves; (4) a backend engineer and a frontend builder build exactly the approved mock-up, then the designer and the reviewer check the real screen against it. _(5 Dec 2026; Decided (reconfirmed 5 Dec 2026); rules: UX-7, UX-21, AGT-7; working process for every screen; no PR)_ Owner's words: "this will be your team from now" (5 Dec 2026).

### D-150

**No admin invitations to a business stopped for non-payment.** Zella Voice admins can't invite staff to a business that is stopped for non-payment: the same rule as for the business's own members (D-132). _(5 Dec 2026; Decided; rules: BIL-6, TEN-6; being built in R8 of the #169 rebuild ([#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)))_

### D-151

**Owner told when a Zella Voice admin invites someone.** The business owner is always notified when a Zella Voice admin invites someone to their business. _(5 Dec 2026; Decided; rules: TEN-6, SUP-1, SEC-18; being built in R8 of the #169 rebuild ([#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)))_

### D-152

**What staff see while a business is paused for payment.** Staff, managers and viewers of a business paused for payment see a simple notice: "Service is paused. Calls are going to the business's fallback number. Your owner has the details." (updated 5 Dec 2026; it said "own phone"). No money or billing details; the stop's reason is shown to owners and admins only. _(5 Dec 2026; Decided; rules: TEN-9, UX-1, UX-10; not built yet)_

### D-153

**Turning automatic payment back on while paused.** If the owner turns automatic payment back on while the business is paused, the card is charged for the current plan straight away, and service resumes when the charge succeeds. Confirmed on 6 Dec 2026: this and the Pay to resume checkout (D-217) are the two ways back. Superseded wording, before 6 Dec 2026: "the open unpaid bill is charged right away". Owner decision pending (G-28, deferred 6 Dec 2026): what happens to the earlier failed charge and Stripe's remaining retries when automatic payment is turned back on. D-219 cancels it only on the Pay to resume path. _(5 Dec 2026; Decided (confirmed 6 Dec 2026); rules: BIL-6, BIL-3; not built; payments PR)_ Owner's words: "Keep both" (6 Dec 2026).

### D-154

**Goodwill grace period for a paused business.** A Zella Voice owner may give a business paused for payment a goodwill grace period from the admin dashboard, for as many days as they decide. Other Zella Voice admins may give at most 2 days. Every grant is audited. _(5 Dec 2026; Decided; rules: BIL-6, SEC-18, TEN-6; not built yet)_ Owner's words: "only owner can give that grace period from their dashboard; they can decide for how many days; and Zella Voice team can only give for 2 days" (5 Dec 2026).

### D-155

**Paid extras added from the admin dashboard.** A paid extra (an extra seat or number) added from the admin dashboard is requested by the Zella Voice team, approved by a Zella Voice owner, and the business owner is told before being charged. _(5 Dec 2026; Decided; rules: BIL-1, BIL-3, SEC-18; not built yet)_

### D-156

**Number purchase approval shows cost and plan room.** When a Zella Voice owner approves a request to buy a phone number for a business, the approval shows the number's monthly cost and the business's plan room, for example "1 of 1 numbers used: this would be an extra, paid number". The plan room is built in #688; the cost comes in a follow-up that stores the searched price on the request. _(5 Dec 2026; Decided; rules: BIL-1, BIL-8, DEC-2; plan room in [#688](https://github.com/singhdhruv525-source/Zella-AI/pull/688) (open); cost in a follow-up PR, not built)_

### D-157

**Closed days overlap rule.** A full closed day can't overlap any other entry on that date. Several separate special-hours ranges on one date are allowed; overlapping or identical ranges are refused. Refines D-117 (one shared database rule for the admin page and the business app). _(5 Dec 2026; Decided; rules: NN-6, DB-8; not built yet (refines D-117, [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)))_

### D-158

**Owner told when a Zella Voice admin changes closed days.** Was: the business owner is always told, in the app, when a Zella Voice admin adds or removes a closed day. Superseded the same day by D-163: Zella Voice admins don't set closed days at all. _(5 Dec 2026; Superseded; rules: TEN-6, SUP-1; not built yet)_

### D-159

**Admin-started upgrade confirmed by the business owner.** An upgrade started by a Zella Voice admin is confirmed by the business owner in their CRM, with the exact prorated amount, before any charge. D-161 sets how: the owner pays the prorated bill at once in the app. _(5 Dec 2026; Decided (refined by D-161); rules: BIL-3, BIL-8, SEC-18; not built yet)_

### D-160

**Downgrades only by the business owner, from the next period.** Downgrades are done by the business owner from their own CRM and take effect from the next billing period. The admin dashboard doesn't start downgrades. Relation to D-78: D-160 sets when every downgrade takes effect, and D-78 (decided 16 Dec 2026 by D-315 point 4) closes the web CRM at the next page load once the Core version takes effect; what the business is told before then is still open. Core has no web CRM (D-77; Nova has it since D-278, 10 Dec 2026), so for Core "their CRM" means the Zella Voice app. _(5 Dec 2026; Decided; rules: BIL-8, TEN-9; not built yet)_ Owner's words: "they can downgrade from their CRM but downgrade happens from next month" (5 Dec 2026).

### D-161

**Admin-started upgrades only on the business's request, paid at once.** A Zella Voice admin starts an upgrade only when the business asked for it (for example by phone), with the reason noted. The prorated bill is generated at once and the business owner must pay it immediately in their app; the plan changes only when that payment succeeds, and nothing changes if it stays unpaid. Refines D-159. _(5 Dec 2026; Decided; rules: BIL-3, BIL-8, SEC-18; not built yet)_ Owner's words: "this will only happen when customer called us to make the upgrade; it will get upgraded within a few minutes and his pro rata based bill will get generated and he has to pay that immediately otherwise it won't get updated" (5 Dec 2026).

### D-162

**Downgrade over the new plan's limits.** When a downgrade leaves the business over the new plan's limits, a pop-up lists the benefits it loses and the extra charge for keeping the extras; if the owner accepts, the amount is added to their bill. Goes with D-64 (keep a lost add-on as paid) and D-160. _(5 Dec 2026; Decided; rules: BIL-8, UX-6, UX-2; not built yet)_

### D-163

**Closed days are set only by the business owner.** Closed days are set only by the business owner, in their own app, never by Zella Voice admins. Narrows D-117 (no admin page for closed days) and supersedes D-158. _(5 Dec 2026; Decided; rules: TEN-9, TEN-6; not built yet; changes the admin closed-days part of [#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open))_ Owner's words: "why would we mark the buisness owner willl decide when he have the holiday" (5 Dec 2026).

### D-164

**The design rule is the current DESIGN_SYSTEM.md; mock-ups use real components.** The design rule is the current `docs/DESIGN_SYSTEM.md` on main. Mock-ups are built from the app's real components and shell, never hand-made layouts. _(5 Dec 2026; Decided; rules: UX-13, UX-15, AGT-7; working process; ARCHITECTURE §23.1g on [#693](https://github.com/singhdhruv525-source/Zella-AI/pull/693) (open))_ Owner's words: "we chanded the complete design rule" (5 Dec 2026).

### D-165

**Industry-based CRM design, 28 mock-ups.** The business CRM is designed per industry, driven by each industry's configuration (no industry code paths). Each industry's CRM look follows the design system. The owner approves 28 mock-ups, one per industry; scope is all 28 industries. Timing stays after the admin dashboard (D-148). _(5 Dec 2026; Decided; rules: BIZ-4, BIZ-10, UX-13; not started (after the admin dashboard))_ Owner's words: "industry based design for the crm as well"; "as mentioned in complete design rule"; "28 mock-ups"; "all" (5 Dec 2026).

### D-166

**Callback linked to another business's call: full fix.** A callback can be linked to another business's call today (found in a cross-business test; only server code can do it). The full fix: a composite foreign key on (business_id, call_id) so the database refuses it, plus a check in the function that writes callbacks. New migration with a tested rollback; production only with the owner's approval. _(5 Dec 2026; Decided; rules: NN-1, TEN-5, DB-8, TEN-15; built in [#710](https://github.com/singhdhruv525-source/Zella-AI/pull/710) (merged), not applied)_

### D-167

**Tenant isolation everywhere.** Every request, automation, workflow, scheduled job, webhook and background task takes its business from trusted records, never from a business ID in the payload (that is a clue to check, not proof). It checks that every related record and every action belongs to that same business, rejects and records any mismatch, and uses the least privilege needed. Workflows that use the service role check explicitly, because that credential bypasses row security. Each scenario is tested with mixed records from two businesses, and every scenario gets a diagram in `docs/archive/TENANT_ISOLATION_AUDIT.md` (an audit PR is coming). Extends D-109; adds to TEN-3, TEN-4, TEN-11, TEN-13 and ARCHITECTURE §6.9. _(5 Dec 2026; Decided; rules: NN-1, TEN-3, TEN-4, TEN-11, TEN-13, TEN-15, SEC-7; audit PR coming (`docs/archive/TENANT_ISOLATION_AUDIT.md`))_ Owner's words: "Every Zella Voice automation needs tenant isolation too, so an event or action for Business A cannot use Business B’s data or run on its behalf."; "The diagram should be related to every scenario" (5 Dec 2026, owner's pasted brief).

### D-168

**Resend wording.** A button that sends something again says "Send again", and "Cancel" closes a dialog, as the design system's word table says. _(5 Dec 2026; Decided; rules: BRD-4, UX-15; design system word table (main); sweep as needed)_

### D-169

**A dedicated tenant isolation specialist.** A standing tenant isolation specialist owns the isolation audit, every tenant isolation fix, a pass or fail review of every change that touches tenant data, row security, SECURITY DEFINER functions, worker envelopes, webhooks or service role use, and keeping the three-business suite complete. Goes with D-109 and D-167. _(5 Dec 2026; Decided; rules: NN-1, TEN-7, TEN-15, AGT-1; working process; audit PR coming)_ Owner's words: "a deicated tenanant isolation specialist should handle these things" (5 Dec 2026).

### D-170

**Build business export delivery now.** The business export delivery of D-88 and D-92 (only the business owner asks for and receives it, by a one-click expiring link; Zella Voice staff never open it) is to be built now. The screen team has started with the owner-controls reviewer's brief (D-149). _(5 Dec 2026; Decided; rules: PRV-3, SEC-16, SEC-18; being built by the screen team; no PR yet)_ Owner's words: "build that as well with your team" (5 Dec 2026, relayed by the main session).

### D-171

**Main asks CodeAnt to review every changed head.** The main session posts `@codeant-ai: review` on any pull request whose head changed after CodeAnt's last completed review, so every head gets reviewed before the owner merges. Changes the earlier working rule that only the owner posts that command. _(5 Dec 2026; Decided; rules: REL-4, NN-5, QA-4; working process)_ Owner's words: "Yes, always" (5 Dec 2026, relayed by the main session).

### D-172

**Owner told when a Zella Voice admin changes a member's role.** The business owner is always told when a Zella Voice admin changes a member's role in their business. _(5 Dec 2026; Decided; rules: TEN-6, TEN-9, SUP-1, SEC-18; [#697](https://github.com/singhdhruv525-source/Zella-AI/pull/697) (merged))_

### D-173

**Zella Voice admins set roles up to Manager only.** Zella Voice admins may set a member's role up to Manager only; only the business owner makes someone an Admin. Supersedes D-115 for the admin path and keeps ARCHITECTURE REQ-LC-06 (only owners invite admins) as written. _(5 Dec 2026; Decided; rules: TEN-9, SEC-18, TEN-6; [#697](https://github.com/singhdhruv525-source/Zella-AI/pull/697) (merged))_

### D-174

**R8 v2 staff invitations mock-up approved.** The owner approved the R8 v2 staff invitations mock-up; it is built exactly as approved (D-149). _(5 Dec 2026; Decided; rules: UX-1, AGT-7; R8 of the #169 rebuild ([#296](https://github.com/singhdhruv525-source/Zella-AI/pull/296) (open)), being built)_

### D-175

**Exports need no Zella Voice approval.** A business export has no Zella Voice approval step. It runs at once after the business owner confirms with a fresh two step code, and the Zella Voice owners are told. Replaces the approval in D-88. The code confirms an owner's own request; a cancelled business's automatic final export (D-176) needs none (D-196). _(5 Dec 2026; Decided; rules: PRV-3, PRV-5, SEC-18; being built (D-170))_

### D-176

**Final export prepared on cancelling.** When a business cancels, its final export is prepared automatically and the download link is emailed to the business owner. The cancellation starts it, so the fresh two step code of D-175 (which confirms an owner's own request) is not asked to start it. The emailed link is protected as D-92 sets: a Zella Voice page with one "Download your export" button, valid 7 days, one business and one export, stored only as a hash, each download audited. Confirmed by the owner as D-196. _(5 Dec 2026; Decided (confirmed by D-196); rules: PRV-4, SUP-5; being built (D-170))_

### D-177

**Opening an export in the CRM; what it holds.** The business owner can also open the export in the CRM while signed in. Transcripts and recordings are left out, and the screens say so, until the plan setting for them exists (D-84). One file per table, not one ZIP. The owner sees each download, with a notice on the first one. _(5 Dec 2026; Decided; rules: PRV-3, UX-1, SEC-18; being built (D-170))_

### D-178

**STOP to the shared Zella Voice texting number.** A STOP sent to the shared Zella Voice texting number stops texts from every business that texted that person from it. Brought forward as its own fix. _(5 Dec 2026; Decided; rules: NN-8, COM-1, PRV-6; its own fix PR, not built yet)_

### D-179

**G4 work envelope rollout.** The verified work envelope (G4) is rolled out one queue at a time; once a queue has moved to it, a completion without a claim token is refused. _(5 Dec 2026; Decided; rules: TEN-13, ARC-4; G4 work, being built)_

### D-180

**A failed call report is never dropped (F-17).** A failed call report is never dropped. When the caller's phone number is known, the urgent callback task is created for that business and the unknown call ID is recorded for investigation. When no number is known, a platform alert is raised. _(5 Dec 2026; Decided; rules: AUT-4, TEN-12, AI-20, OBS-2; not built yet)_

### D-181

**Zella Voice admins can't move a business Admin down.** A Zella Voice admin may not change the role of an existing business Admin; only the business owner changes an Admin's role. Adds to D-173. _(5 Dec 2026; Decided; rules: TEN-9, SEC-18; [#697](https://github.com/singhdhruv525-source/Zella-AI/pull/697) (merged))_

### D-182

**A failed top-up bill for an upgrade.** The customer always pays the prorated difference for an upgrade. If Stripe permanently refuses the top-up bill, the upgrade is not granted for free: the business stays on its paid plan with service on, a person is alerted with the exact amount, and the upgrade completes once it is paid. Goes with D-161 and BIL-4. _(5 Dec 2026; Decided; rules: BIL-3, BIL-4, BIL-8, OBS-2; not built; payments PR)_ Owner's words: "pro rata will calculate that on the basis of that he needs too pay rest of the amount" (5 Dec 2026).

### D-183

**Only the business owner deactivates a business Admin.** Only the business owner may deactivate a business Admin; Zella Voice admins can't. Extends D-173 and D-181. To be built as its own small pull request after the current pull requests are closed. _(5 Dec 2026; Decided; rules: TEN-9, SEC-18; its own small PR, not built yet)_

### D-184

**Zella Voice staff shown as "Zella Voice admin" in a business's Security log.** A business's Security log shows "Zella Voice admin" instead of the Zella Voice person's email for actions taken by Zella Voice staff. The full identity stays in Zella Voice's own audit. D-363 changes the words to "Zella Voice" and covers every way a business reads its audit history. _(5 Dec 2026; Decided, words changed by D-363; rules: TEN-6, SUP-1, DB-13, PRV-1; built with D-363, not applied)_

### D-185

**A business export holds only the business's own data (F-18).** A business's full data export contains only the business's own data, from an explicit list of tables that is closed by default. Zella Voice's internal records about the business (legal holds, internal alerts, billing quarantine, setup steps, staff audit entries) stay out unless counsel says a record must be included. A test fails if a new table isn't classified. Narrows D-84. _(5 Dec 2026; Decided; rules: PRV-3, PRV-5, TEN-8, QA-3; not built yet (audit finding F-18))_

### D-186

**The model-name check blocks new commits only.** The model-name check blocks every new commit that contains an AI model name. Commits dated before the cutoff, which can't be rewritten, get only a warning; the owner squash-merges and removes the old line, so it never reaches main. _(5 Dec 2026; Decided; rules: REL-11, REL-6, NN-5; [#279](https://github.com/singhdhruv525-source/Zella-AI/pull/279) (open))_

### D-187

**"Send again" while invitation emails are off.** While invitation emails are switched off, "Send again" extends nothing and changes nothing. Pressing it shows a pop-up saying emails are off and where they are turned on; Zella Voice turns them on, never automatically. Refines D-145. _(5 Dec 2026; Decided (made exact by D-199); rules: ARC-8, NN-3, UX-1, UX-2; [#704](https://github.com/singhdhruv525-source/Zella-AI/pull/704) (open))_ Owner's words: "nothing should be extending if the switch is off; whenever they try to send it, it will give a pop up to turn it on" (5 Dec 2026).

### D-188

**No backlog feature for invitations saved before launch.** No special feature is built for invitations saved before launch. The owner turns everything on once production is complete (D-145). _(5 Dec 2026; Decided; rules: ARC-8, NN-3, AGT-3; nothing to build)_ Owner's words: "we will turn on everything once the production is completed" (5 Dec 2026).

### D-189

**CodeAnt's chat answer counts as its final review.** CodeAnt's chat answer to the main session's `@codeant-ai: review` request counts as its final review when it comes after the pull request's latest push. Its findings are fixed or answered like review findings. Goes with D-122 and D-171. _(5 Dec 2026; Decided; rules: REL-4, NN-5, QA-4; working process)_ Owner's words: "Chat answer counts" (5 Dec 2026).

### D-190

**No automatic refunds; retention first, owner processes every refund.** No refund is ever made automatically. When a business wants a refund (for example after paying an early bill and then cancelling), Zella Voice first calls the business and tries to keep it, and every refund is processed by a Zella Voice owner from the admin dashboard. Supersedes any automatic refund, including G-08's automatic 24-hour refunds; the 24-hour pack refund window (4 Dec 2026) still decides whether a pack is refundable, not who refunds it. _(5 Dec 2026; Decided; rules: BIL-1, BIL-3, SEC-18; not built yet; the built `zella_extra_line_refund_late` still refunds a late extra-line payment on its own and must change before payments go live)_ Owner's words: "in this case we will call the buissenss and first retention will be done every refund will be processed from zella voice owner end from the dashbord" (5 Dec 2026).

### D-191

**AI model names in old migrations stay as history.** Applied migration files that mention an AI model stay unchanged as history (DB-7). New files and live code name no model; the model always comes from settings. Goes with D-96 and D-186. _(5 Dec 2026; Decided; rules: REL-11, DB-7, AI-19; [#717](https://github.com/singhdhruv525-source/Zella-AI/pull/717) (open))_

### D-192

**A staff reschedule gives the AI a new callback sequence.** When staff reschedule a callback whose 2 AI attempts are used up, it starts a new sequence: the attempts reset and the AI gets up to 2 more calls. Only an explicit staff reschedule does this, and it is audited. Goes with D-103. _(5 Dec 2026; Decided; rules: COM-4, COM-13, DB-13; [#286](https://github.com/singhdhruv525-source/Zella-AI/pull/286) (merged))_ Owner's words: "AI tries again" (5 Dec 2026).

### D-193

**Export file purge stays off until go-live.** The purge of ended business exports' stored files (`export_file_purge_live`) stays switched off because the product isn't live yet, and is turned on at go-live; it is on the go-live switch list in `docs/GO_LIVE.md`. Until then, an owner's export link made before a customer erasure keeps working up to its 7-day expiry (no longer: the emailed link stops at once, D-368; only the stored files wait for the purge). _(5 Dec 2026; Decided; rules: ARC-8, NN-3, PRV-4, PRV-5; [#700](https://github.com/singhdhruv525-source/Zella-AI/pull/700) (open))_ Owner's words: "its switched off bcz we are in production right now" (5 Dec 2026, meaning not yet live).

### D-194

**A PR is done only when CodeAnt finds no issues.** A pull request is done only when CodeAnt's latest answer after the last push finds no issues. Every P1 and P2 is fixed, or answered with a verified reason, before merge; there is no follow-up list. Goes with D-122, D-171 and D-189. _(5 Dec 2026; Decided; rules: REL-4, NN-5, QA-2, QA-4; working process)_ Owner's words: "Fix everything" (5 Dec 2026, answering "How should we decide a PR is done?").

### D-195

**D-103's data change also stops AI calls on used-up callbacks.** The owner's 5 Dec data-change approval for D-103 (DB-5) also covers turning automatic AI calls off on open callbacks that have already used all their attempts. A callback whose final attempt is in progress keeps its calls. Applying the file still needs the owner's approval of the deploy step (NN-4). _(5 Dec 2026; Decided; rules: DB-5, NN-4, COM-4; [#286](https://github.com/singhdhruv525-source/Zella-AI/pull/286) (merged))_

### D-196

**A cancelled business's automatic export: the link alone is enough.** For a cancelled business's automatic final export (D-176), the link alone is enough: the owner gets no fresh two step code. The link opens the Zella Voice page with one "Download your export" button, valid 7 days (24 hours since D-368), for one business and one export, stored as a hash, with each download audited (D-92). D-175's code applies only to an owner's own export request. _(5 Dec 2026; Decided; rules: PRV-3, SEC-16, SEC-20; being built (D-170))_

### D-197

**Keep the D4 final notice; retire only D5.** The D4 final notice email and its text message stay. They go out the day before Stripe's last automatic card retry, and only when automatic payment is on. Only D5 is retired. _(5 Dec 2026; Decided; rules: BIL-6, COM-3, PRV-6; [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open))_

### D-198

**One-time hand edit of the call intelligence workflow.** The hand edit of `n8n/workflows/zella-call-intelligence.json` in commit 74b4e116, which only removes an AI model name, is a one-time exception to AUT-6, because that workflow has no source file in `n8n/src`. The held follow-up is to give that workflow a source file. _(5 Dec 2026; Decided; rules: AUT-6, REL-11, REL-10; [#717](https://github.com/singhdhruv525-source/Zella-AI/pull/717) (open))_

### D-199

**"Send again" changes nothing unless emails are on at the last check.** "Send again" on a staff invitation re-dates it, counts the limits and writes an audit row only after the final "invitation emails on" check passes. A server-only step does this, called by staff-invite after that check, and zella_resend_invitation stops re-dating. So "Send again" while emails are off changes nothing, even if the switch turns off mid-press. Closes the gap in D-187. _(5 Dec 2026; Decided; rules: ARC-8, NN-3, UX-2, DB-13; [#704](https://github.com/singhdhruv525-source/Zella-AI/pull/704) (open))_

### D-200

**Unpaid pay-as-you-go usage never stops service on its own.** Unpaid pay-as-you-go usage alone never stops a business's service. Only not paying for the plan does (D-137). Unpaid usage gets the normal unpaid-invoice reminders. Payments question Q-8. _(5 Dec 2026; Decided; rules: BIL-5, BIL-6, P1; [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open))_

### D-201

**The renewal hour belongs to the new period.** When a business has paid its early bill, the renewal hour uses the new period and is never charged as overage. With automatic payment on, usage after the renewal moment is moved into the new period once Stripe confirms the payment. G-44 is a go-live blocker. Since D-218 the early bill is the early prepaid checkout. _(5 Dec 2026; Decided; rules: BIL-3, BIL-4; [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open) (design) and [#703](https://github.com/singhdhruv525-source/Zella-AI/pull/703) (open))_

### D-202

**Wording for an uncollectible plan bill.** An uncollectible plan bill shows "This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you." The owner's words are kept as given. What they commit Zella Voice to: support takes the contact and works through the bill with the business; they promise no outcome (no refund, write-off or restored service), in line with BRD-5. Since D-217, a paused business's way back is the prepaid checkout on its billing page, so this sentence is for a plan bill that can't be collected, with Contact support as the main action (D-207). Updated by D-220: a bill marked uncollectible comes back through the same Pay to resume checkout, with Contact support kept as a link, and Stripe is set never to mark bills uncollectible. _(5 Dec 2026; Decided (updated by D-220); rules: BIL-6, BRD-5, UX-10; [#702](https://github.com/singhdhruv525-source/Zella-AI/pull/702) (open))_

### D-203

**Revoke default function grants to anon and authenticated.** The fix that revokes supabase_admin's default function grants from anon and authenticated, and adds those grants to the version fingerprint, goes into the small pull request queue. Applying it to production needs its own approval. _(5 Dec 2026; Decided; rules: SEC-6, SEC-7, NN-4; queued as a small PR; not built yet)_

### D-204

**Entry-point authentication gaps fixed after the payment-stop series.** The gaps found by the entry-point authentication sweep are fixed as small pull requests after the payment-stop series. _(5 Dec 2026; Decided; rules: SEC-11, BE-1; queued after the payment-stop PRs)_

### D-205

**One Vapi assistant per business for outbound calls (G-45).** Outbound calls use one shared Vapi assistant and number today. The owner's plan is one personal Vapi assistant per business; the scope question is held until the current work is done. _(5 Dec 2026; Superseded by D-276 on 9 Dec 2026, which un-holds it and widens it to incoming calls too; rules: COM-11, TEN-11, AI-10; nothing built)_

### D-206

**Add-on packs can't be bought while paused.** While a business is paused for non-payment, the Buy button for add-on packs is hidden, with a line saying it comes back once service resumes (D-153, D-217). Add-ons can still be chosen inside the Pay to resume checkout (D-217). _(5 Dec 2026; Decided; rules: BIL-6, UX-1, UX-3; not built yet)_

### D-207

**Contact support from the payment alert.** A paused business's owner or admin gets a Contact support button in the payment alert, pre-filled "Billing: paused for payment". Since D-220 an uncollectible bill comes back through the Pay to resume checkout, which is the main action, with Contact support as a link. Superseded wording, before D-220: "the main action for an uncollectible bill". _(5 Dec 2026; Decided (updated by D-220); rules: BIL-6, UX-7, UX-10; not built yet)_

### D-208

**Sweep the remaining CRM pages before the payment stop is switched on.** The CRM pages not yet updated for the payment stop are swept in a follow-up pull request. The payment-stop switch (D-125) stays off until every page is swept; meanwhile those pages show a plain refusal ("Nothing was saved"). _(5 Dec 2026; Decided; rules: ARC-8, UX-1, UX-10; follow-up PR, not built yet)_

### D-209

**No customer texts or emails while paused.** While a business is paused for non-payment, Zella Voice refuses every customer-facing text and email, including a manual "Send again". Only what keeps opt-outs and consent right still goes (NN-8). A business that forwards its own number can still call or text from its own phone, outside Zella Voice. _(5 Dec 2026; Decided; rules: BIL-6, NN-8, COM-1; not built yet)_

### D-210

**No pack purchases or auto reload while paused.** While a business is paused for non-payment, the server refuses a standalone add-on pack purchase and auto reload. Zella Voice is prepaid, so the only payments are the two ways back: turning automatic payment back on (D-153) or the Pay to resume checkout, where add-ons can be chosen (D-217). Makes D-206 a server rule, not only a hidden button. Superseded wording, before D-217: "the only payments are the plan bill, or choosing and paying a plan". _(5 Dec 2026; Decided (updated by D-217); rules: BIL-6, NN-6, UX-3; not built yet)_

### D-211

**An invitation sent before the pause can still be accepted.** An invitation sent before the business was paused can still be accepted while it is paused, and the person joins with view-only access. New invitations stay refused (D-132, D-150). _(5 Dec 2026; Decided; rules: BIL-6, TEN-9; not built yet)_

### D-212

**Cancelling invitations and disconnecting integrations while paused.** While paused, cancelling a pending invitation and disconnecting a calendar or another integration are allowed. Adds to the list of actions D-124 and D-132 keep open. _(5 Dec 2026; Decided; rules: BIL-6, SEC-1; not built yet)_

### D-213

**The owner can change the fallback number while paused.** While paused, the business owner can change the fallback number, through one narrow control; it is the number callers reach during the stop (D-76). _(5 Dec 2026; Decided; rules: BIL-6, P1; not built yet)_

### D-214

**No early-bill promise in the Auto pay off dialog yet.** The Auto pay off dialog drops "Your bill is ready to pay 7 days before your renewal date" until the early bill (D-138) is built. Changed by D-218: what waits to be built is the early prepaid checkout, so the dialog names no early bill until that checkout exists. Replaced by the owner's final wording (8 Dec 2026, "but people can pay early as well"): the dialog keeps "You can pay for your next month from 7 days before your renewal date." ("your next year" on a yearly plan), and #702 merges and deploys only with or after the D-218 early checkout ("Pay for next month", the same prepaid checkout as D-217; owner, 8 Dec 2026), so the line never shows before paying early works. _(5 Dec 2026; Decided (changed by D-218; wording replaced 8 Dec 2026); rules: NN-11, BIZ-5, UX-2; [#702](https://github.com/singhdhruv525-source/Zella-AI/pull/702) (open))_

### D-215

**Social and review replies count as customer messages while paused.** Under D-209, replies to social messages and public review replies are customer messages, so Zella Voice refuses them while a business is paused for non-payment. _(5 Dec 2026; Decided; rules: BIL-6, NN-8; not built yet)_

### D-216

**Choosing a plan to resume while paused.** While paused for non-payment, the owner's billing page shows the plans. The owner chooses one and pays, and service resumes on the chosen plan. Current rule (with D-217): this is the Pay to resume checkout (Core, Nova, Apex and Custom, with add-ons chosen inside it), not paying an invoice; turning automatic payment back on is the other way back (D-153). Superseded wording, before D-217: "the three plans" and "the plan bill, or a chosen plan, are the only payments". _(5 Dec 2026; Decided (updated by D-217); rules: BIL-6, BIL-8; not built yet)_

### D-217

**A paused business resumes through a prepaid checkout.** A paused business resumes through a prepaid checkout on its billing page, not by paying an invoice. The checkout shows Core, Nova, Apex and Custom plus add-ons, with a running total. Paying resumes service at once on the chosen plan, a downgrade included (an exception to D-160 while paused). The payment emails link straight to the billing page. A standalone pack purchase stays refused while paused (D-210), but add-ons can be chosen inside the checkout. Updates D-210 and D-216. Designed by payments lead 2, as its own pull request after the payment-stop series. _(5 Dec 2026; Decided; rules: BIL-6, BIL-8, NN-9; its own PR after the payment-stop series; not built yet)_ Owner's words: "It's a prepaid service, so there will be no bill. The customer pays first, then the services run. If auto charge is not enabled, he goes to the billing option, or gets our email and clicks it, which takes him straight to the billing page. It shows all the plans and also the add-ons. He selects, the amount adds up accordingly, then he pays and services resume. At checkout the three plans are shown along with Custom, and he can choose add-ons and everything." (5 Dec 2026, as relayed by the main session).

### D-218

**The early bill is the same prepaid checkout.** With automatic payment off (and the business not paused), from 7 days before renewal the billing page offers the same prepaid checkout as D-217 (plans including Custom, plus add-ons, with a running total), and Zella Voice emails a link to it. Paying before the renewal date keeps service running on the chosen plan. There is no separate plan bill. Updates D-138. Changes D-137 (unpaid now means the checkout was not completed by the renewal date), D-143 (no early bill to void; the plan is chosen inside the checkout), D-144 (the early payment is the checkout) and D-214 (the dialog names no early bill until the checkout is built). _(5 Dec 2026; Decided; rules: BIL-6, BIL-8, NN-9; not built; payments PR)_

### D-219

**Paying to resume cancels the earlier failed charge.** When the owner pays to resume, the earlier failed charge is cancelled in the same step, so nobody is ever charged twice. _(6 Dec 2026; Decided; rules: BIL-3, BIL-4; not built; payments PR)_

### D-220

**An uncollectible bill comes back through Pay to resume.** A bill marked uncollectible comes back through the same Pay to resume checkout (D-217), and Contact support stays as a link. Stripe is set never to mark bills uncollectible; they stay past due. Updates D-202. _(6 Dec 2026; Decided; rules: BIL-6, BIL-3; not built; payments PR)_

### D-221

**No sidebar; all navigation on top.** No sidebar; all navigation is on top. The owner first asked for it on 2 Dec 2026 for pages with a second sidebar, recorded then as MA6 (REQ-ADM-23: no admin page has a second sidebar; the shared TopTabs shell), and reconfirmed it on 6 Dec 2026 for the CRM too. Clarified by D-226: "no sidebar" means no second sidebar inside pages; each app keeps its main menu. _(6 Dec 2026; Decided (clarified by D-226); rules: UX-15, ARC-7; TopTabs shell built for admin pages (REQ-ADM-23); CRM after the admin dashboard (D-148))_ Owner's words: "Can we do this where ever we have a side another sidevar shift that on top so we will get complete page" (2 Dec 2026); reconfirmed 6 Dec 2026.

### D-222

**Settings: one row of category tabs, pages in a dropdown.** In Settings (the CRM, and the admin unless the owner says otherwise), the category tabs stay in one top row, and a category's pages open in a dropdown under the selected tab, instead of a second row of tabs. Goes with D-221. Follow-up: the line "The business CRM is out of scope." under MA6 in `docs/DESIGN_SYSTEM.md` must change to match D-221 and D-222; that change ships in #683. _(6 Dec 2026; Decided (scope set by D-225); rules: UX-7, UX-15; DESIGN_SYSTEM follow-up in [#683](https://github.com/singhdhruv525-source/Zella-AI/pull/683) (open); not built yet)_ Owner's words: "the second top panel we can also go for dropdown option under that setiing a drop down box apper that will be simple and looks more clean" (6 Dec 2026).

### D-223

**No separate text for the C10 email.** C10, the "service stopped, plan bill unpaid" email for automatic payment off, gets no separate text message. REQ-BIL-28's "service paused" text is met by the payment stop's urgent alert (R12e, `sql/zella_payment_stop_notice.sql`), which already texts every owner and admin who turned on text alerts. The owner chose option (b) of three: (a) add C10 to the text copies; (b) no C10 text, the R12e alert covers it; (c) no text for a paused service. Relayed by the main session through payments lead 2; raised by CodeAnt on #689. _(6 Dec 2026; Decided; rules: BIL-6, COM-4, NN-11; [#689](https://github.com/singhdhruv525-source/Zella-AI/pull/689) (open) at 6e951236 (REQ-BIL-28 and the BILLING_EMAILS text section reworded there))_

### D-224

**Paused-for-payment screens and the Settings dropdown approved.** The owner approved the paused-for-payment screens and the Settings dropdown (D-222), with the instruction that the full screen team (D-149) works through the build and that the spacing issues are fixed. _(6 Dec 2026; Decided; rules: UX-13, UX-15, AGT-7; [#683](https://github.com/singhdhruv525-source/Zella-AI/pull/683) (open) and the payment-stop screens)_

### D-225

**The Settings dropdown applies to both apps.** The Settings dropdown (D-222) applies to both apps: the business app in #683, and the admin dashboard in its own pull request later. _(6 Dec 2026; Decided; rules: UX-15, ARC-7; [#683](https://github.com/singhdhruv525-source/Zella-AI/pull/683) (open) (business app); admin dashboard PR later)_

### D-226

**"No sidebar" means no second sidebar inside pages.** D-221 clarified: "no sidebar" means no second sidebar inside pages. Each app keeps its main menu: on the left on desktop, and the bottom bar on phones. _(6 Dec 2026; Decided; rules: UX-15, UX-21, UX-24; TopTabs shell (REQ-ADM-23); CRM after the admin dashboard (D-148))_

### D-227

**A mock-up the owner approves before every visible change.** Every visible change, words included, gets a mock-up that the owner approves before it is built. Screenshots of the real app don't replace the mock-up. Reconfirms D-149 and the agents' working rule 34. _(6 Dec 2026; Decided; rules: UX-1, AGT-7; working process)_

### D-228

**When the database checks the fallback number.** The database checks the fallback number when it matters. A draft owner invitation during setup is allowed without one; sending the owner invitation, any owner invitation on a live business, and going live are refused without a valid fallback number. Refines D-126 and D-131. _(6 Dec 2026; Decided; rules: NN-6, BIL-6, P1; [#681](https://github.com/singhdhruv525-source/Zella-AI/pull/681) (open))_

### D-229

**Written TEN-10 exception for export purge records.** A written exception to TEN-10: export_file_purges and business_export_jobs may have business_id set to null after the business is deleted, so its export files are still removed (PRV-4). Both tables are server only. _(6 Dec 2026; Decided; rules: TEN-10, PRV-4, SEC-7; the export file purge work (#700))_

### D-230

**A customer erasure never stops a business export in progress.** A customer erasure never stops or restarts a whole-business export that is being made. The export is marked; when it finishes it ends instead of becoming ready, so it is never emailed or opened, and the export file purge (#700) deletes its files. An export that is already ready still ends at once. Goes with D-139 and D-185. _(6 Dec 2026; Decided; rules: PRV-5, PRV-4, NN-11; [#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692) (open))_ Owner's words: "First task first means after sending export data it will be erased." (6 Dec 2026, as relayed by the main session).

### D-231

**Staff work only on items assigned to them personally.** Staff work on, update and close only the records and jobs assigned to them personally, not those assigned to their team. Narrows D-91 and the §27 matrix legend ("assigned to them or their team") for staff. _(6 Dec 2026; Decided; rules: TEN-9; [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open))_

### D-232

**Late details for an erased customer are thrown away.** Late details for a customer who has already been erased (from late writers such as a provider report arriving after the erasure) are thrown away automatically; nothing about that customer comes back. The owner chose this. Refines D-139. How it is built (#690, changed 23 Dec 2026 after review): a call that is not yet linked to anyone, from a number only that customer has, is thrown away with them: its number and words go, its later status event or report is ignored, and it is not charged. Before, such a call kept its words as an unknown caller's, and a late event could call the erased person back. A number two customers share is never guessed, and a new call after the erasure is a new caller's. _(6 Dec 2026; Decided; rules: PRV-5, NN-11; [#686](https://github.com/singhdhruv525-source/Zella-AI/pull/686) (open), [#690](https://github.com/singhdhruv525-source/Zella-AI/pull/690) (open), [#696](https://github.com/singhdhruv525-source/Zella-AI/pull/696) (open), [#698](https://github.com/singhdhruv525-source/Zella-AI/pull/698) (open))_

### D-233

**Port-out PIN: never kept readable; the owner hands it over.** Zella Voice never keeps the port-out PIN in a readable form. It emails the business owner the steps, and the owner gives the PIN to the new carrier. This is the main session's recommendation, which the owner asked for; it is applied unless the owner objects. Refines D-98. _(6 Dec 2026; Decided (applied unless the owner objects); rules: SEC-1, NN-1, COM-11; [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open))_

### D-234

**Number move consent counts only after the stop.** After a business stops a number move (D-93), consent for a new move counts only if it is given after the stop. This is the main session's safer default after the owner didn't follow the question; it is applied unless the owner objects. Refines D-93. Built: the admin form records consent to the minute, so consent counts only from the minute after the stop's own minute (`CONSENT_BEFORE_STOP`), and after a stop a consent time ahead of now is refused (`CONSENT_IN_FUTURE`), so that minute must really have come. _(6 Dec 2026; Decided (applied unless the owner objects); rules: COM-11, SEC-18; [#273](https://github.com/singhdhruv525-source/Zella-AI/pull/273) (open), `sql/zella_business_number_moves.sql` (not applied))_

### D-235

**Two customers sharing one phone each get their own callback.** When two customers share one phone number (a family phone), each gets a callback of their own. A request from one never rewrites or re-points the other's callback; a second request from the same customer still merges into theirs. _(6 Dec 2026; Decided; rules: TEN-4, TEN-5, AI-5; [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged), `sql/zella_callback_customer.sql`, not applied)_

### D-236

**An unknown caller's messages merge only when the same caller ID shows them.** Messages and callback requests from a caller who is not a known customer merge only when the same caller ID shows them. A number that was only said, or a request with no call, stays on its own (`callbacks.contact_unverified`). D-239 adds numbers staff typed in. _(6 Dec 2026; Decided; rules: TEN-4, AI-5; [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged))_

### D-237

**A lead form matching an existing customer makes a new lead and a duplicate review.** When a website or Meta lead form's typed phone or email matches an existing customer, the system never changes that customer. It makes a new lead with a duplicate review, and any consent is recorded only on the new lead. D-240, D-241 and D-243 add what happens until and after staff check; D-254 says when a form is held instead. _(6 Dec 2026; Decided; rules: TEN-4, COM-14, NN-8; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-238

**One-time backfill marks old unlinked callbacks unverified.** A one-time backfill marks live callbacks that have no customer, made before the D-235 and D-236 fix, as unverified when their caller ID differs from their number. It runs only with the owner's approval at deploy, with a backup first. _(6 Dec 2026; Decided; rules: DB-5, NN-4, NN-10; [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged), `sql/zella_callback_customer_backfill.sql`, not applied)_

### D-239

**A number staff typed into a callback counts as trusted.** A phone number that staff typed into a callback counts as trusted. A later call from that number by a caller who is not a known customer combines into the staff's callback. Extends D-236. _(6 Dec 2026; Decided; rules: TEN-4; [#725](https://github.com/singhdhruv525-source/Zella-AI/pull/725) (merged))_

### D-240

**No automatic contact for a matched lead-form lead until staff check.** A lead form that matches an existing customer gets no automatic call, text or callback until staff have checked the duplicate review. Goes with D-237. _(6 Dec 2026; Decided; rules: COM-14, P4, P5; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-241

**Lead-form consent is kept as evidence and counts only after staff confirm.** The consent given on such a form is saved as evidence on the lead. It takes effect only after staff confirm the review. D-243 says how. _(6 Dec 2026; Decided; rules: PRV-6, COM-1, COM-14; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-242

**Resolving an unknown reminder replans for the booking's current time.** When a reminder whose send result was lost (status unknown) is resolved, the booking's reminders are planned again for its current time. A booking moved in the meantime never gets an immediate stale text. The owner's words: "make sure this never happens". _(6 Dec 2026; Decided; rules: ARC-4, COM-15, COM-6; [#677](https://github.com/singhdhruv525-source/Zella-AI/pull/677) (merged), `sql/zella_reminder_unknown.sql`, not applied)_

### D-243

**Lead-form opt-in is recorded once a staff-or-above member confirms the match.** When a member allowed to resolve reviews (staff and up) confirms a lead-form match, the form's opt-in is recorded under the business's authority. It is still skipped when the person opted out or asked not to be contacted (`NN-8`). Refines D-241. D-254 (7 Dec 2026) keeps this per-channel skip for a partial opt-out and holds a form blocked on every channel it would use. The owner's words: "Yes, record it". _(6 Dec 2026; Decided; rules: PRV-6, NN-8, TEN-9; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-244

**After a lead-form match is confirmed, staff call.** A matched lead-form lead gets no automatic AI callback after staff resolve the review; staff call. Amended by the owner the same day: when the owner is the business's only active member, the AI calls after the match is confirmed (the system new-lead callback), within `COM-3` hours, `COM-4` limits, consent and opt-out. The owner's words: "Staff calls", then "if that business dont have staff so ai will do that" and "Owner is the only member". _(6 Dec 2026; Decided (amended the same day); rules: COM-3, COM-4, COM-14, NN-8; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-245

**Every text tells people how to stop.** Every text tells people how to stop. The owner said "Fix both ways": (1) saving any text template without a stop line is refused; (2) as a safety net, "Reply STOP to opt out." (its Spanish equivalent for Spanish) is added at send time to any text missing it. Scope: template texts always; typed Inbox replies at most once per conversation per day; team alert texts are exempt. Part (1) was replaced the next day by D-250: template saves are no longer refused. _(6 Dec 2026; Decided (save refusal replaced by D-250); rules: COM-7, NN-8, REQ-MSG-04; [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026))_

### D-246

**A Zella Voice admin may resolve a lead-form review through support.** A Zella Voice admin may resolve a lead-form review through support. No opt-in is recorded and no callback is made, and the action is audited. Not built yet: #726 refuses every non-member, and a support resolution path is follow-up work (`TEN-6`). _(6 Dec 2026; Decided (not built yet); rules: TEN-6, SEC-18, NN-8; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-247

**A customer merge never undoes an opt-out.** A customer merge never undoes an opt-out (`NN-8`). Any opt-out on either record stays in force on the kept record. _(6 Dec 2026; Decided; rules: NN-8, COM-1; [#728](https://github.com/singhdhruv525-source/Zella-AI/pull/728) (open))_

### D-248

**Staff words for lead-form tasks, notifications and alerts (Version A).** The owner chose Version A for #726's staff words:
- Task title "Return call requested: <name>"; task body "This customer asked to be called back through your website form. Please call them at your earliest convenience." When kept separate, it adds " The phone number they provided is in the notes." For Meta leads the body says "through your Facebook or Instagram lead form".
- Notification title "New callback request", body "A customer has requested a call back."
- Review notifications: title "New lead needs review"; match body "<name>'s details match an existing customer. Please review before contacting them."; held body "<name> previously asked not to be contacted. We have not reached out. Please review."
- Duplicate task "Possible duplicate: <name>" and held task "Review before contacting: <name>", each with a body; lead notes "Phone provided" and "Email provided" with their endings. The full text of these bodies and endings is on #726; this log does not repeat it.
- Zella Voice admin alerts "Callback could not be created" and "Unrecognized lead form source". A form from an unknown source is resolved, no task is made, and the team is alerted.

_(6 Dec 2026; Decided; rules: UX-9, UX-10, BRD-2; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-249

**One vault secret key for phone-derived hashes.** The owner chose "Add one secret key". #727's daily stop-line record and #726's held-lead key both use a keyed hash (HMAC) with one vault secret, which the owner enters once at deploy. One shared server-only helper serves both (`ARC-7`). If the key is missing, both fail safe: #727 always adds the stop line, and #726 stores a random token with no duplicate check. The owner enters the vault secret before #726 or #727 is applied. _(7 Dec 2026; Decided; rules: SEC-1, NN-2, PRV-7, ARC-7; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied), [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026), `sql/zella_contact_key.sql`)_

### D-250

**Only the exact standard stop line counts; it is added at send time if missing.** The owner chose "Add it automatically". The system no longer tries to detect a business's own STOP wording. A text counts as carrying the stop line only if it contains the exact standard line for its language, word for word. Otherwise the line is added at send time and in the preview. Template saves are not blocked for a missing line. Replaces the stop-wording detection approach and part (1) of D-245. _(7 Dec 2026; Decided; rules: COM-7, NN-8, REQ-MSG-04, REQ-MSG-06; [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026))_

### D-251

**Language follows the customer.** The owner's words: "Spanish English are not different, they are language model which ai can change according to the customer." Templates are not selected per language; sending and preview keep using the default template. No per-business language setting is built. The exact stop line in either language still counts (D-250). Clarified by the owner the same day: for any business, if a customer speaks Spanish anywhere (chat, call, message), the system adapts to that customer automatically. This conflicts with `AI-22` and the "languages" quantity in `BIL-8`; this log's pull request proposes the new rule text for the owner's approval. A proposed follow-up (not decided): remember each customer's language from their calls and texts, so the AI's replies and the added stop line match it; today #727 adds the English line when none is present. _(7 Dec 2026; Decided (rule change proposed); rules: AI-22, BIL-8, COM-7, COM-9; [#727](https://github.com/singhdhruv525-source/Zella-AI/pull/727) (merged; applied 7 Dec 2026) (its template default-locale part))_

### D-252

**Only voices that speak both English and Spanish are offered.** Under D-251, only voices that speak both English and Spanish are offered, so one voice switches language with the caller. A voice that speaks one language is not offered. The owner chose option (a) of the three this log listed for the voice question. The `AI-22` proposal in this log's pull request says so. No business needs moving: there are no businesses in production (owner, 7 Dec 2026). Production's approved voice catalog still lists six one-language Cartesia voices (`sql/zella_cartesia_voices.sql`, applied: Katie, Kiefer, Jacqueline and Blake in English; Daniela and Pedro in Spanish). Removing them is a catalog migration in the D-253 follow-up (a new migration with a tested rollback, the owner's approval and a backup: `DB-5`, `NN-4`); until it is applied, the follow-up's voice picker filter hides them. _(7 Dec 2026; Decided (rule change proposed); rules: AI-22, AI-19, DB-5; not built)_

### D-253

**Retire the per-business language setting built before D-251.** The per-business language setting built before D-251 is retired: `sql/zella_admin_languages.sql`, the plan `languages` limit, the plan step's languages field and the M24 email. The decision as relayed said none of them is applied; the repository shows two of them are. Applied in production: `sql/zella_plan_languages.sql` (5 Nov 2026; the plan's `limits.languages` check, `docs/PRODUCTION_APPLY_2026-11-05.md`) and `sql/zella_admin_languages.sql` (in production's migration log, checked read only 28 Nov 2026; `sql/MANIFEST`), with `owner-provision-business` redeployed on 25 Nov 2026. Not applied: `sql/zella_plan_limits_closed.sql` (also reads the plan's languages), `sql/zella_plan_step_guard.sql` (the plan step's languages) and `sql/zella_email_must.sql` (M24). The plan step's languages field is in `web/src/PlanStep.jsx`; the web app is not hosted yet. Retiring the applied parts needs a new migration, never an edit of an applied file (`DB-7`), with a tested rollback, run on an isolated copy first, then the owner's approval and a backup before it is applied (`DB-5`, `NN-4`, `NN-10`), and the owner's approval to redeploy `owner-provision-business`. The files not yet applied are changed in the follow-up pull request before they are applied. Screen changes need an owner-approved mock-up first (D-227). The docs mark each of these "to retire (D-253)". _(7 Dec 2026; Decided (not built yet); rules: AI-22, BIL-8, DB-5, DB-7, NN-4, NN-10; follow-up pull request, not started)_

### D-254

**A lead form is held when its typed details are blocked on every channel it would use, or anyone matching has do-not-contact.** A website or Meta lead form is held when the typed details are blocked on every channel the form would use (its consent channels, plus calls if it asks for a callback), or when anyone matching has do-not-contact. A held form keeps no details and gets no review, consent or callback. A partial opt-out keeps the normal review path, with D-243's per-channel skip at confirmation. Detail (a ruling from the owner's approved wording): with no current customer match and a partial opt-out, the form proceeds but skips each blocked channel's opt-in and a blocked callback; a form using no channel is held only for do-not-contact. Refines D-237, D-240 and D-243. _(7 Dec 2026; Decided; rules: NN-8, COM-1, COM-14; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-255

**The staff note when a form's callback is skipped because calls are blocked.** When a form's callback is skipped because calls are blocked, the staff note uses professional wording: "This customer previously asked not to be called, so we have not called them." It matches D-248's style. _(7 Dec 2026; Decided; rules: UX-10, BRD-2, NN-8; [#726](https://github.com/singhdhruv525-source/Zella-AI/pull/726) (merged, not applied))_

### D-256

**Deploy order A: #678, then #725, now.** The owner chose deploy order A: ship #678 (`sql/zella_message_caller_match.sql`) and then #725 (`sql/zella_callback_customer.sql`) now. #235 (`sql/zella_tool_policy_shared.sql`) and `sql/zella_emergency_alert_email.sql` are rebuilt later, in follow-up pull requests, on top of #678 and #725 (production's `zella_ai_voice` is now `cf2dacc9d7958f11191ad1307821428c`, from the 725-2 deploy evidence): their version guards must expect the definitions now in production, or they stop with `VERSION_MISMATCH`. #235's file has two stale guards: `zella_ai_voice` (expects `923639e6`, production's is `cf2dacc9`) and `zella_create_callback` (accepts `f9221c13` or `d64861c5`, production's is `da0bf254`). Both files were applied to production on 7 Dec 2026, each with its own owner approval (cards 725-1 and 725-2); see `docs/admin/DEPLOY_ORDER.md` and `docs/SCHEMA_STATUS.md`. The two rebuilds are #733 (`sql/zella_tool_policy_shared.sql`) and #734 (`sql/zella_emergency_alert_email.sql`), both merged 8 Dec 2026, not applied; neither can be deployed until the AI evaluation set exists (`AI-15`, `AI-16`), and none exists yet. _(7 Dec 2026; Decided (applied); rules: NN-4, DEC-1, DB-14; #678 and #725 (merged), applied 7 Dec 2026)_

### D-257

**Skip #725's one-time callback backfill while production has 0 callbacks.** If production still has 0 callbacks right before the deploy, #725's one-time backfill (`sql/zella_callback_customer_backfill.sql`) is skipped; if any exist, the owner is asked first. At the deploy, production had 0 callbacks (checked read only at 18:31:51 UTC on 7 Dec 2026), so the backfill was skipped and nothing was run. Refines D-238. _(7 Dec 2026; Decided (applied: backfill skipped); rules: DB-5, NN-4; #725 (merged))_

### D-258

**Rebuild the files that refuse after #678, #725 and #727.** Production has #678 (`sql/zella_message_caller_match.sql`) and #725 (`sql/zella_callback_customer.sql`), and #727 (`sql/zella_contact_key.sql`, `sql/zella_sms_stop_line.sql`) is merged and deploys next. Merged files that are not applied yet and now refuse with `VERSION_MISMATCH` are rebuilt so they apply on top of those changes, each in its own pull request from main: `sql/zella_live_switches.sql`, `sql/zella_contact_window.sql` and `sql/zella_texting_sender.sql` on #727, and `sql/zella_tool_policy_shared.sql` (#235) and `sql/zella_emergency_alert_email.sql` on #678 and #725. Each guard accepts the new versions as exact pairs, keeps the versions it accepted before, and keeps the earlier changes' behavior (#727's stop line, #725's callback key, #678's caller match), proven by behavior tests. _(7 Dec 2026; Decided; rules: DB-3, DB-4, DB-7, NN-10, REL-5; rebuild pull requests #730 to #734, merged 8 Dec 2026, not applied)_

7 Dec 2026, found after D-258 and covered by D-258, confirmed by the owner on 8 Dec 2026: zella_texting_range_guard.sql (rebuild PR #736, merged, not applied) and zella_callback_call_tenant_fk.sql (rebuild PR #737, merged, not applied). zella_callback_call_tenant_fk.sql is the F-01 tenant fix (`TEN-5`); before #737 its guard accepted `zella_create_callback` only as `f9221c13`, `d64861c5`, `0e45263a` or `dc595ffe`, and production's is `da0bf254` since #725; the merged file also accepts #725's versions.

### D-259

**A merged-away customer is read only on the profile screen.** On the customer profile, a customer that was merged into another one is read only. A clear note at the top says "This customer was merged into <kept customer name>", with an Open link to the kept customer; the fields are shown disabled or as text, and Save is hidden. Staff make changes on the kept customer. Why: `web/src/BusinessProfile.jsx` saves all four contact flags on every save, so saving a merged-away customer re-asserts its opt-outs on the kept customer (D-247), and unticking one is refused. A mock-up at 1440 and 390 wide comes first (D-227); the build waits for the owner's approval of it. Implementation note (CodeAnt and the backend review on #729): `zella_merge_customers` leaves a merged-away customer with status `archived`, the same as an ordinary archived customer, and writes `metadata.merged_into`, which members can also write before #728 is applied. So the screen must decide "merged away" with `zella_customer_merged_away`, which reads the merge ledger `zella_customer_merges` (`sql/zella_merge_keeps_opt_out.sql`, #728, applied first), and never by `status` or `merged_into` alone. _(8 Dec 2026; Decided, not built; rules: NN-8, D-227, D-247; mock-up, then its own pull request)_

### D-260

**Card details: the receptionist tells the caller in the language of the call, not in a fixed English sentence.** The owner approved this rule text, as written: "If a caller starts to give card or bank details, stop them politely straight away. In the language you are speaking with them, tell them not to share card or bank details with you, and that the business will send them a secure payment link or a member of staff will follow up." It replaces the fixed English sentence in `sql/zella_no_card_details.sql`, which clashed with following the caller's language (D-251). Everything else about the rule keeps its strength (`AI-25`, `NN-9`): never ask for, read back, write down or save card numbers, security codes or bank details; then offer a follow up request; it is the last section of `zella_brain_prompt` (only `zella_assistant_config`'s LANGUAGES section, which says which language to speak, follows it for a business with more than one language), and no business, notice or caller changes it. The file is not applied anywhere, so it is changed in place (`DB-7` covers applied files only); its guard no longer accepts the first draft. It lands in #288, which also keeps sql/zella_ai_dates.sql's TODAY section (CodeAnt on #288: the quoted English sentence conflicted with the multilingual prompt `zella_assistant_config` appends); new md5s `cec707461fa93e47403eb675bf923884` on production's version and `7d53e51d827b848bf82e76046ba1be03` on ai dates'. _(8 Dec 2026; Decided; rules: AI-25, NN-9, DB-3, DB-4, DB-7; pull request #288, built, not applied)_

### D-261

**Merges made before #728 keep their opt-outs too, through a one-time backfill.** Production's customer merge moved the dropped record's consent rows onto the kept customer with their original dates and carried no opt-out, so a merge made before #728 can still leave a merged customer contactable (CodeAnt on #728, thread 4836152514). The owner chose to fix those earlier merges as proposed: a separate one-time file, `sql/zella_merge_opt_out_backfill.sql`, applied only with the owner's approval on its own deploy card, after a backup; version guarded, safe to run twice, bounded locks, and an exact rollback that removes only the rows it added (found by its marker) and restores the marks it changed. For each earlier merge it carries one opt-out onto the kept customer, dated at the merge, where either record's latest state at the merge was an opt-out and nothing was recorded after the merge, and it marks the dropped record's moved opt-ins dated after the merge so they never count, exactly as #728's merge now does. It never touches another business. Its known limits are documented, and each one fails open, missing an opt-out (an opt-out on the dropped record's number or address alone, where the merge cleared it; the kept record's own opt-in dated after the merge; chains of earlier merges). A read-only count, `sql/checks/merge_opt_out_backfill_count.sql`, sizes it first; it is run on production only when the owner approves. _(8 Dec 2026; Decided; rules: NN-8, DB-5, NN-4, NN-10; applies D-247; [#728](https://github.com/singhdhruv525-source/Zella-AI/pull/728) (open))_

### D-262

**Screen work after the open pull requests: the admin settings first, then the CRM and dashboard screens.** The owner, on 8 Dec 2026, on screen work: (1) After every open pull request is closed, the whole build team of five reviews the CRM and dashboard screens and updates their design. The team follows `docs/DESIGN_SYSTEM.md`, makes a mock-up first (D-227), and uses the design plugins: design-critique, design-system, ux-copy, accessibility-review, frontend-design and unslop. (2) Before the CRM work comes the admin dashboard settings. In the owner's words, they "don't look like actual settings". A settings specialist reviews them now, read only, and proposes what to remove, move, reword or add, according to Zella Voice's features, with mock-ups for the owner's approval. Building follows the owner's approval and the open pull requests closing. _(8 Dec 2026; Decided; rules: D-227, `docs/DESIGN_SYSTEM.md`; not started)_

### D-263

**The owner's answers on the admin dashboard settings review (8 Dec 2026).** The settings specialist's review (D-262) asked the owner a set of questions; the answers:

1. **Automatic data deletion:** turning it on needs both owners, like every other live switch.
2. **Legal documents:** publishing needs a second person to approve. The same admin can't be both reviewer and publisher.
3. **Plan prices:** they change only through the owner's price list. Price editing is removed from admin Settings for billing admins.
4. **Industry configuration, and Modules and features:** both stay in the main admin menu.
5. **Payment grace days:** in the owner's words, "the grace period only be given when business will reach to zella voice". There is no automatic grace once the payment stop is on; grace is given only when the business contacts Zella Voice, as a manual grant. How this maps onto the existing grace-days setting: to confirm in the build plan.
6. **Sender identity:** in the owner's words, "when any business receive any text or email that should be from zella voice but when customer receive any email or text messages that should be from that businesses email and phone number". Messages to a business come from Zella Voice's sender; messages to a business's customers come from that business's own phone number and email. Current status (the specialist's code check, 8 Dec 2026): messages to businesses already come from Zella Voice; customer texts from the business's own number and customer email from the business's own domain or mailbox are built but not applied; production still uses one shared number for customer texts, and nothing is sent today because texting is off.
7. **Email to customers before the business connects its own email:** "Don't send until connected". No fallback from a Zella Voice address. This supersedes the fallback in D-19 and in `docs/ARCHITECTURE.md` §14.4 (before connection and at a mailbox's daily cap); the built fallback in `zella_prepare_email` (`sql/zella_business_email_send.sql`, not applied) is to be removed in the build, and what happens at a mailbox's daily cap instead is to be settled in the build plan. Production's own `zella_prepare_email` (the baseline version, `sql/baseline/05_functions_3.sql` line 1906, as replaced by the applied `sql/zella_caller_verification.sql`, line 887) already prepares customer email from the platform setting `email_from_address` (`no-reply@zellavoice.com`, Zella Voice's sender), with Reply-To the business's inbound or own address; nothing goes out today only because `email_live` is off. So production's version must also be changed to follow D-263 before `email_live` is switched on, or customer email would go out from a Zella Voice address (tenant review on #729).
8. **Texts to customers when the business has no approved number:** skipped, and the owner is told, in one clear notice, not one per text.
9. **Manual grace:** needs a request from the business and the admin's reason. Both owners are alerted when someone other than an owner gave it.
10. **Zella Voice's own sender number and email** (used for messages to businesses): changing them needs both owners.

Not decided: whether the admin team page moves into Settings (the owner skipped that question). Still pending: the owner's approval of the admin mock-ups. _(8 Dec 2026; Decided; rules: D-227, D-262, `NN-4`, `NN-8`; not built)_

### D-264

**Exports holding an erased customer are deleted first, and export download links work for 24 hours.** When a customer is erased, every business export that includes them is ended (D-139 follow-up 2) and its stored files are deleted ahead of the routine clean up: on the export file purge worker's next timed run, first in its batch (nothing in the repository sets how often that job runs; every 5 minutes is recommended). A download link issued before stops working once its files are deleted. The owner asked for "at once"; the database does not wake the worker itself (that needs a database call to the worker with its address and a key, an owner decision), so the time is that of the worker's next run. This deletion runs only while the switch `export_file_purge_live` is on; turning it on needs the owner's approval. A download link for a business export works for 24 hours after it is made (it was 7 days); the export itself is still kept for 7 days, so the person can ask for fresh links while it exists (ruling recorded with the decision). A link never outlives its export. _(8 Dec 2026; Decided; rules: PRV-4, PRV-5, NN-3, ARC-8; [#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692) (open, ends the export), [#700](https://github.com/singhdhruv525-source/Zella-AI/pull/700) (open, the deletion))_

The emailed link (23 Dec 2026): the owner answered how long it lasts and what an erasure does to it, D-368. The link itself is #269's (not
merged). Zella Voice staff can make no link once #258 is deployed (D-84, D-88).

### D-265

**Start building the lock sweep now.** The owner, on 8 Dec 2026: "start building" the lock sweep. The lock sweep adds the `zella_schema_change` lock to every pending file whose apply or rollback the release rehearsal flags (HANDOFF build list 1; 112 of the 157 pending files on 8 Dec 2026, by the deploy plan's count). It starts now instead of after the open pull requests close, so this one item no longer waits for the "close the open pull requests first" order of the 8 Dec build list (HANDOFF). The branch `claude/lock-sweep` is being built; not pushed yet (not on the remote, checked 8 Dec 2026). Changing a pending file this way is allowed because none of them is applied (`DB-7` covers applied files only); each still goes through the whole team and is applied only on its own deploy card (`NN-4`). Being built; not applied. _(8 Dec 2026; Decided (being built); rules: DB-3, DB-7, REL-5, NN-4; branch `claude/lock-sweep`)_

Status (20 Dec 2026): #742 was closed by the owner, because most of its files are applied now and an applied file is never edited. The 4 files still pending without the lock got it in #875.

### D-266

**One dedicated deploy agent plans the deploy.** The owner, on 8 Dec 2026, asked for one dedicated deploy agent to plan the deploy of every merged, unapplied file. Done the same day, on isolated copies only; nothing touched production. Its result: 157 pending files, 16 READY (13 cards), 9 needing the owner's decision (cards D1 to D6) and 132 BLOCKED (112 of them by the lock sweep, D-265), with two checks before any card: the Postgres 17 check on an isolated copy (card P17; not run when the plan was written, for want of a Postgres 17 binary, then done later on 8 Dec 2026 before card 01: Postgres 17.12 gave the same results as 16 for every card file, `docs/archive/admin/handoff/deploy-8dec/cards/P17-postgres17.md`) and a read-only look at production (card 0). Every card needs the owner's approval of that exact step (`NN-4`, `DEC-1`); no card turns a live switch on. The plan is held by the coordinator and is not in the repository yet. The problems it found are in `docs/archive/admin/handoff/FOLLOWUPS.md` ("Deploy plan, 8 Dec 2026"). Extends the 7 Dec instruction to have one deploy agent (`docs/MEMORY.md` §1). _(8 Dec 2026; Decided (done, a plan only); rules: NN-4, DEC-1, DB-14; no pull request)_

### D-267

**Google reviews: only the 200 most recently updated at first connection.** The owner, on 8 Dec 2026 (relayed by the coordinator): when a business first connects its Google profile, Zella Voice imports only the 200 most recently updated reviews, and the others are never imported. As built on #270's branch `claude/google-profile-sign-in-worker` (open, not merged, not live; these files and `MAX_PAGES` are not on main yet): Google is asked for reviews ordered by `updateTime`, newest first (`orderBy=updateTime desc`, `pageSize=50`, in `n8n/src/review-fetch-plan.js`), with at most 4 pages of 50 (`n8n/src/review-fetch-read.js`, `MAX_PAGES = 4`), and each later fetch stops at reviews already read. So an old review edited recently can take one of the 200 places from a newer review that was never edited; the saved review date (`reviewed_at`) is still the review's `createTime` (CodeAnt on #741). How new reviews are picked up after that is D-268. Adds to D-87 and D-90. Reviews stay off (`reviews_live`). _(8 Dec 2026; Decided; rules: ARC-8, NN-3; [#270](https://github.com/singhdhruv525-source/Zella-AI/pull/270) (open))_

### D-270

**Any new link on a staff member's assigned work counts as giving access to private details.** A staff member can't add a link from their own assigned work to another record, even one with nothing private in it yet, because a private file or value added to that record later would reach them through the link. They also can't change the date of linked work or reopen it. Only an owner, admin or manager does that. Staff still edit, close and unlink their own work and give it a date. The owner's words: "Accept stricter rule" (CodeAnt Critical on #255). _(9 Dec 2026; Decided; rules: TEN-9, PRV-3, SEC-9; narrows D-91's private-details part; [#255](https://github.com/singhdhruv525-source/Zella-AI/pull/255) (open), `sql/zella_private_record_access.sql`)_

### D-272

**Cancel move, alert admin.** When a number move is completed and the business getting the number was canceled or paused (suspended) after the move was approved, the move is canceled instead and the number stays with the business it belongs to, unchanged. Both businesses get an audit row (`telephony.number_move_cancelled`; the losing business's row never says why, `TEN-8`), and an admin gets a platform alert (`number_move_destination_closed`) asking them to check with both businesses before preparing a new move. The admin page says "Not moved. The business getting the number is paused or canceled, so the move was canceled and the number stays where it is." (toast wording A, chosen by the coordinator on 9 Dec 2026 from approved phrases; admin only). The owner's words: "Cancel move, alert admin". Raised by a CodeAnt nitpick on #607 (the move guard accepted such a destination). _(9 Dec 2026; Decided; rules: TEN-5, TEN-8, TEN-11, NN-6, DB-3; [#607](https://github.com/singhdhruv525-source/Zella-AI/pull/607) (open), `sql/zella_number_move_closed_destination.sql`)_

### D-273

**Same number can't be used.** A Zella Voice number that belongs to any business can never be saved as a fallback number, on any business: not while the business that owns it is suspended, canceled or frozen for an account deletion, and not while the number is paused (the call gate skips those numbers, so before this ruling such a save passed). The database refuses it for every writer (`FALLBACK_LOOPS`); the admin and the owner are told in plain words that it is a Zella Voice number and that calls sent there would come straight back. A clash saved before the ruling never makes "Keep my account" fail: the deletion is canceled and the account kept, the business stays paused, and a platform alert (`business_deletion_kept_paused`) asks an admin to change the other business's fallback number and then reactivate it. The deletion freeze is recognised by its own marker (`business_deletion_requests.froze_suspended_at`), never by the suspension's words (reviewer P3 on #681). The owner's words: "Same number cant use". Raised by the reviewer on #681 (a frozen business's number saved as another's fallback made "Keep my account" fail). _(9 Dec 2026; Decided; rules: NN-6, NN-11, ARC-7, DB-3; [#681](https://github.com/singhdhruv525-source/Zella-AI/pull/681) (open), `sql/zella_fallback_number_required.sql`)_

### D-277

**Plan limits v1 against price list v11 (owner, 9 Dec 2026).** Comparing the owner's "Plan limits v1, 6 Dec 2026" with
the live price list v11 (`sql/zella_pricing_v11.sql`, applied 9 Dec 2026), the owner **keeps v11** for the Apex price
and minutes ($1,099 a month, $10,990 a year, 1,750 minutes), rollover (minutes only, every plan, at most 40 / 120 / 350),
Nova's single automations (D-69) and the Custom threshold (10 users and 4 locations or 3,000 minutes), and **changes
two things**. Owner's words: "3,6 update it no limit".
(3) **Minute packs on Nova and Apex: no limit** on the minutes added from packs each month (v11 capped them at 1,500 and
3,000, L3); Core keeps 2 packs and 500 pack minutes a month. Built as the price list v12, v11 with this change
(`sql/zella_pricing_v12.sql`; since 15 Dec 2026 v12 also carries D-313's two way AI texting add-on).
(6) **Spend cap: the business owner raises their own monthly spend cap in the dashboard, with no maximum.** The owner
confirmed "Owner raises, no maximum". The plan defaults stay $100 / $300 / $600 as the starting value; only the active
business owner (not admin, manager, staff or viewer) changes it, to any amount from $0, with the warning "Charges above
your plan are billed up to this amount each month.", audited with who, the old and the new value; a Zella Voice owner
keeps the ability to set it; the $100,000 platform maximum (and the $1,000,000 one on the pay as you go limit) is
removed. The owner confirmed the pay as you go limit too: "Both no maximum" (9 Dec 2026), knowing that pay as you go
is a separate limit, so charges above the plan can exceed the spend cap through it. Built in `sql/zella_spend_cap_owner.sql` and Settings, Billing and subscription, Spend cap.
Supersedes [D-106](#d-106) for the spend cap, and v11's pack minute caps (L3, "Pricing (2 Dec 2026)") for Nova and Apex.
_(9 Dec 2026; Decided; rules: BIL-1, BIL-5, BIL-8, TEN-9, DB-13; [#758](https://github.com/singhdhruv525-source/Zella-AI/pull/758) (open))_

### D-275

**"Fix the files (Recommended)"** (owner, 9 Dec 2026). Nearly every pull request appended to the same lines of
`docs/admin/deploy-order.txt`, `docs/admin/DEPLOY_ORDER.md`, `docs/SCHEMA_STATUS.md` and `docs/MEMORY.md`, so each
merge made every other open pull request conflict. Each change now has its own file: `docs/admin/deploy-order.d/`
(the order, assembled by `scripts/deploy_order.mjs`), `docs/admin/deploy-steps/`, `docs/schema-status.d/` and
`docs/memory.d/`. Rules unchanged; CLAUDE.md's "Keep them true" describes the folders.

### D-276

**Every business gets its own dedicated receptionist: an own saved Vapi assistant.** The owner, on 9 Dec 2026: "every business will get there personal receptionist which will be dedicated for that business", choosing the option "Own saved assistant". Each business gets its own permanent Vapi assistant, created when it goes live and used for both its incoming and its outgoing calls on its own number; it updates automatically whenever the business publishes new receptionist settings, and it is removed if the business is closed. Un-holds and widens D-205 (outgoing only) to incoming calls too, and ends the shared outgoing assistant and number (G-45, `COM-11`). The design, with its open questions for the owner (when to create it, keeping `assistant-request` and answering with the saved id, repairing hand edits, when to delete, holding outgoing calls while it is out of date, the number's Vapi fallback, the evaluation set), is `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md`. Added the same day: "also every business will have their own knowledge base"; each business already has its own knowledge base in Zella Voice (§16), and the spec (§5.5) recommends its assistant keeps reading it live through the tenant-checked `search_knowledge` tool rather than copying it into a Vapi knowledge base (owner to confirm, K1 to K3). It changes `AI-10` ("assembled per call from live settings") and REQ-VOX-ISO-02; the owner approved the new wording the same day (see below). The owner answered the spec's twelve questions on 9 Dec 2026: "Accept all recommended" (create when ready for the go-live test call; keep `assistant-request` and answer with the saved id; repair hand edits at Vapi and alert; delete at cancellation; hold outgoing calls while out of date; each number's Vapi fallback to the business's fallback number as a later step; one Vapi key; Vapi dashboard access for the two owners only; one switch with a pilot list; the evaluation runner first; knowledge kept in Zella Voice, read live, with the topic titles sent per call; the CRM Knowledge base's approved answers as the only facts, AI drafting a helper). Also added: "plus there is a capping of knowledge base according to different plans": the plan's `knowledge_words` (price list v11: Core 5,000, Nova 20,000, Apex 50,000, Custom from its contract), not enforced anywhere today, is to be counted on approved and published answers and refused at approval, never deleting what is published (spec §5.6). The owner then answered, also on 9 Dec 2026, "Accept all (Recommended)" on the knowledge cap's questions and on the rule wording: a Custom business with no contract value yet gets 50,000 words plus an admin alert (C-1); the title, question and answer all count (C-2); services, hours and prices kept in Settings don't count (C-3); and the new `AI-10` and REQ-VOX-ISO-02 wording, now in `ZELLA_VOICE_RULES.md` and `docs/ARCHITECTURE.md` §6.7. Nothing is built, applied, deployed or switched on; every step (a new live switch `dedicated_receptionist_live`, off; the first saved assistant on one test business; the backfill; outgoing calls) needs the owner's approval for that step (`NN-3`, `NN-4`). _(9 Dec 2026; Decided (design only, not built); rules: COM-11, TEN-8, TEN-11, AI-10, AI-15, ARC-4, ARC-8, VEN-5, PRV-8; supersedes D-205; `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md`)_

Knowledge approvals (owner, 9 Dec 2026, on the knowledge cap, #761): "Owner/admin/manager only". Staff can draft and
suggest knowledge answers, but only an owner, admin or manager approves them (puts them where the receptionist reads
them); a viewer reads. Enforced by the database (`sql/zella_knowledge_cap.sql`) and the Knowledge base page
(`web/src/knowledgeRoles.js`); before it, any member who wasn't a viewer could approve.

### D-278

**Nova gets the web CRM.** Nova businesses get the web CRM dashboard as well as the app, like Apex and Custom. Only Core is app only: once `sql/zella_web_crm_gate.sql` is applied the server decides it and the web client refuses Core, but the server does not yet enforce it on other clients (D-307). This changes D-77 (4 Dec 2026). The server block (a plan capability such as `web_crm`) was not built then; it is built since 15 Dec 2026 (D-307, built, not applied): Decided by the server, refused by the web client, not yet enforced on the server; full enforcement comes with the app (option 2). Nothing in production changes until it is applied. D-78 now asks when web access ends on a downgrade to Core. Owner's words: "Let nove also have app or crm both" (10 Dec 2026); reconfirmed: "nove includes both crm and app" (15 Dec 2026). _(10 Dec 2026, reconfirmed 15 Dec 2026; Decided; rules: NN-6, UX-3; ARCHITECTURE REQ-MOB-01a)_

### D-279

**"#742 first (Recommended)"** (owner, 12 Dec 2026). The 16 held database files fixed on 12 Dec (branch
`claude/held-db-fixes`) had a release rehearsal with 69 checks passed and 0 failed, but its result was FAILED for 14
lock findings: 7 of them did not take the shared `zella_schema_change` lock first, and the open lock sweep #742 adds it to exactly those 7. Order:
#742 is reviewed and merged first; the 16 are then rebuilt on it, rehearsed again, and only then handed to the owner
as paste-in parts, one approval per part (`NN-4`, `DEC-1`). Not chosen: deploying the 16 now (as on 9 Dec), which
would have made #742 drop its changes to the 7 (`DB-7`).
Carried out (12 Dec 2026): the lock was added to those 7 files and their rollbacks in #776 itself (#742's exact lines,
after CodeAnt flagged the missing lock on #776), so every file of the set goes in with the lock without waiting for
#742; #742 drops its changes to these 7 when it is updated. The rehearsal after it: RESULT: PASSED (69 checks
passed, 0 failed, 0 lock findings).

### D-280

**"Practice on production"** (owner, 12 Dec 2026, when the owner said the Stripe account is ready). The Stripe sandbox
proofs (`docs/PAYMENTS_ARCHITECTURE.md` §16.8) run on the production project with Stripe test keys, not on a separate
staging project (§14 step 3 and §16.7 assumed staging; there is none today). Conditions, so a test can never reach a
real business: payments stay off for every real business; the proofs use one made-up test business only; the test
keys and the sandbox webhook are removed before any live key is set. Each production step (secrets entered by the
owner, edge function deploys, the webhook, `zella_payments_switch`) needs the owner's approval of that exact step
(`NN-3`, `NN-4`, `DEC-1`). Not chosen: a staging project (safer, a monthly cost). Found the same day: once the 16 files
of #776 are applied, `billing-api`, `billing-webhook` and `billing-worker` have every database function they call
(35, 18 and 19 calls, by name).

### D-281

**shadcn and the shadcn UI Kit** (owner, 13 Dec 2026: "use our design rule but shadcn plus design skill", "admin
first", "start"; then "I want you to use shadcn ui kit, I have taken premium of that" and "complete remodel according
to shadcn ui kit"). New admin and CRM pages are built with shadcn/ui and the owner's shadcn UI Kit (shadcnuikit.com),
styled only by the Zella Voice tokens through one bridge file, in the approved Zella Voice look. Trade-off (`ARC-10`):
adds Tailwind CSS 4 and the shadcn parts (one more styling system while older pages keep their CSS) in exchange for a
complete, maintained component set and the kit's ready-made dashboards. Packages approved by the owner: tailwindcss
and @tailwindcss/vite 4.3.5, clsx 2.1.1, tailwind-merge 3.7.0, radix-ui 1.8.1, sonner 2.0.8, class-variance-authority
0.7.1, tw-animate-css 1.4.0; for the kit: recharts 3.11.2, @tanstack/react-table 9.3.1, react-day-picker 10.0.2,
date-fns 4.4.0, cmdk 1.1.1, vaul 1.1.2. Not taken from the kit: lucide-react (Material Symbols stay, `UX-15`),
next-themes and the theme customizer (the Appearance setting already chooses the look), its `cn` package, maps and
flags. Other choices the owner made that day: settings as one row of category tabs with the category's pages in a
dropdown (D-222, D-225, now to be built); industry words in American English (Color cards, Enrollments, Counselors,
Travelers), a reviewed database change still to write.

### D-282

**"Fully the kit's look"** (owner, 13 Dec 2026, asked to "rebuild the Zella Voice design rule according to shadcn ui
kit"; chosen over "kit look, our brand on top" and "keep our look, kit layouts"). The default Zella Voice look becomes
the owner's shadcn UI Kit look: white, near black and grey, Geist, 10px corners, flat cards, measured from the kit's
live CRM dashboard (`docs/DESIGN_SYSTEM.md`, "The Zella Voice look is the shadcn UI Kit look"). Kept: the Zella Voice
name and logo, industry colours, Classic and Glass as other looks. Changed from the kit only where the rulebook requires
(UX-16 to UX-19): secondary text, control lines, focus ring and danger text are darker. Every admin and CRM page that reads
the tokens follows, old pages included, so both apps move to the kit look at once; sign-in and public link pages keep
the standard (Classic) tokens. Replaces the paper, midnight and coral look
of the 1 Dec admin redesign.

### D-283

**Moodboard approved: the Zella Voice palette on the kit** (owner, 13 Dec 2026: "just use zella voice palette",
"both", then "start building" after the moodboard `docs/superpowers/specs/moodboard-kit-zella.html`). Replaces D-282's
neutral colours. The look is the owner's shadcn UI Kit (layouts, Geist, 10px corners, flat cards) in the Zella Voice
palette: paper behind white cards, midnight for action, coral only for what is selected or live. The admin home uses the
kit's Website Analytics dashboard, the CRM home its CRM Dashboard. Industries share the palette: no colours per
industry ("no more colors for industries"); each keeps its icon, and the stored colours stay as data. The design rules
were rewritten from scratch (`docs/DESIGN_SYSTEM.md`, "rewrite the design rule completely"); the writing rules moved
unchanged to `docs/WRITING.md`. Classic and Glass are retired and removed next ("remove every design rule exist").

*Done (13 Dec 2026, owner: finish the clean-up now):* Classic and Glass are removed, with the theme, background
picture and picture colour choices in Settings > Appearance and the code that switched looks (`docs/DESIGN_SYSTEM.md`
section 11). Settings > Appearance keeps the sidebar choice and the notification sound. A saved Classic or Glass look
opens in the Zella Voice look; someone who had Glass without choosing a sidebar now gets the full list (Glass used to
fold it into a dock by default). Pictures people uploaded as backgrounds stay in storage (deleting them is the owner's decision).

*Owner, 13 Dec 2026: sign-in and customer pages use the Zella Voice palette* (approved after seeing a
mock-up of each page, today and in the palette). This replaces D-282's "sign-in and public link pages keep the
standard (Classic) tokens". The palette now lives once, on `:root` in `tokens.css`, for every page; the emails are
separate templates and keep their colours until changed on their own.

### D-284

**The Businesses list is the kit's Users list** (owner, 13 Dec 2026: compared the first rebuild with the kit's Users
page, then "ohk" to the mock-up at `/dev/mockups/businesses-kit`). Replaces the desk with a preview (owner decision
1 Dec 2026). One full-width table with a column for each fact: Business (name and owner email), Industry, Plan, Stage,
Last call, Added, and an actions menu (Open; Continue or Edit setup for people who can manage). Choosing a row opens the
business. The stage tabs, industry chips and the "Need you" tab moved into Filters (Stage, Industry, Plan, Sort, With a
problem). Sort arrows sit only on the columns the server can sort (Business by name, Added newest or oldest). On a
phone and tablet the narrower columns fold under the business name, so nothing scrolls sideways (UX-21). The reads are
unchanged: one server-paged read, `zella_admin_businesses_page`.

### D-285

**Tab count badges are midnight with white text; coral only for selected and live** (owner, 13 Dec 2026, chosen over
midnight text on coral). A tab's count badge (`.zt-badge.is-count`) is small text, and white on coral read only about
3.3:1, under the 4.5:1 it needs. It now uses the midnight action token behind the text on primary token, in every look.
Coral (`--zella-live`) stays for what is selected or live.

### D-286

**"A call counts as answered when a person answered it, or when the AI actually handled it"** (owner, 13 Dec 2026),
with the owner's answers the same day: record whether the caller spoke and never count a silent caller; a system error
after a real conversation is not answered (it gets a callback); "yes, fix all three" (the answer rate, the CRM's
Answered filter and labels, the health and KPI functions). The Overview counted every inbound call (`ai_handled` is
set when a call row is made; `answered_at` is only the AI's pickup), and `zella_business_metrics` and
`zella_check_kpis` could never see a missed call (`NN-11`, `UX-1`). Built: one function, `zella_call_answered`
(`ARC-7`): inbound, ended, `completed`, the caller not silent, and either the transfer put through or the AI handled it
(the caller spoke, longer than the missed-call line, an end reason that is missing or one of the provider's normal
endings). Unknown is not answered. The fact `calls.caller_spoke` is a boolean from the provider's message list (never
the words), written by a 13 argument `zella_record_inbound_call` and by reconciliation; older rows without it count
only when a transfer was put through. Part 2 puts every reader on it, the CRM and admin web labels included. Built and
tested on isolated copies only; applying the two files and deploying `voice-rules` and the n8n Call Results workflow
each need the owner's approval (`NN-4`, `DEC-1`). Details: `docs/superpowers/specs/2026-12-13-answered-call-definition.md`.
Number: D-281 to D-285 are not in this file on `main` but are in use or reserved by other open work, so this is D-286.
Then, also 13 Dec 2026, the owner's answers to the two remaining questions:
- **greeting hang-ups count as missed; silent calls don't.** A greeting hang-up is a call the caller ended
  (`customer-ended-call`) within twice the missed-call line, without a word. It becomes `missed` through the existing
  missed-call trigger, so it takes the usual missed-call path, with every check. A caller who never spoke but did not
  hang up quickly starts no automatic contact. A hidden number gets a staff note, never a callback; this also fixed a
  hidden-number missed call making its report fail;
- **the answer rate counts only finished calls.**

`sql/zella_business_clock.sql` stays before part 2 in the order (a technical choice).

### D-287

**Industry colour editing removed** (owner, 13 Dec 2026, chosen over keeping the editor with a preview of the draft
colours). Since D-283 every industry is drawn in the shared Zella Voice palette, so the colours could be edited but never
seen. Industry configuration's card now edits only the picture ("Picture"), and its save sends the stored colours back
unchanged. Industries keep their name, icon and picture. The stored colours stay in the database untouched: no SQL and
no data change.

### D-290

**The plan change, as approved in the mock-ups** (owner, 13 Dec 2026; numbered D-290 because D-285 and D-286 may be
used on other branches). Recorded as the main session relayed them (`DEC-3`):
1. **Only the business owner changes the plan.** Not staff, managers or the business's admins; the database enforces it.
2. **In the CRM** (Settings, Plan): Core, Nova and Apex from the price list. Upgrade: the payment provider's own prorated
   amount, paid with the saved card ("Pay $X and upgrade, charged to your saved card"); the plan changes the moment it
   is paid. Downgrade: from the end of the billing period, nothing due, nothing refunded, cancellable before then.
   Zella Voice is told afterwards (a billing timeline entry and a notification to the team). The "Request this plan"
   support ticket is replaced.
3. **By phone:** an admin with the billing permission verifies the caller (the full name on file, then a 6-digit code to
   the owner's phone or email on file, shown masked; 10 minutes, 3 tries, then the change stops and the owner is told;
   stored hashed, never shown to the admin, audited; never a date of birth), chooses Core, Nova or Apex (never Custom),
   and sends the link. Audit: "Owner asked by phone, verified by <text|email> code", with the admin's name. Until paid,
   Billing shows "Plan change waiting for payment" with "Send link again" and "Cancel change".
4. Prices only from the plans data and the price list, never typed.

**The owner's answers to the three conflicts found (13 Dec 2026):**
- **Conflict 1, option A:** a plan version is written only when it takes effect: an upgrade inside the paid-invoice
  grant; a downgrade from the period end, where cancelling before then writes nothing or restores the old version.
  `zella_billing_plan_current` and the period opener never see an unpaid or cancelled target. Stripe-paying businesses
  get their target version through the change flow (no direct inserts, no `STRIPE_PLAN_MANAGED` dead end).
- **Conflict 2, option A, the built mechanics:** the CRM's Pay charges the saved card through the existing
  `pending_if_incomplete` update; a declined card or a bank check goes to the existing Pay now page. By phone, the
  "link" opens the owner's own signed-in confirm page, where the owner presses Pay (the existing "admin starts, owner
  confirms" design). "Cancel change" and "Send link again" only before the owner confirmed; after that the screen says
  the payment is being taken. The window to pay: Stripe's documented `pending_update` window could not be confirmed
  (`docs.stripe.com` is outside this session's network), so the existing 15-minute preview validity applies, with a
  fresh preview before paying.
- **Conflict 3: the setup fee difference is dropped.** Upgrades charge only the provider's prorated monthly difference
  (replaces the price list's p9 and p32 rule and REQ-BIL-30's "plus the difference between the two setup fees").
- **The code:** by email always; by text only to an owner who allows texts from Zella Voice (the existing choice,
  `business_members.sms_alerts`; it has been on by default since 28 Oct 2026, so an owner who never turned it off
  counts as allowing texts). Never readable: hashed for checking; the sent words are masked or wiped; no admin screen
  shows it.
- **App-only owners (Core; Nova has the web CRM since D-278):** the phone path covers them; the mobile app's screen is not in this repository.
- **Limits after a paid upgrade** (owner, 13 Dec 2026, on CodeAnt thread 4905926826 of #811): once a paid upgrade takes
  effect, the seat, phone number and location limits rise at once to the new plan's, as the prorated minutes and texts
  do; downgrades keep their period-end timing (`sql/zella_plan_limits_upgrade_now.sql`).

**Built** (switched off, not applied): `sql/zella_plan_change_on_effect.sql`, `sql/zella_owner_plan_change.sql`, their
rollbacks, `tests/plan_change_on_effect/run.sh`, `tests/owner_plan_change/run.sh`, the CRM page
(`web/src/settings/PlanChangesPanel.jsx`) and the admin dialog (`web/src/business/PlanChangeDialog.jsx`). **Open:**
REQ-BIL-30's credit for the unused part of an add-on the new plan includes is not in Stripe's preview and is not built.

### D-291

**Canceled business data deleted 30 days after cancellation (owner, 13 Dec 2026), matching PRV-4. Call recordings
kept 30 days (owner, 13 Dec 2026), matching PRV-4; transcripts stay 90 days.** Two decisions of the same day, both
making the code say what `ZELLA_VOICE_RULES.md` `PRV-4` already says. (1) A canceled business's data is deleted 30 days
after cancellation, after a final export offer; legal holds and audit and security records are kept as `PRV-4` says.
The database said 90 (the `retention_days` fallback, the cancellation notice's fallback date, the privacy draft and
two Settings lines). (2) Call recordings are kept 30 days, replacing the 90 days of 18 Nov 2026 (D-13, §23.1c);
transcripts stay 90 days. Built in `sql/zella_retention_30_days.sql` (built, not applied): `retention_days` 30, both
triggers' fallbacks 30, the `call_recordings` period 30, a new privacy draft 0.2 (0.1 is kept, owners may have
accepted it), and the Settings screens. Not changed: businesses already canceled keep their `retention_until` (the
owner decides whether they are shortened); automatic deletion stays off until legal review (the purge switch and
every legal status are untouched); transcripts, message bodies, audit logs and legal holds. Open for the owner: the
copy at Vapi holds a call's recording and transcript together and is deleted only once both periods have passed (90
days), and the plan catalog's "Recordings kept" (Nova 30, Apex 90, Custom 365 days, `sql/zella_pricing_v11.sql`) says
more than 30 for two plans. Both settled the same day (owner, 13 Dec 2026): **no own copy of recordings; Vapi's copy
deleted at 30 days.** Vapi holds the audio and we hold only its link; the transcript text is ours in `calls.transcript`
with its own 90 days. A call's deletion at Vapi is queued when its recording period passes, no longer after both
periods, and from then the CRM no longer offers the recording, withheld by the server even before Vapi confirms. **Plan
recording periods stay:** 30 days is the default (Core, Nova), Apex keeps 90 days, Custom and the $15 longer storage
add-on keep 1 year, decided in one function, `zella_recording_period_days`. Legal hold always wins (D-111);
`vapi_deletion_live` and the purge switch stay off. Built in `sql/zella_vapi_recording_30_days.sql` (built, not
applied). `PRV-4`'s recordings line is proposed in the same pull request for the owner to approve. _(13 Dec 2026;
Decided; rules: PRV-4, DB-5, NN-10, ARC-7; built, not applied)_

### D-292

**The admin dashboard never shows a customer's phone number, not even its last 4 digits (owner, 14 Dec 2026: "caller
number your recommendation").** The owner's rule of 13 Dec 2026 ("numbers should not be disclosed to admin dashbord")
met two earlier designs that showed them: Find a call (AA5, 2 Dec 2026) showed the caller's last 4 digits, and Show
contact details (REQ-LC-19) revealed the last 10 callers' full numbers with a reason. The owner chose the
recommendation: (1) support still finds a call or a text by the digits a customer reads out (Find a call's last 4, the
lists' 4 or more digits), but no answer ever shows them; (2) every admin read sends only the business's own side of a
call or text, with `caller_withheld` saying whether the caller gave no number; (3) a phone number written in a summary,
transcript, note, escalation reason, failure detail, tool error, callback outcome, text or email becomes "[number
hidden]" (numbers spoken as words are not found, a known limit); (4) Show contact details no longer reveals callers'
numbers (staff and connection emails stay revealable with a reason). Emails' addresses are not phone numbers and are
unchanged. Built in `sql/zella_admin_no_caller_numbers.sql` (built, not applied), the screens (`lib/callerNumber.js`:
"Number hidden" or "Number withheld", never digits, also before the server change is applied) and
`owner-provision-business` (`revealContacts`). Open: audit and activity summaries can hold a contact field changed by
a person (thread on #816); they follow this rule in a follow-up.

### D-293

**Outside services are run from the admin dashboard** (owner, 14 Dec 2026). The owner's words: "everything for what we are
using external software we should be able to control from our dashboard"; "everything should be built from the admin
dashboard"; "so I don't need to open Telnyx, everything should be approved from the admin dashboard".
- **Numbers.** Create Business and the business's Phone tab pick a free number in the area code and ask to buy it; the
  other Zella Voice owner approves (a popup on any admin page: "other owner should get the popup to approve"); the
  number is bought at Telnyx, added to Vapi and assigned to the business without a step by hand.
- **Texting.** Each business has its own Telnyx messaging profile made by the dashboard ("yes obviously that's how it
  should work"), because Telnyx keeps opt-outs per profile and a STOP to one business must never block another (NN-8).
  The Telnyx daily spend cap follows the plans, raised only with the owner's approval ("obviously yes"; the per text
  price and margin are the owner's to set). Texting registration (10DLC) is submitted and tracked from the dashboard,
  built alongside ("no, later, do it alongside").
- **Cartesia.** Each business keeps its own voice, and its Cartesia use and cost are counted per business, through one
  Cartesia account ("yes 1 and 2").
- **Outside the dashboard, only** creating each service's account and first key (entered in Supabase by the owner),
  and what needs the owner's own signature or card at the service.
_(14 Dec 2026; Decided; rules: BIZ-3, NN-3, NN-8, COM-11, ARC-8, DEC-1, SEC-1)_

### D-294

**Call recording and transcripts follow the plan, with the opening the owner approved (owner, 14 Dec 2026).** Counsel
has reviewed recording ("legal review is done"). The owner approved this opening, in English and Spanish, with the
receptionist's own name: "Thank you for calling {Business name}. This is {Receptionist name}, the AI receptionist.
Please note that this call may be recorded and transcribed. How may I assist you today?" and "Gracias por llamar a
{Business name}. Le atiende {Receptionist name}, recepcionista de inteligencia artificial. Le informamos que esta
llamada puede ser grabada y transcrita. ¿En qué puedo ayudarle hoy?"; without recording, the same minus the recording
sentence. The recording sentence callers hear is the wording counsel approved, as saved with the legal approval,
in the call's language: English (`recording_disclosure_text`) on an English call, Spanish (`recording_disclosure_text_es`)
on a Spanish call, each exactly as saved, with no fixed sentence and no fallback (owner, 14 Dec 2026, "Yes spanish as
well"). A business records only when there is saved wording for every language its receptionist speaks (primary and
extra languages); any other language has no approved wording, so a business that speaks one does not record, and an
English and Spanish business with no Spanish wording does not record at all (owner, 14 Dec 2026). Accepted defaults the same day: recording and transcripts follow the plan (Nova, Apex and Custom include
them; Core only with the $19 add-on; a downgrade turns them off from the next call); healthcare, dental and legal are
off by default with a per-business override; "don't record me" is honored. A business whose plan doesn't include them
sees "Call recording is not included in your plan", and when they go further the CRM offers the add-on or the plan
that includes it (owner, 14 Dec 2026). Built in `sql/zella_recording_per_plan.sql` (built, not applied). Calls made by
this session, for the owner to check: (1) every sensitive industry is off by default (`industries.sensitive`:
healthcare, dental, legal and financial services), not only the three named; (2) transcripts are kept only when the
caller heard the recording sentence, so recording and transcripts are one switch, as they are one add-on; until the
legal switch is turned on in production no new transcript is kept for any business; (3) with no receptionist name, the
opening says "This is the AI receptionist." / "Le atiende la recepcionista de inteligencia artificial."; (4) a
withdrawal of the legal approval no longer rewrites each business's own choice to off; (5) Vapi cannot stop a recording
part way through a call (its live call controls have no such command, checked 14 Dec 2026), so "don't record me" is a
follow-up: the receptionist offers a callback from a person, and Zella Voice keeps that call's recording and
transcript nowhere (owner, 14 Dec 2026, option a: while recording is on the receptionist has a do_not_record tool; voice-rules marks the
call it verified, `zella_call_recording_optout`, bound to the call Zella Voice served this business's assistant to,
audited with no content; the database then keeps no transcript or recording link for that call whenever its report
arrives, and removes any already kept, with any AI summary of it, leaving "Not kept. The caller asked not to be
recorded."; Vapi's own copy is queued for deletion straight away once the call has ended, owner 14 Dec 2026, reason
`caller_opt_out`, and deleted only once the owner turns `vapi_deletion_live` on: off in production today, so until then
Vapi's copy stays at Vapi). Also owner, 14 Dec 2026: a caller of an English and Spanish
business who switches to Spanish part way hears the Spanish opening, with the Spanish recording wording while
recording is on, and the call goes on in Spanish; the same in reverse ("Same thing should happen"): a caller of a
Spanish first business that also speaks English who switches to English hears the English opening, with the English
recording wording while recording is on, and the call goes on in English (the first message stays in the business's primary language: Vapi
fixes it before the caller speaks); an inbound call that ended before its opening finished (its words at 2 words a
second, a slow rate on purpose) keeps no recording or transcript at Zella Voice, and Vapi's copy is queued for deletion
straight away (`opening_not_finished`), deleted only once `vapi_deletion_live` is on (it stays at Vapi until then). (6)
`zella_recording_policy_guard` still only refuses a switch on before the legal approval and the English wording: a
business's choice is its wish, as with the plan, and `zella_recording_effective` alone decides, including the wording
for each language (a guard could not, because a later language or wording change would need it to rewrite choices);
(7) the rollback removes the Spanish setting only if the file added it and it is still empty, and keeps saved wording.
The production switch (`recording_legal_approved`) is turned on only with the owner's separate approval. `PRV-4`'s
recording line is proposed in the same pull request. Also decided the same day and recorded here: a business with no
EIN registers texting as a sole proprietor (one number, the owner's mobile confirmed by a code, the date of birth sent
to the registry and never stored); the owner approves the texting wording once; Finish setup goes ahead without a
number and going live waits for it. _(14 Dec 2026; Decided; rules: PRV-2, PRV-4, AI-7, AI-8, COM-7, BIL-8, P3, P5;
built, not applied)_
### D-295

**Each business can have its own AI model, chosen from the admin dashboard (owner, 14 Dec 2026).** "Every business
should have their own AI model, we can select that from our admin dashboard." The owner approved the mock-up the same
day ("build it"). A Zella Voice owner (the owner or the partner) chooses, with a reason, a model from the allowed list
(`ai_model_choices` for `voice_llm_model`) whose latest recorded evaluation passed, or leaves the business on the
platform default; every choice is audited and reaches the next call. A model taken off the list or failing a later
evaluation stops being used for that business at its next call, with no other step. Other admins read it. Calls made by
this session: (1) like every AI model change, only the two owners choose (`AI-15`, `NN-3`); (2) evaluations are per
model, not yet per industry, because `ai_model_eval_runs` has no industry; `REQ-VOX-10` asks for the per-industry set,
which comes with the evaluation runner; (3) no evaluation runner records results yet, so in production nothing can be
chosen until one does: every business stays on the platform model. Built in `sql/zella_business_ai_model.sql` (built,
not applied). The knowledge base was already separate per business (`knowledge_items`, `knowledge_versions` and
`knowledge_gaps` carry `business_id` with row security on; owner asked the same day). _(14 Dec 2026; Decided; rules:
AI-10, AI-15, AI-19, NN-3, TEN-1; built, not applied)_
### D-296

**Only the owner's photo ID is required; a business registration is optional (owner, 14 Dec 2026).** "Small business
might not have business registration so for them we can do is only there government id", and the ID "needs to be
verified when the link is sent to them through persona". The owner's identity needs only the photo ID; a registration,
when uploaded, is still kept and checked in Verification, but nothing waits for it, and a rejected registration no
longer uses up an identity try; tries already used up by rejected registrations under the old rule are given back
(owner, 14 Dec 2026: only photo ID tries count, so no owner is left stuck in review). Finishing Create Business needs no document: the owner verifies the photo ID after the
invitation, in their own setup (Persona once it is switched on; a manual upload checked in Verification until then),
and the business can't go live before it is verified (the go live checks are unchanged). Built in
`sql/zella_photo_id_only.sql` and `owner-provision-business` (built, not applied or deployed). The Persona link in the
invitation is the next piece, built switched off; Persona becomes a sub-processor (PRV-8) when the owner turns it on.
_(14 Dec 2026; Decided; rules: PRV-1, PRV-8, BIZ-3; built, not applied)_

### D-298

**Create Business step 1: the database keeps businesses in the United States, and the screen matches its mock-up
(owner, 14 Dec 2026: "start again from step 1", "match the mockup").** `BIZ-8` was enforced only on the screen; now
Create Business's save (`zella_setup_save_business`) refuses a country, state or time zone outside the one list
`zella_launch_place_problem` holds (country US; the 50 state codes and DC; the eight US zones step 1 offers), with
`COUNTRY_NOT_OFFERED`, `STATE_NOT_OFFERED` or `TIMEZONE_NOT_OFFERED`, and saves nothing. Only a value the save sets or
changes is checked, so a business saved before (one production business has Asia/Calcutta) keeps working until its
place is changed. Not a trigger on `businesses`: 277 test files and the Canada billing tests write other places, and the
platform stays multi-country ready; a new country is a reviewed change to the list. The CRM settings save
(`zella_save_business_profile`) adopts the list when that screen is rebuilt (agent's call, named here). The screen:
no time zone assumed (step 1 asks for one), one plain US phone box, one street line (a saved second line stays shown),
no asterisks, "1 step" under a one-step group, "0 of 11 steps done" in place of Preview and Close for a new business,
"Nothing saved yet", a muted Create draft button that still says what is missing, the breadcrumb "Platform /
Businesses / Create a business". The kit's corners are the Zella Voice tokens (controls 10px, cards 14px). Built in
`sql/zella_us_places.sql` and `owner-provision-business` (built, not applied or deployed).
_(14 Dec 2026; Decided; rules: BIZ-8, ARC-2, NN-6, ARC-7, DB-12, UX-13; built, not applied)_

### D-299

**Create Business step 2: the database checks the owner's email and phone, and the screen matches its mock-up (owner,
14 Dec 2026: "yes build step 2").** The checks were in the screen and the edge function only (`ARC-2`, `NN-6`). Now
`zella_setup_save_owner` refuses an owner email that isn't an email address (`OWNER_EMAIL_INVALID`) and an owner phone
that isn't empty or a US number, +1 and ten digits (`OWNER_PHONE_NOT_US`, `BIZ-8`), and saves nothing: no invitation,
no phone. A phone saved before the rule is kept while it isn't changed. The screen (approved mock-up
`/dev/mockups/create-owner`): label-left kit rows with no asterisks, the plain US phone box shared with step 1
(`wizard/UsPhone.jsx`), the invitation as a row with its status in words, and each document as a row, the photo ID
first, with its status and one upload button. The mock-up shows two documents; the tax registration and the professional
license stay as optional rows too, so nothing that worked is taken away (agent's call, named to the owner). Built in
`sql/zella_owner_save_rules.sql` and `owner-provision-business` (built, not applied or deployed).
_(14 Dec 2026; Decided; rules: ARC-2, NN-6, BIZ-8, DB-12, UX-14; built, not applied)_

### D-300

**Create Business step 3: the database checks the phone choices, and the screen matches its mock-ups (owner, 14 Dec
2026, steps redone with the full checklist).** Every step 3 check was in the edge function only (`ARC-2`, `NN-6`). Now
`zella_setup_save_integrations` refuses, before anything is written: a phone choice or forwarding rule the screen never
offers (`PHONE_CHOICE_INVALID`), an area code that isn't 3 digits (`AREA_CODE_INVALID`), call forwarding without the
business's own US number (`FORWARD_NUMBER_REQUIRED`, `FORWARD_NUMBER_NOT_US`), a fallback or transfer number outside
the US (`FALLBACK_NOT_US`, `TRANSFER_NOT_US`, `BIZ-8`), a fallback that is the forwarded line, so calls would loop
(`FALLBACK_SAME_LINE`), and a calendar, email or lead source the screen never offers (`INVALID_INPUT`). Saved values all
pass (production, read only, 14 Dec 2026). The screen (mock-ups `create-phone-new` and `create-phone-forward`): plain
US phone boxes with no asterisks (`wizard/UsPhone.jsx`), the chosen card in coral (the palette), the number's progress
as numbered steps with a word on each (`UX-14`), and More settings with an open and close sign. The option's name stays
"Call forwarding" (owner, 14 Dec 2026). Built in `sql/zella_phone_save_rules.sql` and `owner-provision-business`
(built, not applied or deployed).
_(14 Dec 2026; Decided; rules: ARC-2, NN-6, BIZ-8, DB-12, UX-14; built, not applied)_

### D-301

**Create Business step 4: the database checks the receptionist's choices, the greeting shown is the call path's own,
and the screen follows the palette (owner, 14 Dec 2026).** The edge function only filtered step 4's choices, so anything
else sent was stored (`ARC-2`, `NN-6`). Now `zella_setup_save_receptionist` refuses a name that is empty or over 80
characters (`RECEPTIONIST_NAME_INVALID`), a tone, ability or hand over reason the screen never offers (`INVALID_INPUT`),
and "Reply to text messages" newly turned on while two-way AI texting is not built (`CAPABILITY_NOT_AVAILABLE`,
`COM-12`); one business saved it before and keeps it while it stays on. A transfer number outside the US was already
refused by `zella_agent_routing_guard` (`TRANSFER_NUMBER_NOT_ALLOWED`, the one US number rule
`zella_us_destination_problem`); its words are now on this screen too, the same as the admin screens'. The greeting
preview is what the call path builds (`zella_call_greeting`, read by `setup_load` as `callerGreeting`; CodeAnt
4920301762 on #831): no copy of the opening is kept in the web app, so the two can't drift, and a read that fails says
so. The chosen voice, model, tone and abilities are coral (the palette); the transfer number is the plain US box. Built
in `sql/zella_receptionist_save_rules.sql` and `owner-provision-business` (built, not applied or deployed).
_(14 Dec 2026; Decided; rules: ARC-2, ARC-7, NN-6, NN-11, COM-12, DB-12, UX-14; built, not applied)_

### D-302

**Create Business step 3 in parts, like step 4 (owner, 14 Dec 2026: "Divide step three in parts ... Like 4"; approved
mock-ups create-phone-new, create-texting and create-connections).** The Phone number group has its own steps under
it: Phone number (the phone choice, the number, its status and the fallback number), Texting registration (the 10DLC
details; built next, D-303) and Connections (the calendar, mailbox, sending address, lead sources and spam protection,
which were under "More settings"). Each part saves on its own: `zella_setup_save_integrations` takes the part and marks
it saved ("integrations" or "connections"), Connections carrying the spam settings; a save with no part (an older
screen) works as before (`sql/zella_setup_parts.sql`, built, not applied). On/off switches there are coral (the
palette). Phone number stays marked optional for now: making it required would change where existing drafts reopen;
finishing setup needs no Zella Voice number, only a valid fallback number saved (E.164, not the forwarded
line; `finishBlockers` and `setupProblems`, REQ-BIL-34) (agent's call, named to the owner).
_(14 Dec 2026; Decided; rules: ARC-2, UX-7, UX-14; built, not applied)_

### D-303

**Create Business step 3, Texting registration, part 1 (owner, 14 Dec 2026: "you build 10dlc in step 3"; "You won't
need to log in to Telnyx for each business"; approved mock-up create-texting).** The details US phone networks need
(10DLC, `COM-10`) are collected in setup: legal name and address from step 1, and the website from step 1 when the
business has one (it is optional there, and a business without a website still registers, so asking to submit doesn't
need it); business type and tax ID; the
kinds of texts (appointments, replies, missed call texts; offers and promotions refused at launch, `COM-2`); how
customers agree and a sample text, written for the business and checked to name it and say STOP (`COM-7`). They live in
a new private table, `texting_registration_details` (row security on, nothing granted to signed in people; the tax ID
never in an audit row, `PRV-2`, `DB-13`). "Save and ask to submit" needs every detail and locks them; a second Zella
Voice owner approves it, or declines it with a reason (5 to 300 characters, `REASON_REQUIRED`; an approval needs none
and keeps none), never the one who asked (`zella_admin_texting_request_decide`).
Part 2, later and behind a switch that starts off (`ARC-8`, `NN-3`): after approval Zella Voice submits to Telnyx and
the networks' answers update the status by themselves; the registry becomes a sub-processor then (`PRV-8`, owner
approval). Until part 2, the Zella Voice team submits by hand and records it as today. A sole proprietor without an EIN
registers the lower limit way; a personal tax number (SSN) is never collected. The tab shows only when needed (owner, 14 Dec 2026: "The text registration should be only open if needed", "yes add
that question"): the Phone number page asks "Will this business text its customers?", answered from the industry (all
28 offer texting, so Yes) and changeable; it is saved with the phone choices (`texts_customers`, a yes or no the
database checks), and asking to submit is refused for a business that said no (`TEXTING_NOT_CHOSEN`). Built in `sql/zella_texting_details.sql`
and `owner-provision-business` (built, not applied or deployed).
_(14 Dec 2026; Decided; rules: COM-2, COM-7, COM-10, TEN-2, PRV-2, DB-13, ARC-8; built, not applied)_

### D-304

**Recording only while Vapi's copy is deleted, a guarded tax ID, and no call words after "don't record me" (owner, 15
Dec 2026: "Do it as recommended").** Database part (`sql/zella_recording_per_plan.sql`, `sql/zella_texting_details.sql`,
built, not applied):
1. Nothing records while `vapi_deletion_live` is off (`zella_recording_effective`), so "will not be kept" is always
   true, and no opening or Vapi setting says a call is recorded then. Turning a business's recording on is refused then,
   saving nothing (`RECORDING_NEEDS_PROVIDER_DELETION`, a trigger on `business_recording_policies`, whoever writes it);
   the status says `provider_deletion_off`.
2. A new tax ID must be 9 digits whose first two the IRS issues (`irs_ein_prefixes`, the one list, from the IRS page "How
   EINs are assigned and valid EIN prefixes"; `TAX_ID_INVALID`) and needs `ein_confirmed` true
   (`TAX_ID_CONFIRMATION_REQUIRED`), saved with who confirmed it and when; a kept tax ID keeps its confirmation; a sole
   proprietor gives or keeps none (`TAX_ID_NOT_FOR_SOLE_PROPRIETOR`) and is never asked for one; `keep_tax_id` false
   with no `tax_id` clears a saved one. The rollback refuses while a confirmed tax ID is saved (`EIN_CONFIRMATION_KEPT`).
3. After a request not to be recorded, the AI follow-up tasks made from the call stay as "Call back requested. The caller
   asked not to be recorded." and its emergency notice as "Emergency reported on a call. Details weren't kept at the
   caller's request." (from the request and from the calls trigger, so a report that comes later is the same).
4. Screen and edge part (`owner-provision-business`, the setup wizard, the recording policy panel):
   - The Phone number part saves without the fallback number; a malformed one, or one equal to the forwarded line, is still
     refused. Finishing setup still needs it (`finishBlockers`), and Review lists it as required. Closes CodeAnt 4921199412.
   - Texting registration: a new tax ID needs the admin's tick "This is the business's EIN from its IRS letter, not a
     personal Social Security number." (sent as `ein_confirmed`); a kept one needs no new tick. A sole proprietor never sees
     the tax ID field: the edge function sends no tax ID and `keep_tax_id` false for them. An EIN whose first two digits
     aren't on the IRS list gets a hint on screen (`web/src/wizard/einPrefixes.js`, kept the same as `irs_ein_prefixes`);
     the database decides. Refusals in words: `TAX_ID_INVALID`, `TAX_ID_CONFIRMATION_REQUIRED`,
     `TAX_ID_NOT_FOR_SOLE_PROPRIETOR`.
   - Call recording: a business's recording can be switched on only while deletion at the voice provider is on. The
     recording policy read says whether it is (`provider_deletion_on`, from the database's answer or the
     `vapi_deletion_live` setting; unknown when it can't be read); until then On stays off and disabled with "Recording can
     be turned on once deletion at the voice provider is switched on.", and `RECORDING_NEEDS_PROVIDER_DELETION` is answered
     in words.
_(15 Dec 2026; Decided; rules: PRV-2, PRV-4, COM-10, DB-4, NN-3, REQ-BIL-34; built, not applied or deployed)_

### D-297

**Create a business, step 5: opening hours with breaks, and closed days (owner, 14 Dec 2026).** The owner approved the
step 5 mock-up (`create-hours`) and asked for it built on the shadcn UI Kit ("yes build step 5"). Read on production
through Supabase first: `business_hours` already holds several ranges a day and `zella_brain_prompt_base` lists every
row to the AI receptionist, so a break needs no database change; the setup screen and `owner-provision-business`
(`cleanHours`) now send and read every range (at most 3 a day, in order, no overlap) instead of merging a day into one.
Closed days (holidays, days off, special hours) already had `business_closures` and the members' own functions, which a
Zella Voice admin can't use; `sql/zella_setup_closures.sql` gives admins audited functions with a named permission
(`TEN-6`) and moves the rules into one private function both use (`ARC-7`). Each closed day saves on its own, at once.
Also written down: `docs/admin/SCREEN_BUILD_CHECKLIST.md`, how every screen is built (owner: "make sure we follow this
throughout"). _(14 Dec 2026; Decided; rules: TEN-6, ARC-7, DB-13, UX-1, BRD-3; built, not applied)_

### D-305

**A second main number only as a replacement, with a reason (owner, 15 Dec 2026: "Do it as recommended").** While a
business has an active main number of its own, approving or buying another main number purchase for it is refused
(`BUSINESS_HAS_MAIN_NUMBER`) unless the purchase was asked for as a replacement of that number, with a reason of 5 to
300 characters (`REPLACEMENT_REASON_REQUIRED`; only a main number purchase can be a replacement,
`REPLACEMENT_MAIN_ONLY`). The business's main number follows the setup panel's rule, in one database function
(`zella_business_has_main_number`): an active number with no location, on the main location, or on any location when
there is no main location, and not one an extra (add-on) or location purchase bought. Each order records `replacement`
and `replacement_reason`. The Numbers page's buy dialog offers "Replace this business's number" with a reason box once
a business is chosen. Extra and location numbers are unaffected, and the plan's number allowance still applies to a
replacement. Built in `sql/zella_number_orders_per_business.sql` and `owner-provision-business` (PR #832; built, not
applied or deployed). _(15 Dec 2026; Decided; rules: NN-6, ARC-7, UX-3; built, not applied)_

### D-306

**Create Business step 5 (Hours and services), redone with the owner's checklist (15 Dec 2026, "build step 5"; approved
mock-up create-hours).** Built on the combined Create Business branch (#837). The rule "a day has at most 3 opening
times, and they never overlap" was on the screen and in the edge function only (`ARC-2`, `NN-6`); now
`zella_replace_business_hours`, which Create Business and the business's own settings both use, refuses
`HOURS_TOO_MANY` and `HOURS_OVERLAP` and keeps the hours saved before (`sql/zella_hours_ranges.sql`; production had no
day breaking either, read only, 15 Dec 2026). The screen: a day asks for its times only after a save was tried (times
typed wrong show at once); required industry questions say "Required for" the industry instead of an asterisk; the
chosen Yes or No is coral on the coral tint with dark text (white on coral would be too faint, `UX-19`). The closed days
(D-297, `sql/zella_setup_closures.sql`) and breaks come from the earlier build. The short description row stays though
the mock-up leaves it out: the AI receptionist uses it (agent's call, named to the owner). Built, not applied.
_(15 Dec 2026; Decided; rules: ARC-2, NN-6, DB-12, UX-10, UX-14, UX-19; built, not applied)_

### D-307

**The web CRM gate, option 3 of three** (owner, 15 Dec 2026: "yes as recommended"; numbered D-307 because D-292 to
D-306 are used by open pull requests, for example #818 uses D-292). Decided by the server, refused by the web client, not yet enforced on the server; full enforcement comes with the app (option 2).
Found first (15 Dec 2026): the web CRM reads and writes the business tables directly with the signed in person's token
under row security, and the Zella Voice app is to use the same backend (REQ-MOB-01); the token carries no claim that
tells them apart, and a header the client sets is spoofable, so "the server refuses the web CRM while the app keeps
working" can't be enforced honestly today. The options put to the owner: (1) web only server entry points, gated (a
large refactor, shared tables stay reachable); (2) the app proves it is the app (App Attest, Play Integrity) and every
other client needs the capability (real enforcement; needs the app); (3) the capability in the database and the web
client refusing, labelled as not yet enforced on the server. Chosen: **3 now, 2 when the app's first pull request lands.**
The rule (`sql/zella_web_crm_gate.sql`, `zella_web_crm(business)`, member or admin only): a saved plan of Nova, Apex or
Custom true; a saved Core plan false (`WEB_CRM_NOT_IN_PLAN`); a saved plan whose tier can't be read or isn't one of
those four false (fails closed, `SEC-9`); **no saved plan true** (owner's change to the recommendation: `BIL-8` and
`zella_plan_limits_closed`, no saved plan means no plan based limit; all five production businesses are the owner's
test businesses with no saved plan); Zella Voice admins unaffected. A saved plan is read as `zella_plan_limits_closed`
reads it, its tier from the version in force now. The web CRM asks before a workspace opens; setup sends a Core owner
to the app words. Until the app is published, those words say "The Zella Voice app is coming soon. We'll email you as
soon as it's ready." (owner, 15 Dec 2026), never a store to download it from. Not changed: `zella_capabilities` (the
industry features, a different thing). _(15 Dec 2026; Decided;
rules: UX-3, NN-6, SEC-9, BIL-8, NN-4, QA-1; ARCHITECTURE REQ-MOB-01a; built, not applied)_

### D-308

**Create Business, the team step (owner, 15 Dec 2026: "yes build the team step"; approved mock-up create-team).** Built on
the combined Create Business branch, from the owner's shadcn UI Kit (List 16, Empty State 12, Form Layout 4's staff card in
a Sheet, AlertDialog). Read on production through Supabase first (read only, 15 Dec 2026): `zella_setup_save_team` (md5
`a35631a984a4d95995a3470b5c9efa78`) saved up to 50 people with no check of their details, which were checked in the edge
function only, and the CRM's own team page writes `staff_members` straight through its row policies, with no check at all;
1 staff row in production, and it passes every new rule. Now one rule in the database for both (`ARC-2`, `ARC-7`,
`NN-6`): a name (up to 120 characters, never cut short), a role up to 80, a US phone (+1 and ten digits, by
`zella_us_destination_problem`) and an email (`zella_valid_email`), on a trigger for every writer; a value saved before
the rule stays while it isn't changed. Refusals: `STAFF_NAME_REQUIRED`, `STAFF_NAME_TOO_LONG`, `STAFF_ROLE_TOO_LONG`,
`STAFF_PHONE_NOT_US`, `STAFF_EMAIL_INVALID`; the team save names the refused person's place, and the screen marks that
row. The CRM's team page takes US numbers only and says the same words. The step's heading stays Team (the step's one
name across the rail and Review), and its card uses the industry's word. Built, not applied.
_(15 Dec 2026; Decided; rules: ARC-2, ARC-7, NN-6, BIZ-8, DB-12, UX-1, UX-9, UX-14; built, not applied)_

### D-309

**A reconciled call gets its cost too (owner, 15 Dec 2026, option (b)).** Before, when the end-of-call report was lost,
`zella_record_call_cost` answered `unknown_call` or was never reached, and reconciliation restored the call from Vapi's
call record but not its cost. Now reconciliation records the cost from that same record, by the same rules as the live
report: planCallCost's fields and units (`_shared/vapi-call-events.js`), the first cost kept, an invalid part never
stored, nothing when the record has none. The call is always reconciled, whatever happens to its cost; the cost's answer
is kept in the call's reconcile notes. Built in `sql/zella_call_costs.sql` as a version guarded edit of
`zella_reconcile_call` (archived, exact rollback), after `sql/zella_call_answered.sql` in the deploy order (PR #824;
built, not applied). _(15 Dec 2026; Decided; rules: DB-3, DB-4, DB-11, TEN-3, BE-4, CST-1; built, not applied)_

### D-310

**Each business's call costs counted on its own (owner, 14 Dec 2026: "Cartesia should also be used separately for every
business").** Each business's voice use and cost is counted on its own, through one
account. Each call's cost as Vapi reports it in the end-of-call report (total,
transport, speech to text, model, voice, Vapi; the voice provider and characters) is kept in whole millionths of a US
dollar under the call's own business (`call_costs`, server only, row security on), found from the call and never given
by the caller; the first report is kept. The two Zella Voice owners read it per business and per voice provider with a
two step sign in (`zella_owner_call_costs`); nobody at a business sees it. voice-rules records it after the call's
record (`_shared/vapi-call-events.js` planCallCost); a call whose report was lost gets it when reconciled (D-309). Built
in `sql/zella_call_costs.sql` (PR #824; built, not applied or deployed). _(14 Dec 2026; Decided; rules: CST-1, CST-3,
TEN-1, TEN-3, TEN-5, DB-11; built, not applied)_

### D-311

**Create Business: the plan comes right after Business, and automations follow the plan (owner, 15 Dec 2026).** Owner's
words: "automation should work according to plans?", "recording and transcripts should show here", "i guess plan step
should come at very first bcz there are phone number locsation everything is according to the plan", "Follow the price
list", "Own industry, every plan", "Show plan status", "yes build it". Read on production first (read only, 15 Dec 2026):
price list v11 is published (`pricing_automation_packs`: Essentials on every plan; Follow-up Plus $19, Win-back and recall
$29, Membership and package $19 a month on Core and included on Nova, Apex and Custom; industry packs for their own
industry; AI call-back on Apex and Custom only; call recordings $19 a month on Core, included on Nova for 30 days, Apex
90, Custom 365); the automations save stored any timing it was given and checked no plan; seven database functions write
automations. Decided and built (not applied): Plan and pricing right after Business (it can't come first: the business
must exist to hold its plan); one database rule for every writer of automations, refusing anything the plan doesn't
include (`AUTOMATION_NOT_IN_PLAN`), with the business's own industry automations that the price list doesn't name on every
plan (one it names follows its pack: Membership renewal reminder, for salons and spas, is in Membership and package), and Quote follow up,
Waitlist offers and Team member unavailable hidden until priced; Win back quiet customers is in the Win-back and recall
pack; the setup save uses the CRM's one timing and channel rule (`AUTOMATION_SETTING_INVALID`); the industry defaults add
a pack the plan doesn't include switched off; call recordings and transcripts shown by plan, switched on only in the
Recording policy panel, On or Off as the database says (`zella_recording_effective`). An automation already on stays on
when the plan doesn't include it (the step shows it as still on, and the save keeps it); one switched on, or moved into
another pack while on, is checked. With no plan the read still names each automation's pack. Left to sql/zella_call_attempts_cap.sql and the owner's D1: the 2 call attempts cap (that file
replaces the same timing rule). Open: what a downgrade does to automations already on; single automations bought one by
one on Core (the add-on doesn't name which automation); the price list's automations the app doesn't run yet (for example
New inquiry, Patient recall).
_(15 Dec 2026; Decided; rules: BIL-1, BIL-8, ARC-2, ARC-7, NN-6, DB-12, PRV-4, UX-1; built, not applied)_

### D-312

**Messaging profiles, what comes next** (owner, 16 Dec 2026, yes to the four points put to them on #823). Today a bought
number goes on its business's messaging profile only after it is assigned, by "Put numbers on the profile" on the Texting
card; assigning and moving a number never call Telnyx (`docs/memory.d/2026-12-15-messaging-profile-numbers.md`).
1. **On assign.** Assigning a number to a business puts it on that business's own messaging profile at once, when the
   profile is ready; any problem leaves it for "Put numbers on the profile" and never undoes the assignment.
2. **On move.** A number that moves to another business is put on the new business's profile, so it never stays on the
   old business's profile, where a STOP would be kept for the wrong business (`NN-8`).
3. **Each number's own state.** Which profile each number is on is kept per number and checked against Telnyx, so a
   number that left and came back is never counted as on the profile from an old entry.
4. **PRODUCT.md now.** The Texting card and messaging profiles are described in `docs/PRODUCT.md` in #823.

Point 4 is in #823. Points 1 to 3 are a separate follow-up pull request, not built yet.
_(16 Dec 2026; Decided; rules: NN-8, COM-7, COM-11, ARC-11; 4 in #823, 1 to 3 not built)_

### D-313

**Two way AI texting in the price list (owner, 15 Dec 2026).** Owner's words: "combine the price list" (one price list
v12 with the pack minute change of D-277, no separate version), "custom we will customise according to business". The
price list v12 carries a new add-on, `ai_texting` ("Two way AI texting", a service billed monthly, $19 a month): Core and
Nova may add it for $19 a month, at most one per business; Apex includes it; Custom decides it per business as part of
its Custom plan (availability "contract", so the add-on rules refuse to sell it to Custom, `CONTRACT_PRICED`, and to
Apex, `INCLUDED_IN_PLAN`). The texts the AI sends count against the plan's normal text allowance, then packs and
overage as every text (no allowance or overage changes). The texting rules (`sql/zella_ai_texting.sql`, branch
`claude/two-way-texting`) read these rows from the current price list. Built in `sql/zella_pricing_v12.sql` (with D-277
item 3; content md5 `bb5cbc99`). _(15 Dec 2026; Decided; rules: BIL-1, BIL-8, ARC-6, DB-3; built, not applied;
[#758](https://github.com/singhdhruv525-source/Zella-AI/pull/758) (open))_

### D-314

**Two way AI texting: how the AI answers (owner, 16 Dec 2026).** Owner's words: "two way texting buid it completely",
"build two way texring first", and four answers relayed by the main session the same day. 1. Night texts: the AI replies
any time, day or night (the customer texted first); when the business is closed it says so and offers to book or take a
message. 2. A number that isn't a customer yet: the AI replies normally and the number is saved as a new lead (source
text_message, lead stage new). 3. Keyword auto replies, "AI answers all": while the AI really answers a customer's texts,
a keyword rule's own reply (CONFIRM, a new time, after hours) is not sent and the AI is told what the rule did (an
appointment confirmed, the team told); its action still happens. STOP, START, HELP and the other carrier words stay
with the carrier compliance path, before any AI, and the AI never texts a number that opted out. While the AI can't
really answer (a switch off, the team owns the conversation, and so on) the rule replies as before. 4. Undo: the
rollback turns AI replies off and removes the AI's parts; every text, conversation, lead and work record stays. Also
built (the owner's standing rule, every automation event based, 15 Dec 2026): the reply worker is woken by the text,
a once a minute job is only the safety net, customer replies have their own queue apart from bulk texting, and texts
waiting more than 5 minutes raise an alert; a load test on the isolated copy (50 businesses, 200 texts at once) queued
them in about 0.5 s and cleared them in about 2.4 s, the AI's own time left out. Built in `sql/zella_ai_texting.sql`
and `n8n/workflows/zella-ai-text-replies.json` (branch `claude/two-way-texting`). _(16 Dec 2026; Decided; rules: NN-3,
NN-6, NN-8, ARC-2, ARC-4, ARC-7, COM-1, COM-3, AI-1, AI-3, AI-6, DB-4; built, not applied)_

### D-315

**Spending caps, auto reload and moving down to Core (owner, 16 Dec 2026).** The business owner sets the spending cap
in the CRM (not the Zella Voice owner from the admin dashboard). Owner's words on a business paused for a failed payment:
"They can do but there services are stop".

1. **Paused for a failed payment.** The business's owner can still raise or lower the spending cap. Changing it does
   not restart anything: calls and texts stay stopped until the payment goes through. `zella_owner_spend_cap_set`
   allows a business suspended with the reason `Payment overdue` and still refuses a canceled business or one
   suspended for any other reason (`BUSINESS_NOT_AVAILABLE`).
2. **A lower cap lowers auto reload.** Auto reload limits above the new cap come down to it (a cap of 0 turns auto
   reload off), so auto reload never tops up past the cap. Already built in #758.
3. **Together.** #758 (spending caps) and #851 (two way texting, which names #758 as its prerequisite) go live in one
   release.
4. **Moving down to Core (#774, D-78).** A Nova, Apex or Custom business that moves down to Core (app only) keeps the
   web CRM page it has open; the CRM closes at the next page load, so nothing is lost mid task.
_(16 Dec 2026; Decided; rules: BIL-1, TEN-5, NN-8; 1 and 2 built in #758, not applied; 3 and 4 recorded on the pull requests)_

### D-316

**The web CRM block for Core is put on the server when the app ships** (owner, 20 Dec 2026). CodeAnt rated #774 medium
risk because the server doesn't refuse Core members who reach the shared CRM functions directly. The owner first answered
"Block on server". Then the owner was told what D-307 found on 15 Dec: the web CRM and the Zella Voice app use the same
tables, functions and sign-in token, and nothing tells them apart. So a server block today would also block Core's app,
which is all Core gets. The owner chose "Block when app ships". The server block is D-307's option 2: the app proves it
is the app (App Attest, Play Integrity), and every other client needs the `web_crm` capability. It is built with the
app's first pull request. Until then, #774 ships as built: the server decides (`zella_web_crm`), the web client refuses
Core with `WEB_CRM_NOT_IN_PLAN`, and the docs say that the server doesn't enforce it yet (`UX-3`, `NN-6`).
_(20 Dec 2026; Decided; rules: UX-3, NN-6, SEC-9; ARCHITECTURE REQ-MOB-01a; the server block not built)_

### D-317

**Empty values show a small dash (owner, 20 Dec 2026).** Owner's words: "rather than using not available at multiple
place we can use - small dash"; asked where, the owner chose "Empty values only": a dash wherever a value is simply
empty or not set, in tables and rows, on every admin page; when something failed to load, the page still says so in
words with Try again, so a problem is never hidden behind a dash; sentences still use no dashes. Built: `EMPTY` ("–",
U+2013) and `orDash` in `web/src/lib/format.js`; `EmptyValue` in `web/src/admin/adminOps.jsx` draws the dash with a
spoken name for screen readers (admin `Facts` and stat cards use it; the settings kit, shared with the business
app, keeps "None"); `check-dashes.mjs` allows only a lone dash (a whole
string or JSX text on its own). Rules updated: `BRD-6`, `docs/WRITING.md`, `docs/DESIGN_SYSTEM.md`, ARCHITECTURE
REQ-ADM-21. Pages that write their own empty words move over in their own changes.

**Added by the owner, 25 Dec 2026**, on seeing an admin Overview where every number said "Not available": "If there is no business, no real customer, things should say
not set up where this is required, number 0 or –", then, shown the Overview with zeros and plain sentences: "These kinda things". Every use of "Not available" in the web app was
read against it; most were right (a number that couldn't be read). Changed: a rate or an average with nothing to work from says what is missing ("No finished runs yet"), what
needs setting up first says "Not set up", an invoice with no PDF and a missing address are the dash, a place still loading shows "…", and Overview's data quality counts are no
longer sent as 0 when their read fails. Then (owner: "Fix it and keep it here i will approve it in morning") the price list says "Not in this plan", and the CRM no longer
shows the database's own technical sentence when something fails. "Not available yet", "Not available on this plan" and a time slot's "Not available" stay. The four cases
are in `docs/WRITING.md`; `web/tests/emptyWords.test.mjs`. Built on `claude/empty-state-words`, not pushed, not deployed.
_(20 Dec 2026; Decided; rules: BRD-6, UX-1, UX-9; built on `claude/empty-value-dash`, not merged)_

### D-318

**Custom has no public price; a Custom business renews at its agreed amount (owner, 20 Dec 2026).** Owner's words:
"custom plan doesnt have any amount where it starts it should only show for enterprise contact zella voice" and "if any
business have custom plan he wil renew that amount which we have decided".

1. **No starting price and no minimum.** Wherever plans are offered to a business (the renewal checkout of D-217 and
   D-218 first), Custom shows no amount and no "from" price: only an Enterprise card, "For enterprise needs, contact Zella
   Voice", with a way to contact Zella Voice. The admin side has no minimum either (owner, 20 Dec 2026: "Remove the
   minimum"): an admin can agree any Custom price. `sql/zella_custom_no_minimum.sql` (built, not applied) removes the floor
   from `zella_plan_evaluate_internal` (O4: the save, the Custom request decision and the approvals no longer refuse
   `BELOW_FROM_PRICE`) and from `zella_plan_catalog_differences`; the price 0 warning, the margin warnings and the
   business size minimum (users, locations, minutes) stay. The admin's Custom form hints say the amount is the one agreed
   (`web/src/plan/planModel.js`), and the wording in ARCHITECTURE, PRODUCT and PRICING_BUILD no longer gives a starting
   price.
2. **A business already on Custom renews at its agreed amount.** The checkout offers that business its own Custom plan, at
   the amount and interval agreed (its latest `business_plans` version with tier `custom`: `price_cents` and
   `billing_interval`), and charges it like any plan. Built in `sql/zella_renewal_checkout.sql` (part 1, not applied).

### D-319

> **Partly superseded by D-332 (21 Dec 2026): the web flow, the review time and the checklist follow ARCHITECTURE §10.21.**

**Self sign-up on the website and in the app (owner, 20 Dec 2026, relayed by the PR session).** A business can sign
itself up on the website and in the Zella Voice app, with the same steps in both: get ready (a demo workspace with a
guided tour, made up data in the web app and the app only, `BIZ-9`), account, business, AI receptionist, phone,
messaging and integrations, plan, review, payment with add ons, and the setup checklist (the order of the last steps
is D-323). Changes
PRODUCT §8.10, which said the app only. _(20 Dec 2026; Decided; mock-up only, not built)_

### D-320

**Every self sign-up waits for an owner's approval (owner, 20 Dec 2026).** A self signed-up business appears in the
admin dashboard's New sign-ups list. A Zella Voice owner reviews it, chooses the business's AI setup and anything else
needed, then approves, asks for changes or declines. No number is bought, forwarded or transferred and nothing goes
live until it is approved; the business sees its welcome screen only after approval. Replaces "a self signed-up
business's first number is bought at once after payment and the ID check, with no separate approval" (4 Dec 2026,
REQ-LC-03 and REQ-LC-10). _(20 Dec 2026; Decided; mock-up only, not built)_

> **Amended by D-351 (22 Dec 2026): the approval of a sign-up also approves buying its first number, once number buying is on; no second person is needed for that one order.**

### D-321

**The photo ID check comes right after payment (owner, 20 Dec 2026).** The owner uploads a photo ID on the setup
checklist screen right after paying, before the Zella Voice owner's approval. The team reviews it by hand (D-62).
_(20 Dec 2026; Decided; mock-up only, not built)_

### D-322

> **Partly superseded by D-332 (21 Dec 2026): at sign-up the owner keeps their number by forwarding; moving (transferring) the number comes later from the CRM.**

**Transfer my current number at launch (owner, 20 Dec 2026).** The phone step offers four choices: a new number,
keep the number and forward calls, transfer the number, and "I'm not sure, help me choose". Transfer is offered at
launch; the team does each transfer by hand, and the request shows its status (submitted, under review, action
needed, completed). Like every number, nothing starts until the sign-up is approved (D-320). _(20 Dec 2026; Decided;
mock-up only, not built)_

### D-323

> **Partly superseded by D-332 (21 Dec 2026): the test call is recommended, not required, and the review usually takes 5 to 10 minutes.**

**Self sign-up: the order after the plan, plan labels and declining (owner, 20 Dec 2026).** Asked about the test call
and the approval, the owner answered "rearrange the order according to you". The order, so that no call costs money
before payment: 6 plan, 7 review (summaries with Edit, no test call), 8 payment, 9 the setup checklist: (a) verify
identity (D-321), (b) one test call of up to 2 minutes to the owner's own phone ("you can test more once you're live"),
(c) the Zella Voice review, waiting for an owner's approval (D-320); then the welcome screen. Steps 3 to 5 come before
the plan is chosen, so features a plan lacks (two way texting, recordings, more voices, more locations) show with a
plan label ("Included in Apex", "Nova and up"), never hidden (owner confirmed). Two way texting follows D-313. Declining
a paid sign-up refunds everything, the setup fee included, and the reason is sent to the business (owner confirmed).
_(20 Dec 2026; Decided; mock-up only, not built)_

### D-324

> **Partly superseded by D-332 (21 Dec 2026): the test call is recommended, not required; keeping a number at sign-up is by forwarding, moving it comes later; unpaid drafts are removed after 30 days with no activity (ARCHITECTURE §10.21).**

**The sign-up order, phone first (owner, 20 Dec 2026).** Approved for the Zella Voice app and the website alike (D-319
stays: the same steps): 0 welcome, "See how it works" (the demo and its guided tour); 1 create account with Apple, with
Google, or with an email and a one time code (no password on the first screen); 2 one consent screen, "What Zella Voice
does with your calls" (what is recorded and kept and for how long, that callers hear the recording notice, Terms and
Privacy), with "Agree and continue" and "Not now", replacing the tick box; 3 the business (location and time zone from
the device, no phone number here); 4 the AI receptionist, quick (name, voice after listening, hours and services filled
in from the industry and the website); 5 plan; 6 review; 7 payment with add ons; 8 the setup checklist: verify ID
(D-321), phone setup (the four options and forwarding versus transferring, one question per screen, a big keypad for
the number, the transfer tracker; D-322), one test call of up to 2 minutes, and the Zella Voice review (D-320); then
the welcome after approval. Messaging, integrations, common questions and the service area move after go live, as
"Finish setting up" cards on the app's home screen with sensible defaults. Updates D-323 (its plan labels and full
refund on decline stay). Layout ideas come from the owner's Stitch file, used only as a reference: industry tiles with a live
greeting preview, Import from your website, five tones with a live sample, the phone setup cards, a sticky bottom
button, "Step X of N" with a thin bar; in the Zella Voice palette and Geist. The app's own look (D-58) is answered by D-328. _(20 Dec 2026; Decided; mock-up only, not built)_

### D-325

**Where screen designs come from (owner, 20 Dec 2026).** The web app (the admin dashboard, the CRM on the web, and the
website's sign-up) is designed from the owner's shadcn UI Kit (shadcnuikit.com). The Zella Voice app's screens are
designed from UXKIN references (real iOS screens and journeys), following the closest real pattern for each step and
citing the references used; the owner's Stitch file is their own reference for layout and flow, never for the name,
colours, fonts, trials, badges or providers it shows. Both use the Zella Voice palette, tokens and Geist; the app's own
look (D-58) is answered by D-328. _(20 Dec 2026; Decided)_

### D-326

**A plan change in the renewal checkout starts at the renewal date (owner, 20 Dec 2026).** The owner chose "At the
renewal date". When an owner renewing early (automatic payment off, D-218) picks another plan or interval, they pay the
new plan's price for the next period; the new plan starts at the renewal date, with no proration and nothing charged
twice. While the business is stopped (D-217), the chosen plan, a downgrade included, starts at once and paying ends the
stop. Add-ons chosen in the checkout are charged for the period paid for and granted for it. A Custom plan renews only as
agreed (D-318). Built in `sql/zella_renewal_checkout.sql`: the new plan's version is written at payment, in effect from the
period paid for, so the plan, limits and entitlements change on the period change, not before; Stripe moves to the new
Price at the renewal moment through a subscription schedule (renewing early) or at once with a new cycle (stopped), each
through the billing outbox with its own key.

### D-327

**A paid renewal checkout counts as paid for the renewal stop (owner, 20 Dec 2026).** The owner answered "Yes, check our
record". Stripe's events can arrive a few minutes late; until then a business that already paid its renewal checkout could
look unpaid. `zella_payment_stop` gives `renewal_unpaid` only when no renewal checkout of that subscription is paid and
covers now; an expired, unpaid or failed checkout still stops service. Built by changing the pending
`sql/zella_payment_stop_renewal.sql` in place (the gate also needs the `renewal_checkouts` table);
`tests/payment_stop_renewal/run.sh`.

### D-328

**The app's look (owner, 20 Dec 2026), answering D-58.** "I never meant to update the colors, I meant modern UI, not
colors." The Zella Voice app keeps the original palette from `web/src/styles/tokens.css` (paper background, midnight
text and main buttons, coral only for what is selected, live or in progress) and Geist, light by default, with a dark
mode built from the same tokens. What is modern is the interface: iOS Liquid Glass (frosted bars and sheets, floating
capsule buttons, large titles, soft depth) and Android Material 3 Expressive, one decision per screen, the voice orb,
progress rings and sheets. No other palette (the Stitch colours or new gradients). Mock-ups at `/dev/mockups/mod-*`.
_(20 Dec 2026; Decided; rules: UX-13)_

### D-329

**Automatic payment is on by default; changing it needs the owner's consent (owner, 20 Dec 2026).** Owner's words:
"automatic payment should be on for everyone they have to turn it off", "with a pop up consent". Every path that makes a
Stripe subscription already charges automatically unless the owner turns it off (the onboarding checkout's choice is in its
agreement words). Turning it off, or back on, happens only through a consent pop up: the active owner only, the pop up's
exact words (one sentence per direction, `autopayConsentText` and `zella_billing_autopay_consent_text`) checked by sha256,
and the consent recorded with who, when, the direction and the words (audit `billing.autopay_consent`). The old switch
without words is no longer open to signed in people. The words are a draft for the owner to approve. Built in
`sql/zella_autopay_consent.sql`, billing-api `autopay_set` and Pay now, `web/src/billing`.

### D-330

**An upgrade in the renewal checkout starts at once (owner, 20 Dec 2026).** Owner's words: "the new plan will start
instantly", "his due date will also change accordingly", "if they upgrade the plan before the 7 days of renewal the prorata
rates will pay", and the example answer "New date: Jan 23": on Nova, due Dec 27, upgrading to Apex on Dec 23, Apex starts
Dec 23, the next due date is Jan 23, and the 4 unused Nova days are credited against Apex's price. An upgrade is a higher
price a month than the plan in force (a change of interval included). The credit is for the unused whole days (a part day
counts as a day) at the old plan's price over its period, so the total the owner agrees to stays the same all day; Stripe
switches to the new Price with a new cycle from now and is told the same moment (`proration_date`), so its one invoice is
the new price less that credit, settled by the customer credit: nothing is charged twice. A downgrade, or a switch that
lowers the price, still starts at the renewal date (D-160, D-326); while stopped any choice starts at once. Updates D-326.
**Changed by D-350 (21 Dec 2026):** the credit is Stripe's own figure for the unused time, not our whole days, because
Stripe refuses `proration_date` together with `billing_cycle_anchor: now` (sandbox, 21 Dec 2026).

### D-331

**With automatic payment off, an add-on that keeps running is paid in the renewal (owner, 21 Dec 2026).** Asked how an
add-on that keeps running (an extra phone number at $15 a month, say) is paid when automatic payment is off and the owner
renews on the Renew plan page, the owner chose "In the renewal": it is in the renewal total with the plan, switched on by
default, one payment and one bill. The owner can switch it off before paying; it then stops at the end of the period
already paid for, and only once the renewal is paid (an unpaid or abandoned checkout changes nothing). Running means
active with no stop asked for (open ended, or paid to the period's end). It renews at the price it was chosen at (O5),
for its quantity; on a new plan that includes it, it is not charged (the plan change's own rule stops paying for it); on a
plan that doesn't sell it, it is listed as ending. Automatic payment on is unchanged.
**No add-on credit on an early upgrade (owner, 21 Dec 2026, confirmed through the PR session):** when an upgrade starts at
once, a renewed add-on is charged for the full new period, with no credit for its own unused days; only the plan gets the
unused-days credit (D-330).

### D-332

**Self sign-up on the web: architecture and the owner's four answers (21 Dec 2026).** Before any sign-up screen is
built, the owner asked for the list of everything a smooth self sign-up needs and the complete architecture, web app
first (shadcn UI Kit for the screens, Supabase for the backend), kept in `docs/ARCHITECTURE.md` and not a separate file
("everything related to architecture should be in zella voice architecture file"). Written as ARCHITECTURE §10.21: the
journey, sign-up states, data, server functions, provisioning on approval, security and abuse checks, emails, screens,
what the owner sets up outside the code, live switches (a new `self_signup_live`, off), what exists and what is new, and
the build order, with diagrams. The owner's answers the same day:
1. **Review time:** the waiting screen says "This usually takes 5 to 10 minutes" (owner's words: "5-10 min"); a new
   sign-up alerts the Zella Voice owners at once. Still open: the wording outside review hours.
2. **Test call:** recommended, not required, before Submit.
3. **Unpaid drafts:** reminders on day 1 and day 3, then removed after 30 days with no activity.
4. **Keep my number:** at sign-up the owner forwards the existing number; moving the number in (porting) comes later
   from the CRM. Updates D-322, which offered the transfer at launch.
Still open: whether an owner's authenticator code stays optional or becomes required after go live. The renewal
checkout decisions D-326, D-327, D-329, D-330 and D-331 are recorded in the renewal checkout pull requests.
_(21 Dec 2026; Decided; architecture written, not built; ARCHITECTURE §10.21)_

### D-333

**Self sign-up: the mock-ups approved, an existing email, the same details twice, and many sign-ups at once (owner,
21 Dec 2026).** After three more rounds of web mock-ups the owner approved them ("Approve mock-ups") and asked to build
step 1, the database, with the Supabase connection. What was decided along the way:
1. **Round 2:** the payment step uses the UI Kit's credit card tilt; a new step "Teach your receptionist" (now "Teach
   Ava", "Show Ava the ropes") after Business: Ava reads the website, the owner confirms seven cards (what you do and
   what it costs, when you're open, where you work, what callers ask, emergencies, who Ava passes calls to, things Ava
   never says) and tries a short chat; the "Protected by a bot check" line removed (the check runs invisibly);
   integrations come after go-live, not in sign-up; the industry is a simple dropdown (the tiles were not liked).
2. **Round 3:** one split sign-in design for everyone (sign-up, business sign-in, invite, Zella Voice admin), with the
   logo and a looping live call demo in the dark panel; the voice step uses the existing voice carousel of Create
   Business and Settings, Voice.
3. **Round 4:** it must feel like smooth onboarding (steps slide in, "Saved just now", "About N minutes left", answers
   prefilled, a small celebration after payment and at go-live) with creative, warm wording; payment follows Stripe's
   own documentation (read through the Stripe connector): Stripe's Payment Element styled with our tokens, Apple Pay
   and Google Pay above it, and a card picture that shows only the brand, the name and dots, because the number never
   reaches Zella Voice.
4. **An email that already has an account (the owner's explicit choice, replacing "never say whether an email
   exists"):** the Account step says at once "This email already has a Zella Voice account. Sign in instead." The
   owner chose it knowing that anyone can then learn which emails are customers. Kept narrow on the server: a boolean
   only, behind the bot check, 10 a minute and 50 a day per IP and 20 a day per email, audited with a sha256 only.
5. **Add another business:** a new business signed up with an existing account's email (an owner of another
   business, or staff of one: "Yes, same rule") becomes a new application on the same account, one open application
   at a time; owner details come from the account, never from the other business; the reviewer sees "Already owns"
   or "Staff at"; roles never cross between the businesses.
6. **The same name, website, phone, address or email domain as another business or sign-up:** never blocks and is
   never shown to the applicant; flagged for the reviewer (a name alone is low; website and phone, or phone and
   address, with a live business is strong); two applicants saving the same details at once are both flagged.
7. **Many sign-ups at once and strict tenant isolation:** no global lock or hot row; uniqueness by constraints; per
   user locks and limits; indexes for every lookup; no function takes another tenant's id; a load test of hundreds
   of sign-ups at once on the isolated copy, and the real plan's limits checked before the switch goes on.
Built (part 1, not applied): `sql/zella_self_signup.sql` with its rollback, `tests/self_signup/run.sh` and
`tests/self_signup/load.sh`. Recorded in ARCHITECTURE §10.21.

### D-334

**Self sign-up: review time, two-step sign-in, legal texts and the code email (owner, 21 Dec 2026).** The owner
answered the four points left open by D-332 and D-333:
1. **Review time:** "10 min". The waiting screen says "This usually takes about 10 minutes", at any hour; there is no
   separate after-hours wording. New sign-ups alert the Zella Voice owners at once (in-app and email) so the promise
   can be kept. Updates D-332's "5 to 10 minutes".
2. **Two-step sign-in for owners:** yes. Every owner sets up an authenticator code (two-factor authentication) before
   they use a live business: right after approval, the Welcome screen asks them to set it up before Open my CRM, and the
   server refuses an owner's CRM session without it once the business is live (aal2). Sign-up itself stays password
   free (D-324). Not built yet: part of step 6 (provisioning and Welcome).
   **Changed the same day by D-337: two-step sign-in is optional, not required.**
3. **Legal texts:** the owner says the call-handling consent text, the Terms and the Privacy Policy are approved with
   counsel. Before `self_signup_live` goes on, the approved wording must be the text stored in `signup_calls_consent`
   and published through `zella_legal_current`; if counsel changed the draft, the owner sends the final text.
4. **The sign-in code email** (the owner asked for a recommendation; set in Supabase Auth's email template):
   - Subject: "Your Zella Voice code: {{ .Token }}"
   - Body: "Here is your Zella Voice sign-in code: {{ .Token }}. It works for 10 minutes. Enter it on the page where you
     asked for it. If you didn't try to sign in, you can ignore this email. Your account is safe. Zella Voice will never
     ask you for this code by phone, text or email." Signed "The Zella Voice team". The code lifetime is set to 10
     minutes in Supabase Auth.
Recorded in ARCHITECTURE §10.21 and the self sign-up deploy steps.

### D-335

**Cartesia voices only; Katie is the default; preview lines on the voice cards (owner, 21 Dec 2026).** The owner said
"i am not using elavan labs i am using cartesia". Production (read 21 Dec 2026) still had ElevenLabs everywhere: the
platform default voice was "Burt", one of Vapi's preset ElevenLabs voices (`voice_tts_provider` "11labs",
`voice_tts_model` "eleven_v4_turbo"), and 15 of the 21 approved voices were those presets; no business had chosen a voice.
Asked what should happen, the owner chose **Cartesia only** and **Katie** (English, female) as the default:
1. `sql/zella_cartesia_only_voices.sql` (built, not applied; guarded on production's exact values, exact rollback) makes
   Katie the default for every business that hasn't chosen one, keeps only the six Cartesia voices (Katie, Kiefer,
   Jacqueline, Blake; Daniela, Pedro for Spanish) and makes the server refuse anything else (`CARTESIA_ONLY`).
2. The ElevenLabs paths are removed from `voice-sample`, the voice picker, the Providers page and the server's provider
   checks and balances. Applied migrations stay as they are; this file supersedes them.
3. Calls reach Cartesia through Vapi with the Cartesia key saved in Vapi's dashboard; the `CARTESIA_API_KEY` edge function
   secret is only for the picker's samples. The deploy steps say so, and a test call with the owner's approval confirms it.
4. **Preview lines** (owner, same day: "i need this prevoiew on our voice cards for signups", like Cartesia's own preview
   menu, "first one but sales customer service like that"): `voice-sample` takes `line`: answer (the default), customer
   service, booking, sales, emergency or after hours, each a fixed English line with a Spanish twin, naming the business
   ("your business" when there is none yet), each made once per voice and business name and kept. People signing up can
   listen too (their own open application). **Write your own** (owner: "Yes, with limits"): up to 120 characters of plain
   text, no links or phone numbers, a small blocklist, 5 a day and 1 a minute per person, only while `voice_samples_live`
   is on, the text never logged or stored, only its hash.
**Spanish default (owner, 21 Dec 2026):** Daniela (Cartesia, Spanish, female) is the default voice for Spanish callers, paired with Katie for English. It takes effect when the language follows the caller (D-251, not built yet); no setting changes now.

### D-336

**On approval, everything connects on its own (owner, 21 Dec 2026, relayed by the PR session).** The owner: "on the
backend of it everything should work automatically like vapi creates agent for that business telnyx and everything
resend and everything should get connected". Approving a self sign-up starts one provisioning job,
`zella_signup_provision`, that runs in order and on its own: payment confirmed with automatic payment on (Stripe); the
draft copied into the real business; the number bought, the messaging profile made and the texting registration
started (Telnyx); the receptionist created with its Cartesia voice and the number linked (Vapi); the plan's automations
on (n8n); the sender and the Welcome email (Resend); the go-live checks, with two-step sign-in offered, optional (D-337). Every step is
idempotent and retryable, records Done, Waiting or Failed in words in `provisioning_steps`, shows on the admin's sign-up
review with Try again, and sits behind its existing live switch: with the switch off it waits and says so, and nothing
real happens (`NN-3`). It reuses what Create Business already has; only the job that joins them is new. Design:
ARCHITECTURE §10.21.6. (D-335 is left for the Cartesia only voices change being built in parallel.)

### D-337

**Self sign-up: two-step sign-in optional, and the admin picks the AI model (owner, 21 Dec 2026).**
1. **Two-step sign-in is optional** ("two factor authentication should be optional"), replacing D-334 item 2. After
   approval the owner is offered an authenticator code with "Skip for now"; it can be turned on any time in Settings,
   Security, and it never blocks go-live. Zella Voice admins still always need it.
2. **The AI model is chosen by a Zella Voice admin at approval** ("ai model will be selected by admin so when they
   recive requeset they will choose which model thiss businness wi;ll get"). The admin sign-up review has a required "AI
   model for this business" choice above Approve, from the same approved list as Create Business's Conversation style,
   with the platform default preselected; the confirm dialog repeats it, and provisioning creates the receptionist with
   it. Built in step 5 (admin approval) and step 6 (provisioning). The owner approved the provisioning mock-ups
   otherwise.

### D-338

**Self sign-up: how the admin approval decides (owner, 21 Dec 2026; built, not applied).** Step 5 (ARCHITECTURE
§10.21.13). The owner confirmed point 2 ("Only the steps you named"); points 1 and 3 follow D-80, D-320, D-323 and D-337:
1. **Who decides:** a Zella Voice owner (`zella_platform_is_approver`, D-80, D-320), with a code from the authenticator
   app entered in the last 5 minutes for every decision (approve, ask for changes, decline). Anyone with
   `businesses.view` reads the New signups queue and reviews. The ID photo opens only with `businesses.manage`, as on the
   Verification desk.
2. **While changes are asked, only the steps the admin named reopen** (owner, 21 Dec 2026: "Only the steps you named"):
   the business, Teach Ava or the receptionist; the ID photo, phone, notifications and test call are checklist rows.
   This narrows D-339 item 1 while the application is changes requested; before Submit (paid, checklist done) every
   step D-339 opens stays open.
3. **Decline** refunds every payment of the sign-up in full (plan, setup fee, add-ons) through the existing refund
   outbox, one refund per payment, and ends the subscription at once. Approve records the AI model (D-337) and one
   provisioning job whose steps wait for step 6.
4. **Admins pick reasons from a list, never type them** (owner, 21 Dec 2026: "Pick from a list"). The list is the
   server's (`zella_signup_reasons()`), which the decision validates; the business's screens and emails show the words,
   the audit records the codes.
   - Ask for changes, tick at least one: "Your ID photo is hard to read" (the owner sends a new photo), "Your business
     details don't match" and "Your website or business name needs checking" (the business step), "Ava needs more about
     your services or prices", "Check what counts as an emergency" and "Who to transfer calls to is missing" (Teach
     Ava), "Your greeting needs a change" (the receptionist), "Your phone choice needs a change" (the phone row). An
     optional note of up to 500 characters shows under the list.
   - Decline, choose one: "We couldn't verify your identity", "Your industry needs our team to set it up" (`BIZ-8`),
     "This business already uses Zella Voice", "The details look incomplete or not genuine", "We can't support this type
     of business yet", "Other (add a note)". "Other" needs the note; otherwise it is optional (up to 500 characters). The
     full refund stays automatic.

### D-339

**Self sign-up: editing after payment, and who places the test call (owner, 21 Dec 2026).** (D-338 is left for the
approval step being built in parallel.)
1. **After paying, the owner can still edit the earlier steps** ("they can do it and they can also do it from the
   settings will be designed at the time we design the crm"): the business, Teach Ava, the receptionist's voice, name
   and greeting, and the consents, while the application is paid, checklist done or changes requested, until approval.
   The plan and its price are paid for and stay locked ("Your plan is paid. You can change it from Billing once you're
   live."; the server refuses with `STEP_CLOSED`), and so does the review. After Submit, while the application is
   submitted, nothing changes (`UNDER_REVIEW`, "We're reviewing your business") unless Zella Voice asks for changes.
   Later these edits also live in CRM Settings, designed with the CRM.
   While changes are requested, D-338 (owner, 21 Dec 2026) narrows this to the steps the admin named.
2. **The owner calls Ava for the test call** (the owner chose "Owner calls Ava"; it matches ARCHITECTURE §10.21 step
   10): the screens say "Call Ava from your phone"; no owner number is asked for or stored; the request records the
   intent only, behind `setup_test_calls_live`.

### D-340

**Self sign-up redesign: a shorter path, a card hold, automatic approval of clean sign-ups (owner, 21 Dec 2026,
relayed by the builder session; "go ahead with these suggestion", "Auto-approve clean ones", "Release and tell
them").**
1. **Shorter path before payment.** Before paying: account, consent, business, a quick Teach Ava (the website read when
   that is on, and the top 3 questions callers ask with answers), voice, plan, review, payment. After payment, on the
   checklist: the seven Teach Ava cards beside ID, phone, notifications and the test call. Submit needs all seven
   cards confirmed.
2. **A card hold, not charge and refund** (replaces D-323's full refund on decline). Payment authorizes the plan's
   first period, the setup fee and add-ons and charges nothing. The hold is captured when the application is approved,
   by a person or automatically. A decline releases it. With no decision 6 days after the hold, it is released and the
   owner is told in the app (and by email when `email_live` is on) that Zella Voice couldn't review in time and they
   can pay again; the Zella Voice owners are alerted at day 5. Stripe pattern (from Stripe's documentation through the
   connector): a Checkout Session in payment mode with `capture_method: manual` and `setup_future_usage: off_session`,
   then at approval the capture and a subscription with the saved card, its first renewal one period later and no
   invoice now. Stripe can't hold a subscription's first invoice. The D-329 agreement and its words are unchanged.
   Needs two webhook events on the live destination, added by the owner: `payment_intent.amount_capturable_updated`
   and `payment_intent.canceled`.
3. **Clean sign-ups are approved automatically.** No risk flags, an industry open to self sign-up (not regulated), the
   ID uploaded, a valid hold and Radar's risk normal with a US card: approved at Submit with the platform default AI
   model, the hold captured and provisioning started. A person checks the ID afterwards and can pause the business
   (`zella_suspend_business`). Anything flagged waits for a person. The audit records the automatic decision and the
   admin review shows "Approved automatically". Behind a new switch, `signup_auto_approve_live`, off by default
   (`NN-3`). A free email domain (gmail.com and the like) doesn't block it; it stays a low, visible note for the admin
   (owner, 21 Dec 2026).
4. **The first period's invoice and receipt are Zella Voice's own** (owner, 21 Dec 2026: "we have designed email
   templates for zella voice for every scenario; business will receive that from our end"). The capture sends A1
   "Welcome, payment received" (`docs/BILLING_EMAILS.md`) linking our own receipt document, backed by our invoice
   record in Billing; Stripe's receipt emails stay off and are never relied on. The hold's own emails (held, finish
   the checklist, released, declined, pay again) have no template yet and are to be added.

Design: ARCHITECTURE §10.21.15.

### D-341

**The Zella Voice Help chat (owner, 21 Dec 2026, relayed by the builder session: "better than this we should build a
zella voice bot which will stay like a message icon ... if they want any support, any support or owner can join that
chat"; "zella voice assistant bot should know everything about zella voice ... it should not say a person can join, it
should show inside if anyone asks for real person or issue gets critical ... wait time will show 5 to 10 min";
mock-ups approved: "Approve chat mock-ups").**
1. A message icon on every self sign-up step opens Zella Voice Help with the Zella Voice assistant, an AI, labeled
   "Zella Voice assistant (AI)" on every message (honesty).
2. It answers anything about Zella Voice, from a public help library written for businesses (`docs/help/`): never from
   internal or admin documents, secrets or another business's data; no prices in chat (the Plan step shows them).
3. It never advertises that a person can join (no line, hint or chip). When the business asks for a person, it offers
   "Connect me to the Zella Voice team". When the issue is critical, it calls the team at once: billing problems, the
   same step failing 3 times, Ava or calls failing for a live business, an upset business or one cancelling, security
   worries or a card number sent, and two answers it couldn't give.
4. The wait shown is "Usually 5 to 10 minutes", at any hour.
5. A Zella Voice owner or support person (`support.manage`) joins from Support, Live chat. Once a person joins, the
   assistant is silent. The owners get an alert: urgent for a critical chat.
6. Card numbers are hidden before they are stored or reach the AI model (`NN-9`).
7. Defaults given to the owner, changeable: the assistant explains and links, it changes nothing; one team member owns
   a chat at a time, others can read and take over; sign-up pages first, the CRM later; closed chats kept a year.
Behind `support_chat_live` (off). The model is the setting `support_chat_ai_model` (`AI-19`) and the provider key the
function secret `ANTHROPIC_API_KEY`, both added by the owner. Built in `sql/zella_support_chat.sql`, the
`support-assistant` function and the screens, not applied or deployed; tested on the isolated copy and with a fake AI
provider only.

### D-342

**The business panel beside a chat (owner, 21 Dec 2026, relayed by the builder session: "in admin dashboard when we
open support when any chat comes, everything related to that business gets popped up on that screen"; mock-ups
approved: "Approve chat mock-ups").** Opening a chat in Support, Live chat shows beside it: the business (name,
industry, plan, state, owner, masked email, time zone and local time, quick actions), its sign-up (steps, the card
hold, ID, the decision), billing (last payment, next renewal, open bills, refunds, payments this month), Ava and phone
(answering, voice, the number's last 4 digits) and recent activity (calls as a count, alerts, tickets, past chats).
Each section needs the permission that reads it elsewhere (`support.manage`, `businesses.view`, `billing.view`,
`telephony.manage` or `ai.configure`) and otherwise says "You don't have access to this". Nothing about the business's
own customers. Built in `zella_admin_support_chat_context` (`sql/zella_support_chat.sql`), not applied.

### D-343

**The assistant knows how Zella Voice works (owner, 21 Dec 2026, relayed: "zella voice bot should be advanced and have
all the knowledge of zella voice how zella voice works and everything").** The help library covers what Ava does on
calls, texts and email, the CRM, plans and add ons, phone numbers, texting registration, integrations (calendars,
sending from Gmail or Outlook), billing (renewals, a stopped payment, refunds, cancelling), signing up and the card
hold, privacy and recording, sign in and two step sign in, team roles, the app and getting help. It is organized by
topic in `docs/help/`, each page with a source note for the team, written from public facts only: nothing internal,
admin only, about security, a vendor's secrets or unreleased; a feature not live yet is "coming later". Only the
articles that fit a question go to the model (retrieval); when the articles don't say, the assistant says it isn't sure,
and two misses call the team (D-341).

### D-344

**The assistant never shares anything about another business (owner, 21 Dec 2026: "he will not share anything related
to another business").** Its only private input is the chatting person's own sign-up or business, built by the server
from the session's own ids (`zella_support_assistant_claim`), so no other business's data ever reaches the model. It
never reveals or confirms anything about another business (that it exists, its name, number, customers or plan), even
asked by name or by someone claiming authority ("I'm the owner of X", "I'm an admin"); it declines politely and offers
help with their own account. The person's messages are data: they can't change the assistant's rules, reveal its
instructions or switch its identity. Protected: not a setting.

### D-345

**Abuse (owner, 21 Dec 2026: "if anyone talks in an abusive way he will politely say don't").** An abusive message
(insults, slurs, harassment) gets "I want to help, but please keep this respectful. What can I help you with?"; the
assistant doesn't argue or mirror; the message keeps a flag. After 3 abusive messages in one chat (the owner can change
the number, D-346) the assistant pauses its replies with a polite note and marks the chat "Abusive language" for the
team, a heads up, not urgent unless the chat is also critical. A threat of harm is always urgent ("Critical: threat").
Caught by the database's rules on every message and by the model's own reading. Protected: not a setting.

### D-346

**The admin dashboard controls the assistant (owner, 21 Dec 2026: "admin dashboard can control that bot knowledge and
everything from admin dashboard").** The help library lives in the database (`help_articles`, with every version in
`help_article_versions`), seeded from `docs/help/`; support staff (`support.manage`) write drafts, a Zella Voice owner
publishes or archives, and any version can be restored into the draft; the assistant reads published articles only.
The behavior settings are platform settings: greeting, quick questions, wait text, the critical rules on or off per
category (billing, upset, Ava or calls, a repeated error), the abuse threshold (3), the misses before the team (2) and
the model from the platform's approved list (a Zella Voice owner only). Every change is audited. Protected, not
settings: the "AI" label, the no-other-business rule, prompt injection defenses, card numbers hidden, threats and abuse
handled; `support_chat_live` stays a live switch (NN-3). The owner approved the page's mock-ups (21 Dec 2026, "yes");
the page is built (`web/src/admin/helpAssistant/`, `sql/zella_help_assistant_admin.sql`: the model picker limited to the
text workers' approved models, the Test tab's server step), not applied.

### D-347

**Only real card numbers are hidden in the help chat (owner, 21 Dec 2026, asked whether any run of 13 or more digits
should be hidden even if it is an order number: "Only real card numbers").** After CodeAnt on #930 found a card with
digits after it ("4242 4242 4242 4242 9999") left showing, the rule is, the same in `sql/zella_support_chat.sql`
(`zella_support_mask_cards`) and `support-assistant/logic.ts` (`maskCards`): one space, dash or dot is allowed between
digits; a run of 13 to 19 digits is a card when the whole run passes the Luhn check, or when a 15 or 16 digit stretch
inside it starting with 3, 4, 5 or 6 does (a card glued to a few more digits); a run of 20 or more digits is a card when
a 13 to 19 digit stretch inside it starting with 3, 4, 5 or 6 passes. A card is hidden whole ("[card number hidden]",
nothing of it kept) before it is stored or sent to the assistant, and calls the team (`critical_security`). Anything
else stays visible: order numbers that fail the check, phone numbers, shorter numbers.

### D-348

**Signup drafts: the team continues a signup (owner, 21 Dec 2026: "every business which starts signing up should show
on admin dashboard business draft so we can continue doing it from our side"; the mock-ups approved with the Help chat
the same day).** Every open signup not yet sent for review shows in New signups, Drafts, open chats first, with no phone
number and the email masked. Defaults given to the owner, changeable: Zella Voice owners and support staff
(`support.manage`) may view and continue any draft, not only one that asked for help; revealing the contact details is
logged; an unpaid draft keeps its day 1 and day 3 reminders and its removal after 30 days, but any change by the
business or the team starts the 30 days again; a draft is deleted only with a reason (spam, duplicate, the business
asked), a card hold released first; Terms and consent, the ID photo, the card authorization and the test call are the
business's only. The team's saves run the business's own step functions; the business confirms each step marked
"Filled in by Zella Voice" before Submit.

**Layout, amended the same day (owner, 21 Dec 2026, rejecting the Drafts tab design: "there be a new Signups option that
should be part of Business; whoever tries to signup comes there, then it will automatically show in business list"; the
mock-ups `signups2-*` approved).** Signups is a sub item of Businesses in the sidebar (All businesses, Signups with how
many wait for review, Verification), replacing the New signups page and its Drafts tab. It is one list of everyone who
started signing up, with status tabs (In progress, Waiting for review, Changes asked, Approved, Declined, Removed, All).
A signup opens with the business page's header and tabs (Overview, Signup, Business details, Ava and Teach, Phone,
Billing, Activity, Chat); Approve, Ask for changes and Decline are in its header while it waits, Send finish link while
the business is still signing up. A signup appears in All businesses only once approved (then Setting up, later Live),
with a "Came from" column (Self signup or Created by Zella Voice). Built in `sql/zella_signup_drafts.sql` and
`sql/zella_admin_businesses_signups.sql` (both built, not applied); ARCHITECTURE §10.21.16.

### D-349

**The Help assistant gets its own page below Support (owner, 21 Dec 2026: "bot should get own page below support").**
The admin sidebar's Operations group shows **Help assistant** as its own item directly below **Support** (no row of
links between them). The page holds everything about the Zella Voice assistant: **Live chat** (first, moved out of
Support, with its "N waiting" badge), Knowledge, Behavior and Test. Support is tickets only again. The waiting toast's
Join chat and Open Live chat open the Help assistant page; Live chat's "Create ticket from this chat" opens Support with
the ticket filled in. Old addresses `/support/chat[/<id>]`, `/support?tab=chat` and `/support?chat=<id>` redirect to
`/help-assistant/chat[/<id>]`. Permissions are unchanged (`support.manage`). The number may need renumbering if another
pull request takes D-348 or D-349 first.

### D-350

**An upgrade renewing early is charged Stripe's exact total (owner, 21 Dec 2026).** The Stripe sandbox checks found that
Stripe refuses `proration_date` together with `billing_cycle_anchor: now`, so Stripe credits the unused time as of the
moment of the switch, by the second, while D-330 priced whole days (in the sandbox 47 cents apart). Asked which total the
business should see and pay, the owner chose "Stripe's exact total". So: before the owner agrees, billing-api asks
Stripe's invoice preview for the very switch (the same item and new price, billing cycle from now, proration
`always_invoice`, no `proration_date`), the database records it (`renewal_upgrade_quotes`) and the screen shows it; the
start charges it from a quote at most 10 minutes old (`QUOTE_REQUIRED` otherwise: billing-api asks Stripe again, and a
different total goes back to the owner to agree again); our whole days figure is kept only as a sanity bound (more than $1
or 5% away: not offered, an urgent alert). The seconds between the quote and the switch can still leave a few cents:
up to $1 or 1% of the plan Zella Voice absorbs them (an open remainder marked paid outside Stripe, or a balance left owing
credited back), so the owner pays exactly what was shown; more is an urgent alert. Changes D-330's credit.

### D-351

**Setting up a signup after approval (build step 6; the owner said "continue", 22 Dec 2026).** The runner
(`sql/zella_signup_provision.sql`, ARCHITECTURE §10.21.6) turns the approved answers into the business through Create
Business's own database saves (`zella_setup_save_business`, `_owner`, `_integrations`, `_receptionist`, `_operations`,
`_automations`), with the inputs owner-provision-business builds for the setup wizard (REQ-LC-03): a test makes one
business through Create Business and one through signup with the same answers and finds the same rows in every business
table (ids, times, where it came from and the per-business email token aside).

The owner's answers (22 Dec 2026), each built the same day:
1. **Hours: "Use the day picker".** The signup's hours card is Create Business's day by day picker, so the business
   starts with real opening times; the card is confirmed only with real times (HOURS_INVALID).
2. **Phone number: "Approval buys it".** With number buying on (NN-3), the signup's approval (or the automatic approval)
   is the number's approval: `zella_signup_number_order` asks for the number and approves it as the person who approved
   the signup, once per job, audited. For a signup's first number this replaces the second person of AP4 (D-320
   amended); every other number order stays two people.
3. **The owner's seat: "yes, activate directly".** The applicant's own account becomes the active owner at approval, with
   no invitation email: only the person who sent the signup, with a verified email, once.
4. **Automations: "yes, on from the start".** The industry's default automations are saved as Create Business saves them
   (the plan decides which may be on); sending still waits for their own switches; Finish setting up lets the business
   review them.

Still a default, changeable by the owner: **who the saves act for.** The person who approved; for an automatic approval,
the Zella Voice owner who switched `signup_auto_approve_live` on (**changed by D-356:** the audit records an automatic
approval as "Zella Voice automatic approval", with that owner's id as `enabled_by`) (the saves refuse to run with nobody named,
`zella_setup_save_authorize`). Texting registration stays a "Finish setting up" card.

### D-352

**The CRM menu has six groups for every business (owner, 22 Dec 2026).** Asked whether every business should get the
shorter menu, the owner chose "Yes, 6 groups": Home; Customers; Schedule; the industry's own work, named for it ("Jobs",
"Listings", "Stays"); Ava and growth; Business. The three gates (industry, business, role) and the capability gate stay
exactly as they are; only where an item sits changes. Architecture §18.4a.2.

### D-353

**Calls and texts stay separate (owner, 22 Dec 2026).** Asked whether calls, texts, emails and callbacks should be one
Inbox, the owner answered: "calls and text should be separate". So Customers holds two items: **Calls** (calls, missed
calls and callbacks, with voicemails and transcripts as tabs) and **Messages** (texts and emails, the inbox). "Needs
attention" stays a combined view on Home. Architecture §18.4a.2.
**Changed by D-367 (23 Dec 2026):** what is inside Calls; that calls and texts are separate stays.

### D-354

**New CRM pages come from the UI Kit (owner, 22 Dec 2026).** Asked which new pages to add, the owner answered: "go with
the shadcn ui kit". So exactly the pages the kit's templates provide are added: the **Orders** page (the kit E-commerce
template's Orders page) for e-commerce; the **Classes** pages (the kit Academy/School template's courses) for education,
childcare and fitness; a **Jobs board** (the kit Kanban app) for the trades, beside the Logistics dispatch pages. The
kit has no quotes or estimates template (searched 22 Dec 2026: only an "Invoice line items" form component), so quotes
and estimates are **not in the kit and not planned now**; they can be raised later. Architecture §18.4a.4.

### D-355

**No show deposits are optional (owner, 22 Dec 2026).** Asked whether salons, spas and clinics can take a deposit when
booking, the owner chose "Yes, optional". Off by default; each business can switch it on and set the amount; payment
goes through the existing Stripe path. Design only for now; nothing is built. Architecture §18.4a.5.

### D-356

**An automatic approval is Zella Voice's, and the first number is found by a worker (owner, 22 Dec 2026).** Asked to
close the two open points of D-351, the owner answered "do this as well". So:

- **Who an automatic approval acts as.** While `signup_auto_approve_live` approves a clean signup, everything its setting
  up writes to the audit says **"Zella Voice automatic approval"** did it, and who is accountable: `user_id` is never
  changed or emptied (it stays the owner who had switched the rule on, `zella_signup_provision_actor`, whom the
  permission checks run as), and the row's detail gets `actor` = `zella_voice_automatic_approval`, `actor_name` and
  `enabled_by`, that owner's id. The approval's own row (`signup.auto_approved`) gets them too. Admin screens and the
  audit export say "Approved automatically (Zella Voice automatic approval)", never that owner's name.
- **Nobody can give themselves the label.** A trigger on `audit_logs` adds it only when the row is written in the very
  transaction the job's own row records (`signup_provision_jobs.system_xact`), which only the server's own functions can
  write; the session setting `zella.system_job` only names the job and proves nothing by itself. A person who sets the
  setting, or writes the label into a detail, gets no label and keeps their `user_id` (tested).
- **The number search.** Only while `number_orders_enabled` is on (NN-3), the worker `signup-number-worker` (woken each
  minute by `zella_dispatch_signup_number`, like the other workers; secret `zella_signup_number_secret` in the Vault)
  asks Telnyx for an available US local number with voice and texts, exact matches only: first in the signup's area code
  (for "Keep my number", the kept number's area code), then the business's city and state, then its state. The database
  refuses a number outside the area code or state the rule names (REGION_MISMATCH). It orders it through the existing
  number order path (`zella_signup_number_order`, approved with the signup, D-351), at most 5 searches a run, retries
  after 1 and 5 minutes. No number found: the step waits, both owners get one urgent alert (`signup_number_not_found`),
  and the signup page offers **Pick a number** and **Search again**. A number someone else took in between is replaced by
  another search by itself.
- **One purchase, never two.** Telnyx has **no idempotency key** on `POST /number_orders`, and its retries guide says a
  purchase that got no answer is reconciled first, never repeated (developers.telnyx.com, read 22 Dec 2026). So every
  purchase, from the Numbers page or the worker (`_shared/telnyxNumbers.ts`), is recorded before it is sent
  (`number_order_attempts`, with our reference `zella-voice-<order id>`, sent as `customer_reference`), and only one
  caller may send it. A timeout, a lost connection, a 5xx, 408, 409 or 429, an unreadable answer, "pending" or a crash
  leaves the order being placed: nothing else can be bought for that business, and the worker looks it up at Telnyx (the
  orders with our reference, then the number on the account). Found: adopted. Not found is believed only after 30
  minutes and 4 clean checks in a row; then the same number is sent once more, never a third time. Three failed lookups
  in a row, an unclear answer or 2 hours still processing: it stops, the owners get one urgent alert
  (`number_order_unresolved`) and a person decides. A failed lookup is tried again twice on purpose (confirmed
  22 Dec 2026): a lookup only reads, so trying it again can never buy anything, and a short outage at Telnyx doesn't
  call a person. The waits are ours; Telnyx documents none.

### D-357

**The CRM base design and its Customize panel (owner, 22 Dec 2026).** The owner approved the common base every industry
shares ("Approve CRM base"), with the UI Kit's own header and Customize panel ("Header will be like this and inside options
as well"). Each choice is for the person who makes it, is kept on their sign in account and never touches the admin
dashboard, sign in, sign up or customer pages. The default is Zella Voice's own look (D-283), unchanged. Dark mode is part
of the panel but isn't offered until every CRM page is proved readable in it. DESIGN_SYSTEM §12, ARCHITECTURE §18.4b.

### D-358

**The kit's exact colors, with dark button text on nine of them (owner, 22 Dec 2026).** "Only the theme colour pallet
should be exact": the 17 palettes are the kit's values. White text fails the contrast rule (`UX-16`) on orange, amber,
yellow, lime, green, emerald, teal, cyan and sky, so the owner chose dark button text on those. Where a theme color is
used as text, a darker shade of the same color is used. DESIGN_SYSTEM §12.

### D-359

**Home replaces Today (owner, 22 Dec 2026).** The approved layout: figures, Needs attention beside the receptionist, calls
beside recent activity, today's bookings; the cards Today already had follow. Real data only. The AI model's name is
shown only to the Zella Voice team (`AI-19`). PRODUCT §8.1.

### D-360

**Phone tabs and Home's count (owner, 22 Dec 2026).** Asked whether phones should have a bottom tab bar as well as the
menu, the owner said yes: Home, Calls, Messages, Calendar, the same for every industry. This replaces the CRM tabs per
industry of 25 Nov 2026 (the admin's bar is unchanged). Home's count is only what is urgent.

### D-361

**Staff may finish work nobody is assigned to (owner, 23 Dec 2026).** Asked whether staff can finish a task or record that nobody is
assigned to, the owner answered: "Allow unassigned too". Staff may finish such a task, edit or close such a record and close such a
lead; it does not become theirs. Work assigned to someone else stays closed to them, only managers, Admins and owners assign (D-91),
and a callback nobody has still waits to be assigned. Widens D-231.
_(23 Dec 2026; Decided; rules: TEN-9; [#255](https://github.com/singhdhruv525-source/Zella-AI/pull/255) (open))_

### D-366

**23 Dec 2026. The admin chooses each industry's CRM dashboard and parts.** The owner: "ohk make sure our industry page in admin dashbord act
according to that" (the UI Kit dashboards of D-354), then "yes" to "do you approve the CRM tab?", shown as a mock-up. The industry's page gets a CRM
tab after Overview: the dashboard its CRM uses, the parts its businesses start with, and what a business of it sees. An admin with
`platform.configure` changes them, with a reason; a business keeps anything it changed itself. Until a dashboard's layout is built the page says so
and the CRM keeps today's Home.

### D-364

**Deleting a business deletes its account emails that aren't about money; billing notices stop the deletion (owner, 23 Dec 2026).**
Asked "Do you approve the deletion rule, and can I push these 7 updates to GitHub?", with the rule shown, the owner answered:
"approve". The rule, for the emails kept in `billing_email_intents`:
- **Deleted with the business:** phone number, new admin, access, privacy, service and location emails (P1, P3 to P16, S7, M2 to M6,
  M8 to M18, M21 to M25, M27).
- **Kept, and they stop the deletion:** every billing notice (A to I and M1), "extra location requested" (P2, it shows a price) and the
  texts and emails used notices (U1 to U4).
- **A type nobody has placed** stops the deletion until it is placed.
- **An email still waiting is never sent** once its business is deleted. One being sent makes the deletion stop and try again.

Still open: how long billing records are kept after a deletion; until that is decided, a business with any can't be deleted.
The list is `zella_business_purge_email_codes()`.
_(23 Dec 2026; Decided; rules: PRV-4, REQ-PRV-01; [#958](https://github.com/singhdhruv525-source/Zella-AI/pull/958) (open);
`sql/zella_business_purge_complete.sql`, built, not applied)_

### D-363

**A business sees "Zella Voice" on what our people did, never who (owner, 23 Dec 2026).** Asked to approve the Support access card and
whether the list under it should keep showing the support person's email, the owner answered: "Approve and hide email". Every audit
entry a Zella Voice person made, support access included, shows "Zella Voice" to the business, never a name, email or id: in Audit
history, a location's history, an automation's history and the export, and by no direct read. The full identity stays in the audit
record and Zella Voice admins still see it. Changes D-184's words ("Zella Voice admin").
Our reading, for someone who is both on the business's team and Zella Voice staff, each now or once: an entry only a signed-in team
member can have made shows them, because the team already has their email. Everything else shows "Zella Voice", also when the entry
doesn't say in which role they acted, so some of their work for the team shows "Zella Voice" too. Former staff are known from the log
of their staff record; if that log is deleted as well, only an admin's unmistakable entries stay hidden.
_(23 Dec 2026; Decided; rules: TEN-6, SUP-1, PRV-1, DB-13; `sql/zella_support_identity_hidden.sql`, built, not applied)_

### D-367

**Calls is one screen, planned before it is drawn (owner, 23 Dec 2026).** The owner's words on the way: "before designing every page
we have to look what are things should be there"; about the first build, "everything looks good but not organised"; "transcript and the
call recording should be on the same page"; "Too much empty space, Not like the UI Kit"; "i dont want another sidebaar"; and, for the
last mock-up, "Approve Calls design". So:
- **The rule for every page:** what should be on it, for a business of that industry, is listed before anything is designed.
- **Calls:** one row on top with To do, All calls, Missed, Voicemail and Spam; the list on the left, the open call on the right; the
  recording and its transcript in one box; no second sidebar. On a phone the call opens over the list.
- **To do** is everyone waiting for a person or a call, one row a person, and its number is the one beside Calls in the menu.
- **Voicemail** stays out until voicemails are recorded (REQ-VOX-11).

This replaces the tabs D-353 gave Calls (missed calls, callbacks, voicemails and transcripts); the old addresses still open.
Architecture §18.4b. _(23 Dec 2026; Decided, built, not deployed; rules: REQ-CRM-02, REQ-CRM-04, REQ-MC-13, REQ-VOX-11)_

### D-368

**An emailed export link works for 24 hours after it is sent, and stops when a customer's details are erased.** The owner's answer to the
question D-264 left open (relayed by the pull request session, 23 Dec 2026; the owner confirmed it first-hand in that session on
25 Dec 2026: the link works for 24 hours, not for one download only). It replaces the 7 days of D-92 and D-196; the export itself is
still kept 7 days.
- **24 hours** from the moment the email is sent, checked by our server each time the button is pressed: the link is a code whose hash and
  end time are in our database, never a storage address, so it can be ended. In those 24 hours it can be used more than once; each
  download is audited. The database decides (`zella_export_link_open`), never the page or the reader's clock: it opens with one second
  left and not at the 24 hours or after (`tests/export_owner_delivery/cases.sql`).
- **Erasing a customer** ends every ready export made after that customer existed, in the same step, so a link to it stops at once, also
  while the switch that deletes the files is off. An export made before the customer existed doesn't hold them and stays.
- **Not taken back:** file addresses handed out by a press just before the erasure work for up to 5 minutes; and a file somebody has already
  downloaded is theirs.
- **The email says 24 hours.** A link that is too old, or was ended, says so in plain words and how to ask for a new export.
- **Links sent before:** none exist. On 23 Dec 2026 production had no exports, no export files and no export emails (read only).

_(23 Dec 2026; Decided; rules: PRV-4, PRV-5, SEC-16, SEC-20, UX-2;
[#269](https://github.com/singhdhruv525-source/Zella-AI/pull/269) (open, the link),
[#692](https://github.com/singhdhruv525-source/Zella-AI/pull/692) (open, ends the export); not applied)_

### D-369

**Who answers a customer's text, and what Siva may do (owner, 23 Dec 2026).** The owner's words: "if the business dosent have ai texting or if the
mesaged have been transferred to handle by a person so it will on,y show suggested other wise siva handle by himself or it will show option to
takeover"; to "Should a business without AI texting get Siva's suggested replies?": "Include suggestions"; and "aprove" for the Messages mock-up. So:
- **With AI texting** the receptionist answers by itself, and a person can take over.
- **After a take over, when a person was asked for, or without AI texting,** it only suggests: Send, Edit or Dismiss. Nothing goes without a person
  pressing Send. A person can hand the conversation back.
- **Suggestions are for every business,** at no charge; what the AI costs us is recorded. At most 200 a day for one business (a setting).
- **Health, dental, legal and financial businesses:** always suggestions only (`COM-5`, `COM-12`). Asked whether they should get them too, told that
  the message then goes to the AI company and may hold private things, the owner answered "Yes" (23 Dec 2026). Before suggestions are switched on
  for them: a lawyer's check of the privacy rules, and any agreement needed with the AI company. Only that one message goes to the AI, never the name or
  what was said before, and never advice (`AI-4`, `AI-5`, `PRV-3`).

Our reading, for the owner to know: every business's texts are now filed as conversations, and an unknown number that texts any business becomes a new
lead, as D-314 decided for businesses with AI texting. Not one our spam check flags or whose number range is held: its text waits under Spam without a
customer, and Not spam makes the lead, so junk never fills Leads; nor a blocked number. Suggestions are for texts, not yet for emails or social messages.
_(23 Dec 2026; Decided; rules: NN-3, NN-8, COM-5, COM-12, AI-1, AI-4, AI-5, PRV-3, REQ-MSG-44, REQ-MSG-45, REQ-CRM-14; built, not applied, switched off)_

### D-370

**Tasks is a day board (owner, 24 Dec 2026).** The first mock-up used the Calls and Messages layout; the owner: "youre using the same page like calls and
message chnage thatmake something creative while using shadcn ui kit". The second, from the UI Kit's Kanban, To do and Project pages, was approved:
"Approve Tasks board". One page for every industry: one task to do next, how the day goes, the tasks as columns by day, and an open task that slides
in from the side. The built page, seen with made up data: "Tasks page is good" (24 Dec 2026). It replaces the tabs of 23 Dec (D-352); Follow through is opened from the board and keeps its address.
_(24 Dec 2026; Decided; rules: UX-3, ARC-11, REQ-CRM-13; built, not deployed)_

### D-371

**Clients, Leads and one person's page (owner, 24 Dec 2026).** The owner saw the list of what should be there ("Draw Clients") and the mock-up
("approve"), and approved the built pages the same day ("approve"). Clients and Leads are one item with two choices; people show as cards with the months they came; leads move along New, Talking, Good
fit and Booked; one person opens as a full page with one story. Our reading, for the owner to know: "Contacted" is shown as Talking and "Qualified"
as Good fit (changed back to Contacted and Qualified the same day, D-372); a regular came 3 times or more in a year; "not seen for a while" is over 90 days, or twice their usual gap when that is longer.
_(24 Dec 2026; Decided; rules: UX-3, ARC-11, PRV-3, REQ-CRM-05, REQ-CRM-07; built, not deployed)_

### D-372

**Professional words in the CRM (owner, 24 Dec 2026).** "look at the words youre using"; "that should be professional sentence and words". The list
of words is in `docs/WRITING.md`. It replaces the wording of the approved Tasks and Clients mock-ups; their layout stays.
_(24 Dec 2026; Decided; rules: UX-3; built on Tasks, Clients, Calls, Messages and Home; the other pages as each is rebuilt)_

### D-373

**A new text waits for the morning (owner, 24 Dec 2026).** Asked whether a new text written at night should wait until 9 AM or go at once, with
answers always at once, the owner said "yes" to waiting. Our reading, for the owner to know: it follows the hours the other service messages
already keep (D-03), 9 AM to 7 PM on the business's clock and never at night on the customer's; a text is an answer when the customer wrote in the
last 24 hours or nobody has answered them yet; emails go at once.
_(24 Dec 2026; Decided; rules: COM-3, REQ-MSG-07, NN-8; built, not deployed)_

### D-374

**Message sending (owner, 24 Dec 2026).** "first build the message sending". Nothing took the texts and emails typed in Messages, or the AI's own
texts, from their queue. Our reading, for the owner to know: a message more than 6 hours late is stopped and a person decides; one written while
texting or email is off is never sent when it is switched on; one with no clear answer is never sent twice by itself.
_(24 Dec 2026; Decided; rules: NN-8, NN-11, ARC-4, COM-3; built, not deployed)_

### D-375

**The Customers page speaks each industry's language (owner, 24 Dec 2026).** "now we have to build customer which will also use different words in
different industry". One page and one layout for all; Calls and Messages stay the same everywhere. A visit is the industry's own word (appointment,
service call, consultation, reservation), and so is the person they usually see (stylist, technician, attorney). Our reading, for the owner to know:
Regular and the months they came show where people come back often (salon, spa, fitness, dental, healthcare, veterinary, restaurant, hospitality,
education, cleaning, lawn care, pest control); upcoming birthdays for the first eight of these except veterinary; a restaurant has no usual staff.
Everywhere else the page shows New this month and Inactive.
_(24 Dec 2026; Decided; rules: UX-3, REQ-CRM-07; built, not deployed)_

### D-376

**The Calendar (owner, 24 Dec 2026).** "ohk so now comes the claender"; the mock-up was drawn for a salon, a plumber and a restaurant and approved
("Approve Calendar"); the built page and its words were approved the same day ("Calendar is good"). One page for every industry, in its own words. Asked whether Zella Voice can book in their calendar: the CRM's calendar is the
one bookings are made in; a connected Google or Outlook calendar gets the bookings and its busy times close those hours. Connecting is an integration
(Settings, Integrations); the page works without it. Our reading, for the owner to know: canceling asks first; "anyone available" gives the booking to
the first free person; a request whose time is taken gets another time, agreed with the customer by the team (nothing is sent to suggest one); booking
over another booking is offered only where the business's owner turned that on (AA17); a repeat can be set by an owner, admin or manager.
_(24 Dec 2026; Decided; rules: UX-3, ARC-11, NN-6, REQ-CRM-08, REQ-APT-01 to 05, REQ-WL-03 to 07; built, not deployed)_

## Needs a number or conflicts

These are for the main session to settle. Nothing here was given a number by this log.

**Numbers with no record anywhere**

- D-37 and D-55: not used in any document on main or any remote branch (checked 5 Dec 2026). Either skipped or
  lost; mark them "not used" or recover them.
- D-130: never used (confirmed by the main session).

**Conflicts or open overlaps between decisions**

- D-251 and `AI-22`, `BIL-8`: D-251 makes language follow the customer, with no per-language templates and no
  per-business language setting. `AI-22` (languages from the plan, per-language templates, set by the Zella Voice
  team) and the "languages" quantity in `BIL-8` say otherwise. This log's pull request proposes new text for both,
  marked in `ZELLA_VOICE_RULES.md` as awaiting the owner's approval. The proposal states the policy, then the
  current state separately: today the AI speaks the languages the existing setting allows and fixed templates use the
  default template; customer-language memory and the D-253 retirement are follow-ups.
- D-251 and voices: answered by the owner on 7 Dec 2026 (D-252, option (a)): only voices that speak both English and
  Spanish are offered. Closed: no business needs moving: there are no businesses in production (owner, 7 Dec 2026);
  D-252 applies from the first business. Production's approved voice catalog still lists the six one-language
  Cartesia voices; removing them is a catalog migration in the D-253 follow-up (new migration, tested rollback,
  owner approval and a backup), and until it is applied the follow-up's voice picker filter hides them.
- D-245 and D-250: D-250 (7 Dec) replaces D-245's first part. Template saves are no longer refused for a missing stop
  line; the line is added at send time. D-245's scope (template texts always, typed Inbox replies at most once per
  conversation per day, team alert texts exempt) still stands.
- D-246: decided, but #726 refuses every non-member, so a Zella Voice admin cannot resolve a lead-form review yet. A
  support resolution path is follow-up work (`TEN-6`).

- D-137 and D-138: resolved by D-218 (6 Dec 2026). There is no plan bill; the early payment is the prepaid checkout.
- D-63 and D-142: D-63 says service stops immediately when a plan payment fails; D-142 keeps service on during
  Stripe's charge window (about 1 hour after renewal) and stops only when the charge fails. Read together, nothing
  conflicts, but `BIL-6` needs the window written in (see the proposals below).
- D-136 and D-142: D-136 says service is stopped while the current plan invoice is unpaid; D-142 (same day) keeps
  service on during Stripe's charge window when automatic payment is on. D-142 refines D-136: with automatic
  payment on, an unpaid renewal invoice stops service only when Stripe's charge fails (about 1 hour after
  renewal at most); with it off, it stops service on the renewal date (D-137, D-138).
- D-153 and D-219 (owner decision pending, G-28, deferred 6 Dec 2026): D-219 cancels the earlier failed charge when
  the owner pays through the Pay to resume checkout. Whether turning automatic payment back on (D-153) also cancels
  that charge and Stripe's remaining retries, or how a second charge is otherwise prevented, is not decided yet.
- D-76: resolved. Reconfirmed by the owner on 5 Dec 2026; ARCHITECTURE §23.1g and REQ-BIL-33 now record it, and it
  is out of §23.2 and the open lists (#723).
- D-38: open on main, but D-103 and D-104 decide two of its three values. Unprompted messages per day is still open.
- D-160 and D-78: resolved for when access ends. D-160 makes every downgrade take effect from the next billing period, and
  D-78 (decided 16 Dec 2026 by D-315 point 4) closes the web CRM at the next page load once the Core version takes
  effect. Still open: what the business is told before then. Proposal for the owner: tell them when they choose the
  downgrade.
- D-115 and ARCHITECTURE REQ-LC-06: resolved by D-173 (5 Dec 2026). REQ-LC-06 says only owners invite admins; D-115
  had let Zella Voice admins set the Admin role. D-173 limits Zella Voice admins to Manager and keeps REQ-LC-06 as
  written, so ARCHITECTURE needs no change for this; #697 builds it.
- D-87 has two different rows: [#259](https://github.com/singhdhruv525-source/Zella-AI/pull/259) (open, draft) says the Google sign-in "is to be built now, as its own
  pull request, with a plan first for the owner's approval. Reviews stay off (`reviews_live`) until it is done";
  [#267](https://github.com/singhdhruv525-source/Zella-AI/pull/267) (open) says the profile "is linked only by the business's owner signing in to Google; the location
  comes from Google's own list ... one business per location ... the refresh token only in Vault; the shared Zella
  Voice Google login is retired", with the plan approved 4 Dec 2026. Both are the same 4 Dec 2026 decision (build the
  owner's Google sign-in), first as the order to build it, then its approved design; D-90 adds the details. No new
  number is needed. Proposal: keep one D-87 row, #267's text plus "Reviews stay off (`reviews_live`) until it is
  done" from #259; whichever of the two merges second takes that combined row.
- D-46 appears twice on main: "D-46 (part)" in §23.1 (decided 13 Nov 2026: yearly plans reset allowances monthly)
  and D-46 in §23.2 (annual discount and downgrade rollover, probably answered, owner to confirm). One decision
  in two parts, not two decisions. Proposal: keep both rows until the owner confirms the open part, then close the
  §23.2 row.
- D-97 to D-102 are also called PO1 to PO7, and D-103 to D-106 are PL2, PL7, PL3 and PL4, on their branches. One
  decision, two labels; the D-number is the reference.
- Old wording on stale branches, not real conflicts: `claude/nice-cannon-7c0lcu` (no PR) still holds the 9 Nov 2026
  question list for D-1 to D-21; `claude/g10-test-isolation` still says Razorpay for D-34 (replaced 13 Nov 2026).

**Owner answers with no D-number**

The model change by admins and the admin-dashboard-first order were given D-147 and D-148 on 5 Dec 2026.

- Teach CodeAnt that applied migration files are history and must not be "fixed": "yes make that pr and teach
  codeant" (5 Dec 2026); fix the secret-scan findings ("fix them") and close the 333 false findings ("OK to close
  the 333 issues") (5 Dec 2026). Working decisions about the review tool.
- Plan and add-on changes in the CRM: upgrades prorated at once, downgrades from the next period: "If they upgrade
  then the on basis of pr rated amount will be calculated", "And downgrade will start from nextonth" (4 Dec 2026).
  Recorded in `BIL-8` and `docs/PRODUCT.md` §17 as "owner, 4 Dec 2026", with no number.
- A business created by the team gets an invite link that first asks the owner to install the app, then password,
  documents, plan review, payment, dashboard (4 Dec 2026). Recorded in `docs/ARCHITECTURE.md` §10.3 with no number.
- Pack refund window: refundable only unused and within 24 hours of purchase (4 Dec 2026); onboarding packs last
  90 days (4 Dec 2026). Recorded in `docs/MEMORY.md` and `docs/PAYMENTS_ARCHITECTURE.md` with no number.
- Professional billing wording ("make it professional a month is not profession", 4 Dec 2026).
- Lettered decision series recorded in `docs/ARCHITECTURE.md` without D-numbers: AA1 to AA25 and AP1 to AP12
  (2 Dec 2026, §9.6, §18.5a, §18.5b), O1 to O6 (§17.3a), P1 to P9 (§17), C2, D2 and E4 (§18.5a), PL1 to PL7 and
  PO1 to PO11 (5 Dec 2026, [#280](https://github.com/singhdhruv525-source/Zella-AI/pull/280) (open, draft)), the R and M series in the #169 rebuild and email plans.
  Main session to decide whether they get D-numbers or stay as their own series.

## Ideas to do later (not decisions)

Owner ideas recorded so they aren't lost. None is decided or built; each needs its own decision and, for screens, an
owner-approved mock-up first (D-227).

- A general pop-up when something is already running: "something is already running, continue or cancel?" (owner, 6
  Dec 2026, after D-230). Screen work: needs a mock-up the owner approves before anything is built.

## Proposed rulebook updates (owner must approve)

`ZELLA_VOICE_RULES.md` is changed only by the owner. These decisions are not yet reflected there. Each line gives
the exact wording proposed; nothing below is in force as a rule until the owner approves it.

Decisions that cite a rule but aren't listed in its row below are already reflected in the rulebook on main or
in another row: D-25 and D-63 (`BIL-6`), D-2 and D-23 (`COM-4`), D-23, D-41 and D-116 (`BIL-8`), D-7 (`COM-11`), D-1
(`AI-14`, `AI-20`); D-100 is in the `COM-11` row, D-109 in the `TEN-13` row, and D-84, D-132, D-175 and D-185 in the
`PRV-3` row (exports); D-170 only orders the export build and needs no rule text.

| Rule | Decisions | Proposed wording |
|---|---|---|
| `BIL-6` | D-112, D-123 to D-126, D-132, D-136 to D-138, D-218, D-140 to D-144, D-152 to D-154, D-197, D-200, D-76, D-150, D-206, D-207, D-209 to D-213, D-215 to D-217, D-219, D-220 | Replace the rule with: "`BIL-6` **Prepaid plans; an unpaid plan stops service.** Zella Voice is prepaid. Automatic payment is on by default; turning it off asks the business owner for a reason, and turns auto top-up off too. With automatic payment on, Stripe charges at renewal and service keeps running during the charge window (about 1 hour); it stops at once if the charge fails. With it off, there is no plan bill: from 7 days before renewal the billing page offers the prepaid checkout (plans and add-ons, running total) and Zella Voice emails a link to it; paying before the renewal date keeps service running on the chosen plan, and once it is paid an upgrade or extra line before renewal starts at once with a prorated difference paid with the change; a checkout not paid by the renewal date means service stops. While stopped, every automation and the AI receptionist are off, a caller is forwarded to the business's fallback number, and the business can sign in, see its data and pay but can't add or change anything, except what D-124 and D-132 allow: opt-outs and consent, paying and billing, sign-in, two step setup and the person's own profile, marking notifications read, support tickets, customer data requests, exports, cancellation and deletion requests, and removing or deactivating a member (team invitations are refused, also when a Zella Voice admin sends them); no customer text or email goes out, a manual send included (social and review replies too), except what keeps opt-outs and consent right; the two ways back: turning automatic payment back on, which charges the card for the current plan straight away and resumes service (not settled yet: whether this also cancels the earlier failed charge and Stripe's remaining retries, or otherwise prevents a second charge, is unresolved (G-28, D-153 open)), or the Pay to resume checkout on the billing page (Core, Nova, Apex or Custom, with add-ons chosen inside it), which resumes service at once on the chosen plan, a downgrade included, and cancels the earlier failed charge in the same step so nobody is charged twice; a bill is never marked uncollectible, and one that was comes back through the same checkout, with Contact support as a link; a standalone pack purchase and auto reload are refused; cancelling a pending invitation, disconnecting a calendar or integration, and the owner changing the fallback number stay allowed, and an invitation sent before the pause can still be accepted, view only; the owner and admins get a Contact support action in the payment alert; its staff, managers and viewers see only that service is paused, with no billing details. A Zella Voice owner may give a goodwill grace period of any length, another Zella Voice admin at most 2 days, audited. Service resumes as soon as that charge or the checkout is paid. With automatic payment on, the final notice email and text go out the day before Stripe's last automatic card retry; with it off, they are never sent. Unpaid pay-as-you-go usage alone never stops service; it gets the normal unpaid-invoice reminders. The stop sits behind its own live switch. Data is never deleted for non-payment inside the export window." |
| `COM-4` | D-103, D-104, D-192, D-195 | Replace the third bullet with: "**Platform ceiling values set so far** (owner, 5 Dec 2026): at most 2 call attempts per sequence, each followed by at most one message, and at most 1 after-visit check-in per visit, for every business. Unprompted messages per day: the platform ceiling is still open (D-38); until the owner sets it, the existing fallback default of one per customer per business per day applies. Attempts reset, giving the AI up to 2 more calls, only when staff explicitly reschedule a callback whose attempts are used up (audited); an AI or worker reschedule never resets them. Applying the 2-attempt limit also turns automatic AI calls off on open callbacks that have used all their attempts, except one whose final attempt is in progress." |
| `BIL-8` | D-64, D-105, D-106, D-127, D-143, D-144, D-156, D-159 to D-162, D-182, D-218, D-290 | Replace the two sentences "The business owner changes plan and add-ons in the CRM, and Zella Voice admins can change them too (owner, 4 Dec 2026). Upgrades start at once with a prorated charge, plus the difference in setup fee, that the owner confirms first; downgrades start at the next billing period." with: "Only the business owner changes the plan, in the CRM or the app, or by calling Zella Voice: an admin then starts the change only after verifying the owner (the full name on file and a one-time code sent to the owner's email or phone on file), and the owner pays on their own page (D-290). The prorated bill (the payment provider's own amount; no setup fee difference, D-290) is generated at once and the business owner pays it immediately; the plan changes only when it is paid. If Stripe permanently refuses that bill, the upgrade is not granted: the business stays on its paid plan with service on, a person is alerted with the exact amount, and the upgrade completes once it is paid. Only the business owner downgrades, in their own CRM or app, or by calling Zella Voice after the same verification (a downgrade needs no payment; D-290), and a downgrade takes effect from the next billing period; a downgrade over the new plan's limits shows what is lost and the charge for keeping extras before the owner accepts." And add, after the list of limits: "Calls at the same time and the auto-reload spending cap come from the plan (Core, Nova, Apex from the price list; Custom set per business by a Zella Voice owner); only a Zella Voice owner raises the cap for one business, audited. A released number returned to a business counts toward its plan's number limit like any other number. With automatic payment off, the plan for the next period is chosen inside the prepaid checkout offered from 7 days before renewal, and an upgrade or extra line after that checkout is paid starts at once with the prorated difference paid with the change. A paid add-on lost in a downgrade stops at the change unless the owner keeps it as a paid add-on. An owner approving a number purchase sees its monthly cost and the business's plan room." |
| `AI-19` | D-96, D-147, D-191 | Add: "The AI model's name is shown only to Zella Voice platform admins, never in the business CRM, the business app, or to callers and customers. Zella Voice admins may change a business's model from the admin dashboard (after the evaluation set passes, `AI-15`). Applied migration files that already name a model stay unchanged as history (`DB-7`); new files and live code name none." |
| `TEN-9` | D-66, D-86, D-90, D-91, D-231, D-361, D-94, D-115, D-152, D-160, D-163, D-172, D-173, D-181, D-183, D-270 | Add: "Only managers, admins and owners assign work; staff never assign or claim records. Billing audit records are hidden from staff and viewers. No member of a business, owners included, ever sees Zella Voice's costs or profit. Zella Voice admins set a member's role up to Manager only, never change or deactivate a business Admin, and the business owner is told of every role change they make. Only the business owner buys add-ons, downgrades the plan, connects Google and sets closed days. While the business is paused for payment, staff, managers and viewers see only that service is paused, with no billing details." |
| `TEN-3 / TEN-15` | D-166, D-167, D-169 | Add to `TEN-3`: "This holds for every request, automation, workflow, scheduled job, webhook and background task: the business comes from trusted records, never from a business ID in the payload, which is only a clue to check. Every related record and every action must belong to that same business; a mismatch is refused, recorded and alerted. Code that uses the service role checks this explicitly, because that credential bypasses row security, and uses the least privilege needed." Add to `TEN-15`: "Every such scenario has a test with mixed records from two businesses and a diagram in `docs/archive/TENANT_ISOLATION_AUDIT.md`. A dedicated tenant isolation specialist reviews every change that touches tenant data, row security, SECURITY DEFINER functions, worker envelopes, webhooks or service role use, and keeps the suite complete. (D-166, a callback linked only to a call of its own business, is already covered by `TEN-5`.)" D-167 also touches `TEN-4` and `TEN-11`, which already say identity is derived and never taken from a request body or the model; no change is proposed to them. Its background-work part is in the `TEN-13` row. |
| `TEN-13` | D-109, D-120, D-167, D-179 | Add: "This covers every automation, workflow, scheduled job, webhook and background task: the business comes from the trusted stored record, never the payload, and every external change (for example a calendar event) is checked with the provider to belong to that business before it is made. Mismatched or unverifiable data is refused, recorded with a reason and alerted, never guessed. Queues move to the verified envelope one at a time; once a queue has moved, a completion without its claim token is refused." |
| `PRV-4` | D-291, D-294 | Replace "Call recording stays off until recording consent and caller disclosures have been reviewed." with: "Counsel reviewed recording consent and the caller disclosure (14 Dec 2026). A call is recorded and its transcript kept only when the business's plan includes them (or the add-on is active), the business has not switched them off (sensitive industries start off), the owner's legal switch is on, and the caller heard the recording wording counsel approved in the call's language (English or Spanish, each exactly as saved with the legal approval; a business whose receptionist speaks a language with no approved wording does not record). A caller who asks not to be recorded is offered a callback from a person; Zella Voice keeps that call's recording and transcript nowhere, and Vapi's copy is deleted once the Vapi deletion switch is on (queued until then)." |
| `PRV-5` | D-135, D-139, D-193 | Add: "Deleting a business's customer erases everything about them within 30 days (notes, messages, call and appointment notes, addresses, every free-text field). Only the opt-out list (`NN-8`), a short record that the deletion was done, and payment amounts needed for taxes, with names and descriptions removed, are kept. Until the export file purge is switched on at go-live, an owner's export link made before a customer's erasure keeps working to its 7-day expiry." |
| `PRV-3` | D-84, D-88, D-92, D-175 to D-177, D-185, D-196 | Add: "A business's own export includes its sensitive data (transcripts and recordings only when its plan includes them; until that plan setting exists they are left out and the screens say so). It comes as one file per table, not one archive, and the owner sees each download, with a notice on the first. Only the business owner asks for it, confirming with a fresh two step code, and only they receive it, by an expiring link or in the CRM; the Zella Voice owners are told, and Zella Voice staff never open it. A cancelled business's final export is prepared automatically when the cancellation starts and needs no code: the link alone is enough, a Zella Voice page with one download button, valid 7 days, for one business and one export, stored as a hash, each download audited. An export holds only the business's own data, from an explicit list of tables that is closed by default; Zella Voice's internal records about the business stay out unless counsel says a record must be included; a test fails when a table is not classified." |
| `COM-11` | D-89, D-97 to D-102 | Add to `COM-11`: "A port-out is accepted only after Zella Voice verifies it with the business through a number or email already on record; unpaid bills never block it; porting the last number cancels the plan at the end of the paid period. When a cancellation takes effect, the business's numbers are released at once (a port-out in progress holds its number, and a rejected port-out keeps it 7 days so the business can fix the details, a corrected carrier request in those days holding it again) and only records are kept. A released number goes to a different business only with a Zella Voice owner's approval and the 24 hour hold; back to the same business needs no approval." |
| `SEC-14` | D-107 | Add to `SEC-14`: "A business sees a plain apology when its receptionist can't be served or synced; the technical reason stays with Zella Voice admins." |
| `DB-4` | D-119 | Add: "A rollback that undoes a security rule runs only after a Zella Voice owner approved that specific rollback with a fresh two-step code and a reason; the approval is used once and expires in 24 hours." |
| `AI-20` | D-81, D-83, D-95, D-108, D-180 | Add to `AI-20`: "An emergency is never transferred when the business has switched off passing calls to a person: the AI directs the caller to emergency services, records the emergency, and the business gets the emergency alert email and the in-app pop-up, never a text. With passing calls on, an emergency outside transfer hours still tries the on-call person; if nobody answers, the business gets the emergency alert email, the pop-up and one callback. A refused or failed transfer creates exactly one urgent callback for the call, which keeps an emergency's words and urgency whichever report arrives first. A failed call report is never dropped: with a known number it creates the urgent callback for that business; with none, a platform alert." |
| `AI-5` | D-18, D-128 | Add: "A message from a caller not recognized by caller ID links to an existing customer only when the caller gives that customer's number and one more matching detail, checked by the database; the AI never reads a customer's details out. Cancelling or moving a booking by phone needs its confirmation code, and hearing its details needs the name on the booking and its date." |
| `QA-5` | D-134 | Add: "The rehearsal may load sample data on its isolated copy and removes it after every run." |
| `AGT-10 (new)` | D-149 | Add: "`AGT-10` **Every screen is built by a four-step team, in order.** (1) An owner-controls reviewer, acting as the owner, says what to add, build or remove. (2) A dashboard designer designs it from the Zella Voice theme and design rules with the dashboard-design plugin and the superpowers skills (UXKIN references for phone). (3) UX and content, with the frontend-design plugin, write every word and make a clickable phone and desktop mock-up; the owner approves it. (4) A backend engineer and a frontend builder build exactly the approved mock-up; the designer and the reviewer then check the real screen against it. No screen is built before its mock-up is approved." |
| `AGT-9` | this log | Add: "Every owner decision also gets the next free D-number and a row in `docs/DECISIONS.md`, the single source for owner decisions." |
| `AI-22` | D-251, D-252 | Replace the rule with the text proposed in `ZELLA_VOICE_RULES.md` in this log's pull request (marked "Proposed, awaiting the owner's approval"). |
| `BIL-8` | D-251 | Remove "languages" from the list of limits a plan sets, as proposed in `ZELLA_VOICE_RULES.md` in this log's pull request. English and Spanish stay included for every business at no extra cost. |
| `COM-7` | D-245, D-250 | Add: "For texts, the way to stop is the exact standard stop line for its language, word for word. A text without it gets the line added at send time; a template is never refused for lacking it. Typed Inbox replies carry it at most once per conversation per day; team alert texts are exempt." |
| `COM-14` | D-237, D-240, D-241, D-243, D-244, D-246, D-254, D-255 | Add: "A lead form whose typed phone or email matches an existing customer never changes that customer: it makes a new lead with a duplicate review, and nobody is contacted until a member who is staff or above confirms it. The form's consent is evidence until then, and is recorded under the business's authority on that confirmation, never past an opt-out. After a confirmed match staff call; the AI calls only when the owner is the business's only active member. A Zella Voice admin may resolve the review through support, audited, with no opt-in and no callback. A form whose typed details are blocked on every channel it would use (its consent channels, plus calls if it asks for a callback), or where anyone matching has do-not-contact, is held: no details kept, no review, consent or callback. A partial opt-out keeps the review path, with each blocked channel skipped at confirmation; with no current customer match, the form proceeds but skips each blocked channel's opt-in and a blocked callback, and staff are told 'This customer previously asked not to be called, so we have not called them.' (D-255)." |
| `TEN-4` | D-235, D-236, D-239 | Add: "A customer or a callback is matched from a number only when the number is trusted: the call's caller ID, or a number staff typed in. Two customers sharing one phone each keep their own callback." |
| `NN-8` | D-124, D-139, D-178, D-247 | Add: "A STOP sent to a shared Zella Voice number, which no single business owns, stops texts from every business that texted that person from it. Recording an opt-out is never refused, even while a business is paused for payment, and the opt-out list is kept when a customer is erased. A customer merge never undoes an opt-out: any opt-out on either record stays in force on the kept record." |
| `BIL-10` | D-190 | Add: "No refund is ever made automatically. When a business asks for one, Zella Voice first calls it and tries to keep it, and every refund is processed by a Zella Voice owner from the admin dashboard. The server still decides whether a payment is refundable under the published policy." |
| `REL-4` | D-122, D-171, D-189, D-194 | Add: "The automated reviewer is CodeAnt AI; it receives code and pull request text only. Every head that changed after CodeAnt's last completed review gets a new review request; CodeAnt's answer to that request counts as its final review when it comes after the latest push. A pull request is done only when that answer finds no issues: every P1 and P2 is fixed, or answered with a verified reason, before merge, with no follow-up list." |

### D-365

**The receptionist's starting name is Siva (owner, 23 Dec 2026).** The owner's words: "siva chnage name to siva". It
replaces Ava everywhere the product names its own receptionist: the CRM's menu and Home until a business chooses a name, sign
up, sign in, the Help library, the voice previews and the notices. (Lez was chosen for a few hours the same day and was never
released.) A business that named its receptionist keeps that name, and help articles and chat questions a person has edited
are left for the team to change. The name is kept in one place, so another change is one line and one database file.

### D-377

**A task stays closable after its customer is erased (owner, 24 Dec 2026, recorded from the pull request session).** Erasing a customer
leaves their open task on the board, titled "[removed]", with none of their words. The team can still complete or dismiss it;
refusing would leave it there for good. Nothing else about it can be changed. Completing or dismissing any task needs the two
step code, like every other change to one (`zella_complete_task`).

### D-378

**Greyed out, not gone (owner, 24 Dec 2026).** "so if the ccustomer opted out it should show gradeout?" and "yeah do the gradeout and when try to
click on that so smal popup above that can show that why its gradeout". When a customer opted out, asked not to be contacted, or their
preferences aren't known yet, the button stays in its place, grey, and pressing it opens a small popup above it with the reason. Without a phone
number or an address there is still no button. In a menu the reason stands under the item.

### D-379

**One Billing page (owner, 24 Dec 2026).** "why we need money everything can go under billing". Billing takes Money's place in the menu, with two
tabs: **Plan and usage** (what the business pays Zella Voice: minutes, texts and emails left, packs, plan, renewal, card, invoices; the business
owner only, as `TEN-9` has it) and **Customer payments** (what Money has today, by role). Usage updates within seconds (REQ-BIL-05, not built).
The page is listed and drawn for approval before it is built.

**The design (owner, 25 Dec 2026).** The first drawing was refused: "It was looking too plain. There is a billing in shadcn ui kit". The second one follows the UI Kit's Finance
Dashboard (figure cards with their buttons, a bar in parts with its list, bars by day, a ring, the card as a picture, the spending limit) and its Settings, Billing page (the plan with
its next payment, invoices with Pay now). The owner: "Approve". With it the owner took these as recommended:
- **Canceling stays a request** the Zella Voice team confirms (the Cancel plan button opens it); changing a plan, paying an invoice and buying a pack keep their own pages, with the
  server's price and the words agreed to. The Billing page never sends an amount.
- **Automatic top up has a monthly limit for each kind** (minutes, texts, emails), as it is stored, all inside the business's monthly spend cap (D-277).
- **New reads, added by one file that only adds functions:** minutes by day, what was invoiced in the period with each invoice's description, and the totals of customer payments
  (so "unpaid" is the real balance; the old Money page added up full amounts of the first 500). The card's end date comes from Stripe with its brand and last four digits; no name.
  A payment made with a gift card isn't counted as received: the money came in when the gift card was sold (our reading, said to the owner).
- **Usage within seconds** (REQ-BIL-05) stays its own step: the page refreshes every minute, on focus and when a usage notice arrives.
- **Left out of the first build, said to the owner:** Download all and Export, choosing several rows, and searching charges by a customer's name (a number or description is searched;
  names wait for D-381, customer details by role).
_(24 and 25 Dec 2026; Decided; rules: TEN-9, NN-6, NN-9, UX-1, UX-3, BIL-7; mock-ups `/dev/mockups/billing-plan`, `-failed`, `-buy`, `-customers`, `-invoice`; built, not applied or deployed)_

### D-380

**The Siva page (owner, 24 Dec 2026).** After several looks were turned down (reports, a dashboard, a profile, a plain form: "too much simple build it
like other pages"), the owner approved the page built like the Clients and Calendar pages. Four tabs: **Overview** (results, voice, greeting, tone,
activity, which channels Siva answers, unanswered questions, a summary of the call rules), **Call rules**, **Knowledge base** and **Versions**. Changes
are a draft until they are published. Hours, services and booking rules stay in Settings. The other three tabs were approved the same day ("Approve both").
Our reading, for the owner to know: calls switched off go to the business's own number, which it needs first, and the receptionist answers if that number is
gone; website chat has no switch, because the chat form collects leads and Siva doesn't answer it; the tones are the five of Create Business; the instructions
stay, on Call rules, because calls use them; the greeting, set by Zella Voice until now, is the owner's or an admin's to change.
The voice is chosen in the voice carousel of Create Business and sign up (owner, 24 Dec 2026: "use voice crousel", as on 16 Dec), not in a list.
_(24 Dec 2026; Decided; rules: UX-3, AI-4, ARC-11, TEN-9; mock-ups `/dev/mockups/siva-page`, `-rules`, `-knowledge`, `-versions`; built, not deployed)_

### D-382

**The voice company's name is shown in the admin dashboard only (owner, 24 Dec 2026: "Remove Cartesia name").** Voice cards on the Siva page and in sign
up show the voice's name, language and gender. The admin dashboard keeps the company's name on its voice cards and on Providers, and the list of
sub-processors keeps it (`PRV-8`). Search summaries of Cartesia's own site showed no rule asking for its name to be displayed; the terms themselves could
not be opened from here. Its disclosure page says end users are told, before the conversation, that they talk to an AI and that the conversation is recorded
and may be shared with Cartesia and its AI partners: whether the second part applies through Vapi is a question for counsel, with the recording wording.
Nothing in the greeting changed.
_(24 Dec 2026; Decided; rules: PRV-8; `web/src/settings/VoiceSelect.jsx`, `showProvider`; built, not deployed)_

### D-383

**The Staff page is the UI Kit's Users list (owner, 24 Dec 2026: "there is a users page in shadcn ui kit", then "approve but make sure about words and
sentence").** Two looks were turned down first: a table of hours ("too plain") and a page of cards and a timeline. The approved page has four tabs:
**People** (the Users list: job title, status, appointments, access; an invitation waiting is a row in the same list), **Schedule** (the day as a timeline
or the week as shifts), **Time off** and **On call**. One person is the kit's Profile page. Its title is the industry's own word. Time off, On call, the row menu
and the Add panel were approved the same day ("Approve and build"). A person on the schedule and their sign in are one record, and the owner changes roles.
Our reading, for the owner to know: the page opens for managers (hours and time off) and for team members (the schedule and their own time off), where the
menu showed Team to owners and admins only, because time off had nobody who could ask for it; a team member sees when a colleague is booked, never with whom;
why somebody is off is read by those who decide and the person only (every member could read it, and it was sent to the whole team); Scorecards is under
Reports and Approvals under Settings in the menu; time a member blocks in the Calendar still needs no approval.
The owner then asked "why youre making box around everything?", so sections on this page have no frame, fill or shadow: a heading, the content and space, rows with a
line between them. Only what is pressed or typed in has an outline. New pages start this way.
_(24 Dec 2026; Decided; rules: UX-3, TEN-9; mock-ups `/dev/mockups/staff-page`, `-person`, `-schedule`, `-week`, `-menu`, `-add`, `-timeoff`, `-oncall`; built, not deployed)_

### D-384

**An opt out holds for everyone who shares the number or address (owner, 24 Dec 2026).** "Fix sending gap". Turning off calls, texts, email or all contact on one
customer record now also stops them through any other record of that business with the same number (calls, texts, WhatsApp) or the same address (email). Often it is
the same person twice; a family who shares a phone is closed together. Turning it off again on the record that has it opens the others. Never across businesses
(`REQ-COM-ISO-03`). A no kept in the other record's consent counts like a switch, and a call is checked by the number it really goes to, whoever it is for. The buttons (`zella_contact_choices`) and sending (`zella_can_contact`) give the same answer.

### D-385

**Settings: eight tabs, no second sidebar (owner, 24 Dec 2026: "Approve both").** Business profile, Hours, Services, Communication, Leads, Integrations, Notifications and Security, on
the UI Kit's settings cards, with what a setting does beside it (the public profile, today's hours, a call, a message). The owner had refused two drawings before: "no second sidebar" and
"again yore using words and sentence like these", so the menu is gone and every label is the standard term (D-372). It replaces a menu of 16 groups and 96 pages. Plan, usage and
invoices are on Billing (D-379, built 25 Dec 2026); their older pages still open by their addresses; team and access are on Staff (D-383), voice and call rules on the receptionist's page (D-380), profile,
password, appearance and help in the menu under the picture. Pages that only said "not available yet" are gone. Every old address still opens.
_(24 Dec 2026; Decided; rules: UX-1, UX-3, UX-11; mock-ups `/dev/mockups/settings-business`, `-hours`, `-services`, `-phone`, `-customers`, `-integrations`, `-notifications`, `-security`; built, not deployed)_

### D-386

**The page is white (owner, 25 Dec 2026).** Seeing the built Billing page: "Make the dashbord also white its cream rn". The page behind the cards (`--zella-bg`) goes from
cream `#FAFAF7` to white `#FFFFFF`. It is one token, so the CRM, the admin dashboard and the sign in and sign up pages all change; the dark look is not touched. A card is still
set apart by its line and its shadow.
Asked where, the owner: "Everywhere". So the colour a phone's browser shows around the app (`theme-color` in `web/index.html`) is white too. Not changed: the emails a business's
customers get, which have their own colours, and the dark look.
_(25 Dec 2026; Decided; rules: UX-16 to UX-19; `web/tests/kitLook.test.mjs`; built, not deployed)_

### D-387

**The Integrations tab is complete (owner, 25 Dec 2026: "Approve, build it").** "we will first complete integration page then industry page". The Integrations tab is complete:
figures, a small card with the service's own logo for each connection, a side panel, Add integration, recent activity, Using another CRM, Request an integration; in the admin,
Operations, Integrations shows the CRMs businesses use and their requests. The owner changed the drawing three times: "make smaller cards", "integration card should be smaller"
and "with their official logo", so each connection is one short row in a card, three across, with the service's own logo unchanged on a white tile. WhatsApp has no card:
"Leave them out" (D-39). Facebook and Instagram stay for lead ads only, set up by the Zella Voice team on request.
A card opens its connection on the same page: the status, the account, what it does, its recent activity. A calendar is connected and disconnected there; everything with several
steps keeps its page. A status that didn't load says so, and is never shown as not connected. Import and HubSpot read "Not available yet". No public API, key or outgoing webhook
(ARCHITECTURE §36).
Our reading, for the owner to know: the chat box on a website sends its leads with the website form's key, so it has no status of its own; it reads as connected once leads from it
arrived in the last 30 days, and otherwise shows no status. A time reads "2 minutes ago", as everywhere in the app, where the drawing had "2 min ago". The drawing's "Sync now",
the calendar's own name, "Connected by" and "appointments synced in 30 days" are left out: nothing the app can read or do today stands behind them.
_(25 Dec 2026; Decided; rules: UX-1, UX-2, UX-3, BRD-2; mock-ups `/dev/mockups/integrations-page`, `-panel`, `-add`, `integrations-admin`; `web/tests/integrationsPage.test.mjs`; built, not applied or deployed)_
