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
>   (`COM-3`), moved earlier when needed and never past the appointment; if no earlier time remains after the booking,
>   it is dropped. "N days before" keeps the appointment's clock time across daylight-saving changes (`DB-10`).
>   Rescheduling recalculates; cancelling cancels; a change of the business's or the customer's time zone
>   recalculates; never a duplicate.

**Why:** the owner's decision; and the old wording described a schedule production never followed (production
honored the business's choice, but with no 07:00–21:00 window, no daylight-saving handling and a flat 24 h fallback;
`docs/admin/TIMEZONE_AUDIT.md` section 1).

**Built behind it (not applied):** `sql/zella_reminder_times.sql` with `sql/zella_customer_timezone.sql`; tests
`tests/timezones/run.sh`.

**Open for the owner** (`docs/admin/TIMEZONE_AUDIT.md` section 5): the maximum of 3 (the wizard offers up to 7 today),
whether 15 and 30 minutes stay allowed, and whether "moved earlier" means 20:00 or the last minute before 21:00.

**Also to align, if accepted:** `docs/ARCHITECTURE.md` REQ-MSG-30 and D-03 (§14.1, §23.1) say the same in the
architecture's words; this branch updates REQ-MSG-30 to describe what is built and marks the rule change as pending.
