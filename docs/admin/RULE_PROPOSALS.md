# Rulebook change proposals

Agents may only propose changes to `ZELLA_VOICE_RULES.md`; the owner decides and applies them. Each proposal says
which rule, the current wording, the proposed wording, why, and what is built behind it.

## P-2026-12-01-1: `COM-15` reminders chosen by each business

**Owner decision, 1 Dec 2026:** reminder times are chosen by each business, replacing the fixed schedule, with the safe
limits kept.

**Current wording (`ZELLA_VOICE_RULES.md`, Part 12):**

> - `COM-15` **Reminders (§14).** Reminder times follow the notice period (more than 48 h: 24 h and 2 h before; 1–48 h:
>   one reminder; same day: 1 h before; under 1 h: none), inside 07:00–21:00, moved earlier if needed. Rescheduling
>   recalculates; cancelling cancels; never a duplicate.

**Proposed wording:**

> - `COM-15` **Reminders (§14).** Each business chooses its reminder times: up to 3, each from 15 minutes to 7 days
>   before the appointment. Without a choice, its industry's default applies, then the platform default (more than
>   48 h ahead: 24 h and 2 h before; 1–48 h: one, 2 h before, or 1 h when 2 h has passed; same day: 1 h before; under
>   1 h: none). Whatever the choice, a reminder goes only between 07:00 and 21:00 in the recipient's local time
>   (`COM-3`), moved earlier when needed, to 20:00, and never past the appointment; if no earlier time remains after the booking,
>   it is dropped. "N days before" keeps the appointment's clock time across daylight-saving changes (`DB-10`).
>   Rescheduling recalculates; cancelling cancels; a change of the business's or the customer's time zone
>   recalculates; never a duplicate.

**Why:** the owner's decision; and the old wording described a schedule production never followed (production
honored the business's choice, but with no 07:00–21:00 window, no daylight-saving handling and a flat 24 h fallback;
`docs/archive/admin/TIMEZONE_AUDIT.md` section 1).

**Built behind it (applied 9 Dec 2026):** `sql/zella_reminder_times.sql` with `sql/zella_customer_timezone.sql`; tests
`tests/timezones/run.sh`.

**Settled by the owner (1 Dec 2026, `docs/admin/OWNER_DECISIONS.md`):** T1 at most 3 times (the screens and the edge
save now cap at 3); T2 15 and 30 minutes stay (the wording keeps "from 15 minutes"); T3 a reminder moved out of the
night goes at 20:00, so the proposed wording becomes "moved earlier when needed, to 20:00, and never past the
appointment"; T4 the reminders already waiting are recalculated when the change is applied. Only the rulebook edit
itself remains for the owner.

**Also to align, if accepted:** `docs/ARCHITECTURE.md` REQ-MSG-30 and D-03 (§14.1, §23.1) say the same in the
architecture's words; this branch updates REQ-MSG-30 to describe what is built and marks the rule change as pending.

## P-2026-12-01-2: `DB-10` usage months in the business's own time zone

**Owner decision T5, 1 Dec 2026:** usage months for businesses without a subscription use the business's own month in
its time zone.

**Current wording:** `DB-10` lists "today", reports and opening hours in the business's (or location's) time zone.

**Proposed addition to `DB-10`:** "... ; usage months of a business without a subscription period are its own calendar
month in its time zone; a subscription's period is the payment provider's."

**Built behind it (applied 9 Dec 2026):** `sql/zella_usage_month.sql`; tests `tests/usage_month/run.sh`.
