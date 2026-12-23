# Texting: who sends, from which number, and where a STOP goes

ADMIN_GAPS #2 (texts went out from one platform number, and a STOP could not be tied to one business), #17 (texting
registration) and #29 (text pumping guard). Owner decisions D1 and D8 (`OWNER_DECISIONS.md`). Rules: `COM-1` to
`COM-15`, `NN-3`, `NN-8`, `ARC-4`, `ARC-8`, `TEN-11`, `TEN-12`.

Status: **built, not applied.** Nothing here has reached production, and nothing was sent (`NN-3`). Four migrations,
applied in this order, each with its own rollback (newest first to undo):

| # | File | What it adds |
|---|---|---|
| 1 | `sql/zella_texting_registration.sql` | `texting_registrations` (10DLC status per business), admin read, audited admin update |
| 2 | `sql/zella_texting_sender.sql` | the business's own number as sender at prepare time and at the dispatch boundary |
| 3 | `sql/zella_texting_range_guard.sql` | the per-range burst counter, holds, alert, admin read and audited lift |
| 4 | `sql/zella_texting_inbound.sql` | `zella_receive_inbound_sms`: an inbound text tied to a business by the number it was sent to; its shared number STOP is `zella_shared_number_stop` from `sql/zella_shared_number_stop.sql` (D-178), applied before it |

Order: `sql/zella_texting_sender.sql` goes on top of `sql/zella_live_switches.sql` and `sql/zella_contact_window.sql`
(messaging safety order, `docs/admin/DEPLOY_ORDER.md`): its `zella_prepare_sms` is contact window's version with only
the sender changed, and it refuses (`VERSION_MISMATCH`, naming the file to apply first) on any earlier version.

Tests: `tests/texting_sender/run.sh` (70 checks, isolated database only) and `tests/messaging_safety_order/run.sh`.
No n8n source or edge function changed.

## 1. The send path today (production, read from the rebuilt production schema)

```mermaid
flowchart LR
  subgraph Q["Queues (database)"]
    R[(appointment_reminders<br/>confirmations, reminders)]
    F[(followup_tasks, channel sms<br/>no-show, follow-ups, replies,<br/>missed-call and lead texts,<br/>waitlist offers)]
    S[(staff_notifications<br/>alerts to the business's team)]
  end
  D[[zella_dispatch_n8n<br/>wakes a worker when work is due]] -.-> W1 & W2 & W3
  R -- zella_claim_reminders --> W1["n8n: SMS Sender"]
  F -- zella_claim_followup_texts --> W2["n8n: Follow-up Texts"]
  S -- zella_claim_staff_sms --> W3["n8n: Staff Texts"]
  W1 & W2 -- zella_prepare_sms --> P{{"consent · template ·<br/>sender (from)"}}
  P -- allowed --> L[zella_log_outbound_sms<br/>sms_messages row, dedupe key]
  P -- refused --> SK[zella_skip_reminder /<br/>zella_skip_followup_task<br/>reason kept]
  L -- live --> T[Telnyx POST /v2/messages]
  L -- dry run --> SK
  T --> U[zella_update_outbound_sms] --> C[zella_complete_reminder /<br/>zella_complete_followup_task]
  W3 -- "from = sms_from_number" --> T
```

- **Queues.** `appointment_reminders` (status pending → sending → sent, skipped, failed), `followup_tasks` (pending
  → in_progress → done, skipped, failed) and `staff_notifications.sms_status`. Each claim uses `FOR UPDATE SKIP
  LOCKED` and a batch limit (`ARC-4`, `SCL-2`).
- **Workers** (`n8n/src/build.mjs`, `smsFlow`): Claim → Plan (`sms-plan.js`, `sms-task-plan.js`) → Prepare
  (`zella_prepare_sms`) → Decide (`sms-decide.js`, `sms-task-decide.js`) → Log (`zella_log_outbound_sms`) → After log
  (`sms-after-log.js`, `sms-task-after-log.js`) → Telnyx, only when `live` → After send → `zella_update_outbound_sms` →
  Finish. A refusal from prepare becomes `zella_skip_*` with the database's reason (sliced to 60 characters). A log
  answer with `duplicate: true` is never sent: it finishes as done (when already sent) or skipped
  (`duplicate_suppressed`).
- **The sender.** n8n never chooses it: Decide copies `from` out of `zella_prepare_sms`, and Telnyx gets exactly that.
  Before this work, `zella_prepare_sms` returned the platform setting `sms_from_number` for every business
  (`sql/zella_caller_verification.sql`, the live version), so every business's customers got texts from one number.
- **Team texts.** `zella_claim_staff_sms` texts a business's owner, admins (or one named member) who switched alerts
  on, from `sms_from_number`, marked `staff_alert`, at most 5 an hour per business.
- **Switches** (`ARC-8`): `sms_live` (off in production: every text is a dry run), the n8n workflows and the
  `zella_dispatch` job (off).
- **Inbound today.** The only path is the n8n Event Router: event `message.received` → `zella_handle_inbound_sms_keyword
  (business_id, from, body)`, where `business_id` comes from the event the caller posted to the gateway (secret
  header). STOP, STOPALL, UNSUBSCRIBE, CANCEL, END, QUIT (and, once `sql/zella_sms_stop_words.sql` is applied, REVOKE, OPT OUT, OPTOUT, OPT-OUT) opt out of that business's texts (service and marketing);
  START opts back in; HELP, C, R and other replies are handled per business. Delivery receipts:
  `message.delivered` / `message.delivery_failed` → `zella_record_sms_receipt`. **No Telnyx inbound webhook exists in
  the repository** (no edge function, no n8n webhook for Telnyx).

## 2. What changes (files 1 and 2)

```mermaid
flowchart TD
  P([zella_prepare_sms]) --> B{business active,<br/>plan allows?}
  B -- no --> X1[refused, as before]
  B -- yes --> S{zella_text_sender:<br/>own active number?}
  S -- no --> N1["refused: no_own_number"]
  S -- yes --> RG{registration approved?}
  RG -- no --> N2["refused: texting_registration_not_approved"]
  RG -- yes --> REST[consent, phone, template<br/>as before] --> OK["allowed, from = own number"]
  OK --> LOG([zella_log_outbound_sms, live]) --> SAME{still the business's<br/>own, registered number?}
  SAME -- no --> BL["not logged, not sent;<br/>its reminder or task skipped<br/>with the reason"]
  SAME -- yes --> GO[logged, sent by the worker]
```

- **Sender per business, in the database, at prepare time.** `zella_text_sender(business)` returns the business's
  oldest **active** number in `business_phone_numbers`, and only when its registration is approved. There is no
  locations table yet (owner decision E8: multi-location is not sold at launch), so the sender is per business; when
  Locations is built, the location's number goes first in this one function (`ARC-7`).
- **No own number, or registration not approved:** the customer text is refused with `no_own_number` or
  `texting_registration_not_approved`; the worker records it as the skip reason on the reminder (`error`) or task
  (`outcome`), visible (`AUT-4`). It is never sent from the shared number. This applies to dry runs too, so the dry-run
  record says honestly what would happen.
- **Dispatch boundary.** `zella_log_outbound_sms` is the last database step before Telnyx. For a live text it checks
  again that `from` is the business's own number and its registration is still approved. If not, nothing is logged or
  sent, the claimed reminder or task named in `p_meta` is skipped with the reason (`zella_text_item_finish`; with the
  range guard applied, an item claimed with a work envelope only with its claim token from `p_meta`, `TEN-13`), and the
  answer is `{duplicate: true, status: 'blocked'}`, which every version of the n8n worker stops on. A text already
  logged under the same dedupe key is answered as before (never a second send).
- **Destination at the dispatch boundary** (tenant isolation finding F-05, `sql/zella_dispatch_destination.sql`, built,
  not applied, separate from these four files): whatever version of `zella_log_outbound_sms` is live, the table guard
  `zella_dispatch_destination` refuses (`DESTINATION_MISMATCH`) a text to any number but the named customer's own, or,
  with no customer, an active member's of the business (team alerts). Nothing is logged or sent; the worker records a
  failure.
- **Texts to the business's own team** keep the platform number (`zella_claim_staff_sms`, unchanged, marked
  `staff_alert`). `sms_from_number` is now for Zella Voice's alerts only (D1).
- **Texting registration** (`texting_registrations`): per business, because the 10DLC brand and campaign are
  registered per business; its numbers are attached to that campaign. Status not_started (no row), submitted,
  approved, rejected, with the date of each step, the rejection reason, a provider reference (brand or campaign id),
  who changed it and when. Admin read `zella_admin_texting_registrations` (businesses.view; shows each business's own
  number and why it can't text). Admin update `zella_admin_set_texting_registration` (comms.manage; reason required;
  rejection reason for rejected; audited `comms.texting_registration` with before and after). Record only: no provider
  call. Members of a business can read their own row (row security).

## 3. Inbound STOP (file 4)

`zella_receive_inbound_sms(p_to, p_from, p_body, p_provider_message_id)`, server only:

| Sent to | Body | What happens |
|---|---|---|
| a business's own number (`business_phone_numbers`, active or paused) | anything | that business's existing handling (`zella_handle_inbound_sms_keyword`): a STOP opts out of **that business only** (`NN-8`, REQ-COM-ISO-03) |
| the shared number (`sms_from_number`) | a STOP word | opted out of texts (service and marketing) from **every business that sent that person a text in the last 90 days**, matched on the whole number in +E.164 (never only its last 10 digits, so a number in another country with the same last 10 digits matches nothing); an alert `inbound_stop_shared_number` (warning; urgent when no business matched) |
| the shared number | anything else, START included | given to no business, nobody opted in; alert `inbound_text_shared_number` |
| a number nobody owns | anything | quarantined, alert `inbound_text_unmapped` (`TEN-12`) |

Why this rule for the shared number, and why it is the conservative one:

- Until file 2 is applied, every business texted from the shared number, so a STOP sent to it may mean any of them.
  Opt-out must always win (`NN-8`), and an opt-out only stops contact, so including too many is the safe side;
  including too few could text someone who said STOP.
- It is still bounded: only businesses that **really** texted that person (a text that was not a dry run or blocked,
  and not a team alert) in the last **90 days**. A business that never contacted them is untouched.
- It never goes the other way: START, or anything else, to the shared number opts nobody in and reaches no business.
- Every case raises an alert so a person can check; alerts show the number as its last 4 digits only (`PRV-7`).
- Still open for the owner: once a business is chosen, `zella_record_consent` (production's, not changed here) ties
  the opt-out to that business's customer by the last 10 digits of the number, as every opt-out does today.

**Not wired yet.** No provider webhook calls this function. Wiring it needs a Telnyx inbound webhook adapter (an edge
function that checks Telnyx's signature over the raw bytes with a timestamp window, `SEC-11`) that passes `to`, `from`,
`text` and the message id. Until then the Event Router path above is unchanged. Building that adapter, and pointing
the numbers' messaging profile at it, are separate approvals (`NN-3`, `NN-4`).

## 4. Text pumping guard (file 3, D8)

- **Range:** the destination's country code and first 6 national digits; in the US `+1`, area code and exchange
  (`+1555555` for `+15555550100`). `zella_sms_range`.
- **Counter:** `sms_range_counters` (range, minute, live texts). `zella_sms_range_check(to)` runs inside
  `zella_log_outbound_sms` for every live text, after the sender check, with a per-range lock. Dry runs are never
  counted. Rows older than a day are removed as new ones come in.
- **Trip:** when a text would be the 21st (`sms_range_burst_limit`, default 20) within 10 minutes
  (`sms_range_burst_minutes`, default 10, counted per minute, the oldest minute in full), the range gets a hold (`sms_range_holds`, one open hold
  per range) and an **urgent** platform alert `sms_range_paused`.
- **Held, not dropped:** while the range is held, a live text to it is not logged or sent; its reminder or task goes
  back to pending in 15 minutes with the reason `held: texting_range_paused` and its attempt given back. It is tried
  again every 15 minutes, and goes once the hold is lifted. A reminder still never goes after its appointment (the
  claim skips it as before).
- **Lift:** only a person. `zella_admin_lift_sms_range_hold(hold, reason)` needs comms.manage and a reason, is audited
  (`comms.sms_range_lifted`), resolves the alert and clears the range's counts under the range lock, so only texts
  after the lift count towards the next burst, those in the lift's own minute included.
  `zella_admin_sms_range_holds` (businesses.view) lists holds with how many texts wait on each.
- **Counted once:** calls with one dedupe key run one at a time (a second waits and is answered as a duplicate), so a
  text that was not new is never counted. A failed text sent again is requeued only after the same sender and range
  checks, with the sender it now goes from.
- **Rollback:** resolves open `sms_range_paused` alerts with a note that the guard was removed (the holds are kept as
  they are; no lift is recorded), and refuses, changing nothing, if the archived logger is missing.
- **Not counted:** team alerts from `zella_claim_staff_sms` (members' own phones, already capped at 5 an hour per
  business).

## 5. What changes in production when these are applied

- **Every business's customer texts stop being sent** until that business has an active Zella Voice number **and** an
  admin records its registration as approved. `texting_registrations` starts empty, so on the day file 2 is applied
  that is **every business**, whatever its number. Each such text is skipped with the reason, visible on the
  reminder or task.
- Today `sms_live` is off in production, so **no real text stops**: dry-run records become skips with
  `no_own_number` or `texting_registration_not_approved`.
- Texts to a business's own team (staff alerts) are unchanged and keep the shared number.
- Inbound handling does not change until a provider webhook is wired to `zella_receive_inbound_sms`.

## 6. Still to do (not built here)

- The Telnyx inbound webhook adapter (section 3) and its tests.
- Screens: sender and registration per business (Messaging, business page; ADMIN_GAPS M-1, M-2, M-11), holds with
  Lift (Messaging), the registration update dialog. The admin functions above are ready for them.
- The admin alerts and readiness that still say "Texts are on but no sender number is set" read `sms_from_number`;
  they should check per-business senders instead (`zella_admin_messaging_alerts`, `zella_messaging_status`,
  `zella_automation_readiness`).
- R1/R2 (two people to approve a switch) for recording a registration as approved: today one admin with comms.manage
  records it, audited.
- Attaching a newly ordered number to the business's 10DLC campaign: the registration is per business; a number
  added later must be attached at the carrier before it texts (record only here).
