# Zella Voice writing

How Zella Voice words read: in the app, emails, texts, notifications and the AI receptionist's speech. Moved unchanged
from `docs/DESIGN_SYSTEM.md` on 13 Dec 2026, when that file was rewritten around the shadcn UI Kit (D-283). The
rulebook's word rules (`BRD-1` to `BRD-5`, `UX-9`, `UX-10`) still bind; `npm run lint` checks the no dashes rule.


## CRM words are professional (owner, 24 Dec 2026)

The owner, on a page that said "is who they usually see" and "Their story": "look at the words youre using", "that should be professional
sentence and words". So every label, heading, button and message in the CRM uses the short, standard word:

| Say | Not |
|---|---|
| Activity | Their story, The story so far |
| Assigned to, Unassigned, Assign | Who looks after them, Nobody has it yet, Give to someone |
| Overdue, Today, Upcoming, Completed | Late, Later, Finished |
| Due date | The day |
| Approve, Decline | OK, No |
| Inactive, Regular | Not seen for a while |
| New, Contacted, Qualified, Booked, Lost | Talking, Good fit, Didn't work out |
| Total paid, Balance due | Paid so far, Owed |
| No upcoming visit | Nothing booked |
| Duration, Date, Start time, End time | Length, Day, Start, End |
| Available, Available times, No availability | Open, Open times, Fits |
| Any available, All staff | Anyone, Everyone |
| All day, Start date, End date | Whole days, First day, Last day |
| Scheduling conflict, On hold | Needs rearranging, Held |
| Requested by phone, Requested online | Asked on a call, Asked on your website |
| Internal note, Related record | Team note, For |
| Unblock time, Continue with this time | Open this time, Use this time anyway |

A label is a noun, a button is a verb, an empty state says what is missing. No jokes, no small talk, no praise.

## Writing (owner's rule, 14 Nov 2026)

- **No dashes or hyphens anywhere people read text**: screens, emails, texts, notifications and what the AI
  receptionist says. Not "—", not "–", not a hyphen between words (the one exception is a lone "–" for an empty value,
  below).
  - Exception (owner, 4 Dec 2026): these standard billing words keep their hyphen, and only these: "add-on" and
    "add-ons" (also "Add-ons"), "one-time", "6-digit" (only in "6-digit code"), "5-day" (only in "5-day trial") and
    "sign-in"; `check-dashes.mjs` allows those two only in those phrases. Every other hyphen in text
    people read stays banned (so "8-digit" or "7-day" are written "8 digit", "7 day"), and long dashes are never allowed.
  - A pause in a sentence becomes a full stop or a comma: "Minutes used up. New calls go to your fallback number."
  - A range uses "to": "9:00 to 17:00", "1 Nov to 30 Nov", "1 to 25 of 80".
  - Empty values (owner decision D-317, 20 Dec 2026): an empty or not set value shown on its own (a table cell, a fact
    row) is one small en dash, "–", never blank and never "—" (`EMPTY` and `orDash` in `web/src/lib/format.js`;
    `EmptyValue` in `web/src/admin/adminOps.jsx` draws it with a spoken name: "Not set" for configuration, "Never" for
    times, "Not available" for counts the server didn't send). This lone dash is the only one allowed: never inside a
    sentence, a label or a message, and `check-dashes.mjs` allows it only as a whole string or as JSX text on its own.
    A value that failed to load is not empty: it says so in words with Try again (`UX-1`), never a dash. A sentence
    keeps its own words ("Never checked", "No calls yet"), and an empty list keeps its empty state sentence.
  - Nothing to show (owner, 25 Dec 2026: "If there is no business, no real customer, things should say not set up where
    this is required, number 0 or –"). Four cases, four wordings, never mixed:
    1. **Nothing yet** (no businesses, calls or runs): the number 0, or for a rate or an average with nothing to work
       from, a sentence naming what is missing ("No calls yet", "No finished runs yet", "No ratings yet").
    2. **An empty value:** the lone en dash, as above.
    3. **Needs setting up first** (no plan saved, no unit cost entered, a provider's key not added): "Not set up".
    4. **Couldn't be read** (a failed or missing answer): "Not available", with Try again where the page has it. Only
       this case. A count that couldn't be read is never sent or shown as 0 (`UX-1`).
    While a read hasn't answered yet the place shows "…", not "Not available". `web/tests/emptyWords.test.mjs`.
    Another meaning takes its own words, never a bare "Not available": "Not in this plan", "Not available yet" (not
    built or not switched on), "Not for your role". The database's own technical sentence is never shown: the CRM says
    "That didn't work. Try again, or contact Zella Voice support if it keeps happening." with the code as a reference.
    When the database refuses the person's role it says that: "Your role can't change this. Ask an owner or admin."
  - Times read "5 days ago" or "Yesterday" (never "5 d ago"), with the exact time on hover; dates and times in full read
    "Nov 16, 2026 at 2:49 PM". Time zones read "Eastern Time (New York)", not "America/New_York". Column heads say
    the period in words: "AI calls, last 30 days".
  - Compound words are written as separate words, or as one word where that is the usual spelling: follow up,
    sign in, no show, check in, walk in, two step sign in, auto reload, pay as you go, read only; callback, checkup,
    roundup, setup, Ecommerce. The billing words in the exception above keep their hyphen.
  - Phone numbers use spaces: (555) 010 2040.
  - Code is not text: class names, routes, keys, stored values, file names, web addresses and locale tags keep theirs.
  - Wording pass (owner, 25 Nov 2026), both apps: labels are sentence case, never spaced capitals; "still working" is
    one ellipsis character ("Loading…", "Trying again…"), and choices have no dots ("Choose"); a failed load says what
    didn't load and offers "Try again" (one name for that action); an empty list offers the page's own add button
    (`.ba-empty-actions` in the CRM); a figure that didn't load is a small note (`.ba-kpi-missing`), never a big
    "Not available"; a line joining facts reads as a sentence with commas, not middle dots. The CRM writes "and", not
    "&". Admin screens never show code or setup file names or database talk (an uploaded document's own name, as in
    Verification, is content and is shown): a missing setup note says what isn't switched on, with
    any file name in the note's hover tip.
- `npm run lint` runs `web/scripts/check-dashes.mjs`, which fails on any dash or hyphen in the app's text
  (`npm run check:writing` lists them): a hyphen after a letter or a number ("follow-up", "8-digit"), in JSX text
  between tags, next to an expression, or on lines of its own inside an element, and in label props given as an
  expression (`title={...}`). The owner's billing words above pass, whole and in any case (`ALLOWED_HYPHENS` in the
  script). Its tests are in `web/tests/checkDashes.test.mjs`.

## Writing guide (owner, 27 Nov 2026; notifications changed 28 Nov 2026)

How every screen, toast, notification and email is worded, in both apps. It builds on the Writing rules above; the
rulebook's `BRD-1` to `BRD-6` and `UX-2`, `UX-10`, `UX-11` stay the source of each rule.

**Tone.** Plain and calm on screens, in errors and in emails. Say what happened, then what it means for calls or
money, then what to do. Short sentences and everyday words, no slogans. Warmth comes from being specific ("Your
receptionist keeps answering until Dec 1."). Good models: onboarding (`onboarding/StartScreens.jsx`) and the public
link pages (`Reschedule.jsx`, `WaitlistOffer.jsx`).

The one exception (owner, 28 Nov 2026, after "plain and calm" on 27 Nov): **CRM notifications and success toasts are
playful**. They may joke, vary their wording and use exclamation marks ("Fresh lead! Someone's interested in you.",
"Saved. Looking good."). Never in these, which stay plain and serious with no jokes, no variants and no exclamation
marks: money and billing (payments, past due, refunds, disputes, plan changes), service problems and outages,
errors, urgent and safety alerts (they show the server's own title), and security and sign in. No surveillance
phrasing anywhere ("was listening", "taught us").

**Headings and labels.** Sentence case with a capital first letter ("Audit logs", "Follow up", "No show rate"). Name
the thing, not a teaser. No spaced capitals, no slogans ("Every business. One platform."). Field labels and table
heads start with a capital ("Walk ins welcome").

**Buttons.** Sentence case, verb first, saying what happens: "Schedule callback", "Mark contacted", "Save and
continue", "Keep my plan". One name per action: **Try again** for a failed load or step (never Retry), **Send again**
for a message, **Remove** to take something off a list, **Delete** only when data is gone, **Cancel** to close a
dialog without saving. Working states use one ellipsis character: "Saving…", "Sending again…".

**Errors.** What happened, then the next step (`UX-10`), and whether anything was saved when that matters:
- "We couldn't load your workspace. Check your connection and try again." (with Try again)
- "That time is no longer free. Pick another time."
- "That didn't work. Try again, or contact Zella Voice support if it keeps happening. Reference: <code>." (for an internal code no screen explains yet)

Never show raw server text, table names, file names or "database update" on screens; log the detail
(`console.error`) and keep a short code only as a reference for support. When something isn't switched on, say so
and who can switch it on: "This isn't switched on for your workspace yet. Ask the Zella Voice team."

**Confirmations and toasts.** Shown only after the server confirms (`UX-2`), in plain past tense as the code writes
them: "Details saved.", "Callback scheduled.", "Reservation canceled.". In the CRM, `warm()` may turn a success into
a playful variant ("Saved. Looking good.", "Confirmed! It's in the calendar."), keeping the fact. It never touches a
message about money, service, errors or security (`SERIOUS_MESSAGE` in `web/src/zellaVoice.js`), which is shown as
written.

**Dialogs.** A question title that names the object, then what is lost: "Remove Google Calendar? Its saved sign in
details are deleted." The confirm button repeats the verb ("Remove", "Cancel callback").

**Empty states.** What will appear here and how to get it (`UX-11`): "No on call schedule yet. Add who covers
evenings and weekends." In the bell, one of a few calm lines such as "All quiet. Nothing needs you right now."

**Not available yet.** One plain line naming the feature ("Attachments aren't available yet.", "Guides are coming
soon."), then what works today and who to ask. Never how it would be built.

**Notifications.** A label of two or three words, a headline that keeps the name, time or number the server sent,
the server's body with the facts, one action. Playful headlines are fine for leads, bookings, messages, the team and
celebrations; money, service, error, urgent and security kinds read plainly (`SERIOUS` in `web/src/zellaVoice.js`),
and urgent notifications show the server's own title. The AI receptionist is "it", never "she".

**Mechanics.** No dashes or hyphens in text, except the owner's billing words listed above (add-on, one-time,
6-digit, 5-day, sign-in) ("follow up", "sign in" as a verb, "6-digit code", "5 minute mark", "1 hour
arrival window"). US spelling ("canceled", "inquiry", "color", "gray", "license", "favor", "takeout", "traveler").
"Zella Voice" in full, always. Sentence case. A line joining facts uses commas, not middle dots ("Incoming call, Nov
16, 2:49 PM"); a dot stays only between links in a footer. Write plurals out ("3 calls", not "call(s)") and "a
month", not "/ month". Places in the app read "Settings, Billing". Times use 12 hours ("6 PM"). The CRM writes
"and", not "&"; the admin's grouped page names keep "&".

| Use | Don't use |
|---|---|
| Zella Voice (in full) | Zella, zella voice, Zella side |
| AI receptionist; "your AI receptionist"; the business's own name for it (for example Ava); "it" | assistant, voice assistant, phone assistant, voice agent, AI agent, AI Agents, the AI, AI (alone), she |
| AI receptionists (admin page and menu) | AI Agents |
| plan | membership; subscription outside billing records |
| Paused for payment (a business whose service is stopped because its plan is unpaid; "Paused" in a status badge) | Suspended, Stopped, Locked, Read only, Past due outside billing records |
| Viewer (the read-only business role) | Read only user, Guest, Observer |
| Try again; Send again for a message | Retry, Retry sending |
| canceled, cancellation | cancelled |
| inquiry | enquiry |
| on call schedule; weekly schedule | rota |
| auto reload | auto-reload, autoreload |
| follow up, no show, walk in, check in, sign in, opt out, two step sign in, pay as you go | follow-up, no-show, walk-in, check-in, opt-out (sign-in is allowed, owner, 4 Dec 2026) |
| six digit code, or 6-digit code (owner, 4 Dec 2026) | any other number with a hyphen: 8-digit code |
| Not available yet; Coming soon | isn't built, isn't wired, needs a database update |
| and (in the CRM) | & (in the CRM) |

## Notifications: playful, with serious money and service

Every notification (banner, pop up, bell item, email) follows one pattern, in the business's own words. CRM
notifications and toasts are playful (owner, 28 Nov 2026, which reverses the plain and calm wording of 27 Nov): random
variants, jokes and exclamation marks are fine. Money and billing, service problems, errors, urgent or safety alerts
and security stay plain and serious, one line each (see Writing guide above):

| Part | What it is |
|---|---|
| Picture | A ring that fills to the percentage (usage), or an icon on a soft tile that says what happened (phone, calendar, chat, envelope, star, shield, refresh) |
| Label | Two or three words above the headline: Heads up, Action needed, Topped up, Still answering, Paused for now, Celebration |
| Headline | Playful for good news and everyday work ("Doorbell! Sam Lee has arrived.", "Fresh lead! Someone's interested in you."); plain for money, service, errors, urgent and security ("Your payment didn't go through.") |
| Body | The facts: numbers, the date things reset, what happens to calls and messages, money involved |
| Action | One clear main button (and at most two others) |

- Colour says how urgent it is: green good news, blue information, warm brown business moments, amber heads ups,
  red urgent or action needed. The label always says it in words too.
- Red notices can't be dismissed until the problem is fixed; the others can. Pop ups fade after a few seconds.
- Each business sees the notifications for its own kind of business plus the general ones; the wording uses its
  terms (chairs, patients, tables, jobs, viewings, tenants).
- No emoji, no dashes; jokes only where the Writing guide allows them. Motion (filling rings, fades) stops for people who prefer reduced motion.
- Emails use one layout (`web/supabase/functions/_shared/businessEmails.js`, re-exported for the admin preview by
  `web/src/emails/businessEmails.js`; owner decision MA4). See **Emails** below. Email clients can't read CSS
  variables, so `EMAIL_COLORS` copies the hex values from `tokens.css`; `web/tests/businessEmails.test.mjs` fails if
  they drift.
- Pop ups (`.ba-toast`) sit on the plain card colour: no colour wash, no confetti, and the bell doesn't shake. The
  tone shows in the coloured left edge, the icon and the label (owner, 25 Nov 2026).
- In the CRM, `voiceTitle(n)` in `web/src/zellaVoice.js` picks each kind's headline (one plain line for the kinds
  in `SERIOUS`; urgent ones keep the server's own title), `warm(message)` gives success toasts their playful wording
  (never for money, service, error or security messages), and `noteStyle(n)` gives each notification its icon, tone
  and label. The five
  tones are classes `tone-good`, `tone-brand`, `tone-info`, `tone-heads` and `tone-urgent` on `.ba-toast`,
  `.ba-note-icon` and `.ba-kicker` (`BusinessApp.css`), built only from the `--ba-success`, `--ba-primary`,
  `--ba-info`, `--ba-warning` and `--ba-danger` tokens and their soft backgrounds.

## Emails (owner decision MA4, 2 Dec 2026)

One layout for every email to a business and its team; a catalogue entry says what to show, never how (no HTML, no
colors, no industry branch). Approved mock-up: the email and PDF mock-up of 2 Dec 2026. Samples (600 and
375 px, light and dark): removed on 9 Dec 2026, in git history (`docs/admin/screenshots/emails/`).

- **Anatomy.** The official Zella Voice logo (`/brand/zella-voice-logo-sidebar.png`, 140 by 29, alt "Zella Voice"; the
  white file in dark mode; never the wordmark alone), the business's logo from brand-assets (https only) or a tinted
  initials tile, a tinted band with a label chip that always has a word (UX-14) and the date with its zone, the
  summary card (one or two sentences, up to four stats, one tinted), the parts, one mocha button plus at most two quiet
  links, and the footer: the business, who it was sent to and their role, why, how to stop or change it, support, the
  legal line.
- **Five tones.** good, info, heads (heads up), urgent (action needed), brand. The tone sets the band, chips and icon
  tiles; the words don't change with it. Money, service, security and emergencies stay plain in every tone.
- **Parts.** Icon rows, Now and After, receipt card (lines, period, total, currency), timeline (Done, Now, Next),
  stats cards, meter (numbers written out), alert, checklist, paragraph. A new email picks parts; it never adds HTML.
- **Email clients.** Tables and inline styles, 600 px with an Outlook only fixed table, system fonts only, PNG icons
  from `/brand/email/` (48 px shown at half size, alt "", made by `web/scripts/email-icons.mjs`), under 100 KB.
  Dark mode: light colors inline; `color-scheme` metas and dark classes for Apple Mail and Outlook.com
  (`[data-ogsc]`); Gmail's own inversion is accepted as it is.
- **Words.** "Zella Voice" in full, joined by a non breaking space; American dates with the zone ("Feb 1, 2027 at
  9:00 AM, Chicago time"); amounts with their period and currency; no caller or customer details at all, for every
  industry (the generic N1 email says only what kind of thing needs the reader); documents are links, never
  attachments. Welcome, invitations, go live and summaries may have one light line; everything else is plain.
- **Documents** (receipts and confirmations): one US Letter page in the same palette
  (`_shared/businessDocuments.js`), printed or saved as PDF from the `/documents` page; amounts from stored cents.
