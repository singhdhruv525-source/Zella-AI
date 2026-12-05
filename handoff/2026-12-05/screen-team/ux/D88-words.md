# D-88 export delivery (#269): words, key -> text

For the #269 builder (ab7b8322ffc955b4f) and the designer. From owner/D88-export-delivery.md and D88-owner-answers.md
(no Zella Voice approval; runs at once after the owner confirms with a fresh two step code; Zella Voice owners are told;
final export prepared automatically on cancelling and emailed within the 30 days; signed in owner can open it in the
app; transcripts and recordings left out; one file per table; each download shown, notice on the first).
Rules: current DESIGN_SYSTEM.md (no hyphens except the listed ones, "Settings, Security and privacy, Data management"
with commas, full dates "Dec 12, 2026 at 2:14 PM", "Try again", money and security words plain, never playful).
CRM screen: truth and clarity only (conduct 16). Placeholders in {braces}. "two step code" has no hyphen (BRD-6).
Status: DRAFT until the owner approves the mock-up; then this list is final.

## Card (CRM, Settings, Security and privacy, Data management)

| Key | Text |
|---|---|
| card.title | Whole business export |
| card.sub | Everything your business has in Zella Voice except call transcripts and recordings, as one file per table plus your stored files. Zella Voice never sees what's in it. You get an email with a download link, and you can open it here too. |
| card.not_owner | Only the owner can ask for a whole business export. |
| card.other_owner_row | {Asked by another owner}. Only the owner who asked can open it. |
| card.empty | No exports yet. Ask for one below. It's emailed to you when it's ready. |
| card.button | Ask for an export |
| card.button_busy | Asking… |
| card.button_disabled_open | An export is already on its way. (shown as the button's reason) |
| row.asked | Asked {Dec 5, 2026 at 2:14 PM} |
| files.title | Your export's files |
| files.note | These links work for 5 minutes. Opening them is recorded in your audit log. |
| files.open | Open files |
| files.open_busy | Opening… |
| load_failed | Your exports didn't load. Nothing changed. (button "Try again") |

## Row states (one line each; times on the business's clock, labeled)

| Key (status, flags) | Text |
|---|---|
| preparing | Preparing. This can take a while for a large business. |
| preparing.restarted | Started again because a customer's records were erased. It's being prepared. |
| preparing.final | Your final export after canceling. It's being prepared and will be emailed to you. |
| ready.sent / ready.queued | Ready. A download link was emailed to {o•••@example.com}. It works until {Dec 12, 2026}. You can also open it here. |
| ready.sent.final | Your final export is ready. A download link was emailed to {o•••@example.com}. It works until {Dec 12, 2026}. Your data is deleted on {Jan 4, 2027}. |
| ready.not_sent_email_off | Ready. No email was sent, because emails are switched off. You can open it here, signed in, until {Dec 12, 2026}. |
| ready.not_sent | Ready. The email didn't go out. You can open it here, signed in, until {Dec 12, 2026}. |
| ready.none | Ready. No email has gone out yet. You can open it here, signed in, until {Dec 12, 2026}. |
| ready.other_owner | Ready. A download link was emailed to the owner who asked for it. |
| downloads.none | Not downloaded yet. |
| downloads.one | Downloaded {Dec 6, 2026 at 2:14 PM}. |
| downloads.many | Downloaded {3} times, last on {Dec 6, 2026 at 2:14 PM}. |
| failed | It couldn't be made. Nothing was sent. Zella Voice support has been told. You can ask again. |
| failed.not_told | It couldn't be made. Nothing was sent. You can ask again, or contact Zella Voice support if it keeps happening. |
| expired | Expired on {Dec 12, 2026}. Ask again if you need a new one. |
| ended_erasure | Ended because a customer's records were erased. Ask again for a new export. |
| files_deleted | Its files were deleted after it ended. |

Status words, if the row shows one (DotText in the CRM's own style): Preparing, Ready, Downloaded, Failed, Expired,
Ended, Files deleted.

## Confirm pop-up (CRM)

| Key | Text |
|---|---|
| confirm.title | Ask for a whole business export? |
| confirm.contains | Everything your business has in Zella Voice: customers, calls, messages, bookings, notes and stored files, as one file per table. Call transcripts and recordings aren't included yet. |
| confirm.where | When it's ready, a download link is emailed to {o•••@example.com}. It works until {7 days after it's ready}, and you can also open it here. |
| confirm.who | Zella Voice never sees what's in it. Zella Voice owners are told that an export was made. |
| confirm.code_label | Two step code |
| confirm.code_hint | The 6-digit code from your authenticator app. |
| confirm.button | Ask for an export |
| confirm.busy | Asking… |
| confirm.dismiss | Cancel |
| confirm.done | Asked. Your export is being prepared. You get an email when it's ready. |
| confirm.done_email_off | Asked. Your export is being prepared. Emails are switched off, so open it here when it's ready. |

## Errors (each says nothing was started)

| Code | Text |
|---|---|
| CODE_REQUIRED | Enter a fresh two step code to confirm it's you. Nothing was started. |
| CODE_WRONG (if the server gives it) | That code didn't match. Check your authenticator app and try again. Nothing was started. |
| EXPORT_OPEN | An export is already on its way. Wait for it to finish before asking again. Nothing was started. |
| RATE_LIMITED | You've asked for 3 exports today. Try again tomorrow. Nothing was started. |
| NOT_ALLOWED | Only the owner can ask for a whole business export. Nothing was started. |
| EXPIRED (opening files) | This export expired on {Dec 12, 2026}. Ask for a new one. |
| unknown | That didn't work. Try again, or contact Zella Voice support if it keeps happening. Reference: {code}. |

## "Your export has been mailed." pop-up (D-88 exact title)

| Key | Text |
|---|---|
| mailed.title | Your export has been mailed. |
| mailed.body | We emailed a download link to {o•••@example.com}. It works until {Dec 12, 2026}. Each download is recorded, and you're told about the first one. |
| mailed.button | OK |

## First download notice (Q7). Recommendation: in app AND email (security notice; serious words, no jokes)

Why both: the point is to catch a forwarded link. An owner may not open the app for days; an email reaches them the
same day. Email goes through email_live like every email (ARC-8); while off, only the in app notice.

| Key | Text |
|---|---|
| notice.title | Your export was downloaded |
| notice.body | Your whole business export was downloaded on {Dec 6, 2026 at 2:14 PM}. If this wasn't you, contact Zella Voice support. |
| notice.action | See your exports |
| email.subject | Your Zella Voice export was downloaded |
| email.body | Your whole business export for {Harbor Hair Studio} was downloaded on {Dec 6, 2026 at 2:14 PM}. If this was you, there's nothing to do. If it wasn't, contact Zella Voice support right away. |

## Export email (V6) and the final export email

| Key | Text |
|---|---|
| email.ready.subject | Your Zella Voice export is ready |
| email.ready.body | Your whole business export for {Harbor Hair Studio} is ready. The link below works until {Dec 12, 2026}. Each download is recorded. |
| email.ready.button | Download your export |
| email.final.subject | Your final Zella Voice export is ready |
| email.final.body | Your Zella Voice account for {Harbor Hair Studio} was canceled on {Dec 5, 2026}. Here is your final export of your business's data. The link works until {Dec 12, 2026}. Your data is deleted on {Jan 4, 2027}. |

## Download page (/export, public, Zella Voice look)

| Key | Text |
|---|---|
| page.title | Download your export |
| page.body | Your Zella Voice export for {Harbor Hair Studio} is ready. Press the button to get your files. The download is recorded in your business's audit log. |
| page.button | Download your export |
| page.busy | Getting your files… |
| page.files.title | Your export is ready |
| page.files.body | Download each file below. These links work for {5} minutes. Press the button again for fresh ones. |
| page.invalid.title | This link doesn't open an export |
| page.invalid.body | Check that you copied the whole link from the email. If the export was removed, or you're no longer the business's owner, the link no longer works. To get a new export, sign in to Zella Voice and go to Settings, Security and privacy, Data management. |
| page.expired.title | This link has expired |
| page.expired.body | It worked until {Dec 12, 2026}. To get a new export, sign in to Zella Voice and go to Settings, Security and privacy, Data management. |
| page.ended.title | This export has ended |
| page.ended.body | It ended because a customer's records were erased. To get a new export, sign in to Zella Voice and go to Settings, Security and privacy, Data management. |
| page.busy_tries.title | Too many tries |
| page.busy_tries.body | Wait a minute and try again. |
| page.unavailable.title | Your export can't open right now |
| page.unavailable.body | Nothing has changed. Try again in a minute. |

## Admin, read only history (Settings, Businesses, Data lifecycle)

| Key | Text |
|---|---|
| admin.title | Whole business exports |
| admin.sub | Read only. The business owner asks and the export runs at once. Zella Voice never sees what's in it. |
| admin.columns | Asked, Asked by, Status, Ready, Expires, Downloads |
| admin.asked_by | Owner (masked email) / Automatic, final export after canceling |
| admin.clock_note | Times are in {Central Time (Chicago)}. |
| admin.empty | No exports yet. |
| owners_notice.title | A business exported its data |
| owners_notice.body | {Harbor Hair Studio}'s owner asked for a whole business export on {Dec 5, 2026 at 2:14 PM}. Nothing for you to do. |
| owners_notice.final | {Harbor Hair Studio}'s final export was prepared after it canceled on {Dec 5, 2026}. |

## Aligned with design/D88-export-delivery.md (wins over the tables above where they differ)

| Key | Text |
|---|---|
| confirm.button | Ask for the export |
| confirm.error_tail | Every confirm error ends "Nothing was asked." (replaces "Nothing was started." above) |
| row.pill words | Preparing, Ready, Downloaded, Failed, Expired, Ended, Files deleted |
| row.final_label | Final export, business canceled (US spelling "canceled", BRD-3; the design's "cancelled" is a typo) |
| toast.first_download | Your export was downloaded on {Dec 6, 2026 at 2:14 PM}. (plain, never playful: security kind) |
| page.lead (before press) | {Harbor Hair Studio}. Everything except call transcripts and recordings, as one file per table plus stored files. |
| page.audit | The download is recorded in your business's audit log. |
| page.group.tables | Tables, {14} |
| page.group.files | Files, {6} |
| page.links_note | These links work for 5 minutes. |
| page.fresh | Get fresh links |
| page.fresh_busy | Getting fresh links… |
| admin.title | Whole business exports |
| admin.caption | Businesses ask for and get their own exports. Zella Voice can't open them |
| admin.columns | Business, Asked by, Asked (business time), Ready, Downloads, Ended, Status |
| admin.asked_by | Owner (role word only, never a name or email); the final export: "Automatic" |
| admin.final_line | Final export, business canceled |
| admin.empty | No business has asked for an export yet. |
| admin.failed | Results are unavailable. Try again. (the shared DataTable words) |
| admin.state words (DotText) | Preparing, Ready, Downloaded, Failed, Expired, Ended, Files deleted |
Admin captions have no full stop (Admin polish copy rule), so the caption above has none.

## STATUS (main, owner answer): DRAFT, ON HOLD
The owner answered "wait" on the first download email. The mock-up is not built; this list stays a draft. The
email.* first download keys are not decided; the in app notice and toast words stand as drafts too.
