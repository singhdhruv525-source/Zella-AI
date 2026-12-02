# What the admin still needs, every screen (2 Dec 2026)

A senior-admin review (30 years of SaaS back offices) of every admin screen, as the Zella Voice owner. Full reports:
`reviews/gaps-A-businesses.md`, `reviews/gaps-B-configuration.md`, `reviews/gaps-C-operations.md`. Plans and offers
have their own reviews in the plans and offers work. Owner decisions are in `OWNER_DECISIONS.md`.

## Must fix first: safety and truth (live risk or rule breaks)

| # | Gap | Screens | Rule |
|---|---|---|---|
| 1 | The receptionist reads closed days by the UTC date: from 7 p.m. Eastern it says a closed business is open | Calls path | DB-10, NN-7 |
| 2 | Texts go out from one platform number, not each business's own; a STOP can't be tied to one business | Messaging | COM-11, NN-8 |
| 3 | The admin who uploads a document can verify it (one person can create a business, upload a fake ID and verify it) | Verification, Setup | SEC-18 |
| 4 | Two-step sign-in missing on 60 tables (fix built in PR #171, needs approval to apply) | Security | SEC-17 |
| 5 | New admins are invited as Super admin by default | Security | SEC-17 |
| 6 | Kill switches can't switch from the app; no per-business message-only mode | Operations | INC-1, ARC-8 |
| 7 | Transfer and fallback numbers accept international and premium numbers (toll fraud) | AI and phone | AI-14, BIZ-8 |
| 8 | The launch gate and regulated rules aren't enforced: a healthcare business can be created today | Industries, Setup | BIZ-8 |
| 9 | Most Industries edits still go live at once; the AI model is free text, live for all, with no evaluation | Industries, Settings | E3, E4, AI-15 |
| 10 | Misleading numbers: "Answer rate 100%" with 0 calls, "Sent 2" when both failed, the bell capped at 40 | Voice, Messaging, Operations | NN-11, UX-1 |

## Must: control and approvals

| # | Gap | Screens |
|---|---|---|
| 11 | Approvals in one place, approved by a different person (R1), with reminders and expiry | All |
| 12 | Moving a number needs a second admin, consent and a 24 hour hold (R4) | Business page |
| 13 | Free packs with no limit or approver | Business page |
| 14 | Making someone an owner or changing permissions needs a second person; quarterly access review | Security |
| 15 | Incidents: severity, affected businesses only, 15 and 30 minute timers | Operations |
| 16 | Support records an opt-out or do-not-contact; a platform legal block list | Messaging, Support |
| 17 | Texting registration (10DLC) tracked per business, texts held until approved | Messaging |
| 18 | Contact hours and the contact ceiling as settings (COM-3, COM-4), not hard-coded | Messaging |
| 19 | Data request queue with the 30 day clock and proof | Security |
| 20 | Urgent alerts escalate to on call | Operations |

## Must: running at 1,000+ businesses

| # | Gap | Screens |
|---|---|---|
| 21 | Old plan names (Base, Pro) in the Businesses filter and plan change | Businesses, business page |
| 22 | "Needs you" counts approvals and payment trouble | Overview |
| 23 | Calls: why a call failed, "Is this line answering?", search by Zella Voice number | Business page, Businesses |
| 24 | Queue board: stuck and failed work, business filter, paging, bulk retry | Operations |
| 25 | Ticket search and paging; support access needs a ticket | Support |
| 26 | Setting changes need a reason, an allowed list, a preview and undo | Settings |
| 27 | Global search beyond businesses | All |
| 28 | Template checks: business name and STOP wording required | Messaging |
| 29 | Text pumping guard; weekly call-sample review; forwarding test call | Messaging, AI and phone |
| 30 | Suspension: reason required, callers go to the fallback (R3); cancellation email through the outbox | Business page |
