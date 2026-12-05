# R9 words: closed days and special hours from the admin business page (D-117)

Words for the screen team (step 3), from owner/R9.md. Admin dashboard, business page > AI receptionist tab, beside
Opening hours. Draft until the designer's R9 design exists; I align labels to it then. Waiting on main: L1 (what
counts as an overlap) and L2 (is the owner told). Placeholders in {braces}. Times use the business's clock format
("9:00 AM"), dates "Dec 24" (with the year when it isn't this year). Glossary: ux/glossary.md.
Words: "closed day" (a full day closed), "special hours" (a day with different hours). The card holds both.

## Card "Closed days and special hours"

| Element | Words |
|---|---|
| Title | Closed days and special hours |
| Description | Days the business is closed or keeps different hours. The AI receptionist follows them. |
| Time zone line (always shown) | Dates and times are in the business's time zone ({America/Chicago}, now {2:41 PM}). |
| Header button | Add closed day |
| Column headers | Dates, Type, Label, Added by, (actions) |
| Type, full day | Closed all day |
| Type, special hours | Open {9:00 AM} to {12:00 PM} |
| Today marker (row pill, info) | Today |
| Label empty | No label |
| Added by | {name}, business member / Zella Voice admin, with the date: "Zella Voice admin, Dec 5" |
| Past toggle | Show past ({n}) / Hide past |
| Showing line | Showing today and coming days. / Showing all, newest first. |
| Row action | Remove |
| Empty | No closed days coming up. Closed days and special hours you add show here, and the AI receptionist tells callers on those days. |
| Empty, past view | No closed days yet. |
| Load failed | Closed days didn't load. Nothing changed. Try again. (button "Try again") |
| Locations line (owner MUST 6), one location with its own | {Main Street} has {2} closed days of its own. See Locations. |
| Locations line, several | {3} locations have closed days of their own. See Locations. |
| Locations line, not known | Location closed days didn't load. See Locations. |
| No permission (no businesses.manage) | (no button, no Remove; table only) |
| Business header hint (owner SHOULD) | Closed today: {Christmas} / Special hours today: {9:00 AM} to {12:00 PM} |

## Add pop-up

| Element | Words |
|---|---|
| Title | Add a closed day for {business name} |
| Type (radio, legend "Type") | Closed all day / Special hours (open part of the day) |
| From date | From |
| To date | To (optional) |
| To hint | Leave empty for one day. Up to 366 days. |
| Opens / Closes (special hours) | Opens / Closes |
| Label | Label (optional) |
| Label hint | Shown on this page and the business's hours page, for example "Christmas". Callers don't hear it. |
| Reason | Reason |
| Reason hint | 10 to 300 characters. Kept in the audit log, which the business's owners and admins can read. |
| Reason placeholder | For example: the owner called to say they close for the holidays. |
| Effect line, closed all day (owner MUST 2, shown live once dates are filled) | On {Dec 24 to Dec 26}, the AI receptionist tells callers the business is closed and offers no times. Callbacks and reminders wait for the next open day. |
| Effect line, special hours | On {Dec 24}, the AI receptionist offers times only from {9:00 AM} to {12:00 PM}. |
| Night-before note (only when the day before has hours past midnight) | Hours that start the night before still finish as usual. |
| Bookings line, server count > 0 (owner MUST 3, warning) | {3} appointments are booked on these days. Adding this doesn't cancel or move them. Contact those customers yourself. |
| Bookings line, 0 | No appointments are booked on these days. |
| Bookings line, not known | It isn't known whether appointments are booked on these days. Check the calendar before saving. |
| Owner notice line (only if L2 says the owner is told) | The business owner gets a notice in the app. |
| Confirm | Add closed day (special hours: "Add special hours") |
| Busy | Adding… |
| Success | Closed day added: {Dec 24 to Dec 26}. / Special hours added: {Dec 24}, {9:00 AM} to {12:00 PM}. |
| Dismiss | Cancel |

"appointments" is the industry's word (term("appointments")); the admin page uses the business's own word.

## Refusals (in the pop-up; each ends "Nothing was saved.")

| Code | Words |
|---|---|
| OVERLAP (wording depends on L1) | These dates overlap {a closed day / special hours} already set ({Dec 24 to Dec 26}). Remove that one first, or pick other dates. Nothing was saved. |
| IN_THE_PAST | {Dec 3} has already passed in the business's time zone. Pick today or a later date. Nothing was saved. |
| TOO_LONG | A closed period can be at most 366 days. Nothing was saved. |
| BAD_DATES | The To date is before the From date. Nothing was saved. |
| BAD_HOURS | The closing time must be after the opening time. Nothing was saved. |
| REASON | Give a reason of at least 10 characters. Nothing was saved. |
| NOT_ALLOWED | Your admin role doesn't allow changing a business's hours. Nothing was saved. |
| TWO_STEP | Confirm it's you with your two step code, then try again. Nothing was saved. |
| Unknown / network | It isn't known whether the closed day was saved. Reload the page to check before adding it again. |

## Remove pop-up (owner MUST 8)

| Element | Words |
|---|---|
| Title | Remove the closed day {Dec 24 to Dec 26}? (special hours: "Remove the special hours on {Dec 24}?") |
| Body, future | On these days the AI receptionist offers times again from the normal opening hours. |
| Body, in progress today | Normal opening hours apply again from now. The rest of the period opens as usual. |
| Bookings | (none: removing opens times, it creates no conflict) |
| Reason | same field as Add |
| Confirm | Remove closed day |
| Dismiss | Keep it |
| Success | Closed day removed: {Dec 24 to Dec 26}. |
| NOT_FOUND | This closed day was already removed. Reload the page to see the list. Nothing changed. |
| Unknown | It isn't known whether the closed day was removed. Reload the page to check. |

## Business owner's notice (only if L2 says so; no personal data)

- Added: title "Zella Voice added a closed day"; body "{Dec 24 to Dec 26}: your AI receptionist tells callers you're closed. See Opening hours."
- Special hours: title "Zella Voice set special hours"; body "{Dec 24}: open {9:00 AM} to {12:00 PM}. See Opening hours."
- Removed: title "Zella Voice removed a closed day"; body "{Dec 24 to Dec 26}: your normal hours apply again. See Opening hours."

## CRM hours page (functional fix only, D-148)

- Overlap refusal: "These dates overlap a closed day you already have ({Dec 24 to Dec 26}). Nothing was saved."
  (special hours: "...overlap special hours you already have ({Dec 24}, {9:00 AM} to {12:00 PM})...")

## Final, aligned with design/R9.md (wins over the sections above)

| Element | Words |
|---|---|
| Card title | Closed days |
| Description | Days the AI receptionist treats as closed or with special hours. |
| Time zone line | Dates and times are in the business's time zone ({Central Time (Chicago)}). |
| Card button | Add closed days |
| Columns | Dates, What, Label, Added by (actions: no header, aria-label "Actions") |
| Dates line 2 | {Wed}, {3 days} (one day: "{Wed}") |
| What pill | Closed (warning) / Special hours (info) with line 2 "{9:00 AM} to {12:00 PM}" (12-hour clock, the business's format; never "09:00") |
| Running today | Pill "Closed today" (danger) in the What cell instead of "Closed" |
| Added by | {name} ({Owner}) / Zella Voice admin; line 2 the date ("Dec 5, 2:31 PM") |
| List line | Upcoming / Past |
| Toggle | Show past / Hide past |
| Read-only line | Only an admin with businesses.manage can add or remove closed days. |
| Pop-up kind (legend "Kind") | Closed all day / Special hours |
| What box heading | What callers hear |
| Bookings box heading | Bookings on these days |
| Bookings: checking | Checking bookings… |
| Bookings: none | No bookings on these days. |
| Bookings: some | {3} {appointments} are booked on these days. They aren't canceled or moved. Contact those customers yourself. |
| Bookings: couldn't check | Couldn't check bookings. The server still checks the dates when you save. |
| Owner-notice line (if L2 = yes) | The business owner is told in their app. |
| Pop-up buttons | Go back / Add closed days (busy "Adding…") |
| Remove buttons | Keep closed day / Remove closed day |
| Header pill (business page) | Closed today: {Christmas} (no label: "Closed today") |
Everything else (effect lines, refusals, remove bodies, notices, CRM refusal) stays as above.

## After the owner's answers (D-157, D-158); wins over everything above

- Overlap refusals (D-157: a full closed day can't overlap anything; separate special-hours ranges on one date are
  allowed; identical or overlapping ranges are refused). Name the clashing entry:
  - with a closed day: "These dates overlap a closed day already set ({Dec 24 to Dec 26}). Remove it first, or pick other dates. Nothing was saved."
  - closed day over special hours: "These dates overlap special hours already set ({Dec 24}, {9:00 AM} to {12:00 PM}). Remove them first, or pick other dates. Nothing was saved."
  - special hours over special hours: "These hours overlap special hours already set on {Dec 24} ({9:00 AM} to {12:00 PM}). Pick hours that don't overlap. Nothing was saved."
  - CRM hours page: same three sentences with "you already have" in place of "already set".
- D-158: the owner's notice always goes. Pop-up line (always shown): "The business owner is told in their app."
  Notices as in "Business owner's notice" above (no longer conditional).
- Bookings warning unchanged (L3 still open).
- Effect line start: one day "On {Dec 24}, ..."; several days "From {Dec 24} to {Dec 26}, ...". Special hours with
  several ranges list them: "...offers times only from {9:00 AM} to {12:00 PM} and {2:00 PM} to {4:00 PM}."
  In-form overlap on a range row: "These hours overlap another range on this day."; on save: "Two of these ranges
  overlap. Pick hours that don't overlap. Nothing was saved." Range rows: "Opens", "Closes", icon button "Remove this
  range" (aria-label), "Add another range" (up to 4).

## PAUSED (D-163, main, 5 Dec 2026)
Admins don't add or remove closed days; the business owner decides their holidays. Everything above about the add
pop-up, remove pop-up and owner notices is on hold. Waiting for the re-scoped brief: read-only closed days on the admin
page, plus the D-157 overlap words for the CRM hours page (those words above stay valid).

## FINAL after D-163 (read only on the admin page; wins over everything above)
| Element | Words |
|---|---|
| Card title | Closed days |
| Description | The business sets these in its app, Settings, Hours. Zella Voice can't change them. |
| Time zone line | Dates and times are in the business's time zone ({Central Time (Chicago)}). |
| Locations banner | {Main Street} has {2} closed days of its own. See Locations |
| List line / toggle | Upcoming / Past and upcoming; Show past / Hide past |
| Columns | Dates, What, Label, Added by |
| What | Closed / Closed today / Special hours + "{9:00 AM} to {12:00 PM}" per range |
| Added by | {name} ({role}), line 2 the date |
| Empty | No closed days coming up. The business sets its closed days in its own app. |
| Didn't load | Closed days didn't load. Nothing changed. (button "Try again") |
| Header pill | Closed today: {label} |
Part B, the CRM hours page: the three D-157 overlap refusals in "After the owner's answers" above, with "you already have".
No add, remove, effect, bookings, reason or owner notice on the admin page.
- Per current DESIGN_SYSTEM: time zone line reads "Central Time (Chicago)"; Label empty is "None"; Added by date is
  "Dec 2, 2026 at 10:15 AM" (or "3 days ago" with the exact time on hover); places read "Settings, Hours" (already so).
- Time zone line, final (formatTimeZone already adds the city in brackets): "Dates and times are in the business's time
  zone: Central Time (Chicago)." Column "Kind" ("Closed all day" / "Special hours" + ranges), "Status" DotText
  ("Closed today", "Coming up", "Past"), toggle chip "Show past, {n}", Added by = role word + date.
