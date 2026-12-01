# Owner decisions, 1 Dec 2026

The owner approved the lead's recommendations ("your recommendation, go ahead"). Rule changes are still proposals
until the owner edits `ZELLA_VOICE_RULES.md`. Production changes still need the owner's approval, one at a time (`NN-4`).

## After-setup controls (PR #169)

| # | Decision |
|---|---|
| A1 | The word typed to confirm a number request is REQUEST, not BUY. Nothing is bought until a second Zella Voice owner approves it. |
| A2 | The business app also refuses overlapping closed days; "past" uses the business's time zone. |
| A3 | Build the read-only stage for nonpayment (`BIL-6`) before payments go live. |
| A4 | Number requests made while ordering is off are recorded as requests, not refused. |

## Greeting (PR #167)

| # | Decision |
|---|---|
| G1 | The default greeting drops the industry word: "You're speaking with the Zella Voice AI receptionist." |

## Time zones and reminders (PR #168)

| # | Decision |
|---|---|
| T1 | Each business chooses its reminder times, at most 3. The screens cap at 3. |
| T2 | 15 and 30 minutes stay allowed. |
| T3 | A reminder moved out of the night goes at 20:00. |
| T4 | Reminders already waiting are recalculated when the change is applied. |
| T5 | Usage months for businesses without a subscription use the business's own month and time zone. |

## Earlier open recommendations, approved the same way

| # | Decision |
|---|---|
| E1 | Contact hours: an industry or a business may be stricter than the platform, never looser (`COM-4`). |
| E2 | Languages: English and Spanish only until plans add more (`AI-22`). |
| E3 | Industry changes reach businesses as a reviewed version they accept, not at once. |
| E4 | Every AI model change passes the evaluation set and is owner only (`AI-15`). |
| E5 | Safety lines: owner only, with legal review for regulated industries. |
| E6 | Retention per industry: decided with counsel before launch (`PRV-4`). |
| E7 | Every price the AI says is a structured, owner approved amount (`DB-11`). |
| E8 | Multi-location is not sold at launch; the plan's locations field is hidden until Locations is built. |
| E9 | "Document uploaded" events on the Overview show only to admins who can open the Verification desk. |
| E10 | The identity migration goes live before the edge functions that read `industries.identity`. |
| E11 | Overdue cancellations run from a database scheduled job, not from someone opening a page. |

## Industries (PR #170), approved the same way

| # | Decision |
|---|---|
| I1 | An industry update is accepted for a business by its owner, or by a Zella Voice admin with a written reason. |
| I2 | An owner-only "apply to all now" path exists for safety lines only, audited, for urgent safety fixes. |
| I3 | A business may stay on an old industry version for 90 days, with reminders; then the update applies automatically, keeping the business's own changes. |
| I4 | Regulated industries are the BIZ-8 list: healthcare, dental, legal, financial services, insurance and childcare. |
| I5 | The Pilot launch state shows grey, like Not launched. |

## Security (PR #171)

| # | Decision |
|---|---|
| S1 | Production's three `backup_20261104_*` tables are protected the same way (row security and the two-step sign-in rule) and kept. Deleting them needs a separate, explicit owner approval. |
