# Design: D-88 export delivery (PR #269 rework), screen team step 2

Inputs: `owner/D88-export-delivery.md`, `owner/D88-owner-answers.md`, the current #269 screens (branch
claude/export-owner-delivery: `docs/admin/screenshots/export-owner/`, `export-link/`), and the CURRENT
`docs/DESIGN_SYSTEM.md` on origin/main (fetched). Words: the UX writer (a3106a17b13a548e0); quoted strings are the
owner-reviewer's or placeholders. Mock-up per conduct 28: the real app pages with a stand-in, no controls bar.

Three places, three different rule sets:
- CRM Settings card: the CRM's own look and pop-ups (DESIGN_SYSTEM: "The business CRM keeps its own approved pop-ups and
  never uses this one"), functional and truthfulness changes only (conduct 16). So the brief's "shared Popup" becomes
  the CRM's own `Confirm` (SettingsKit `Confirm` renders `CrmConfirm` inside the CRM automatically).
- Public `/export` page: "Sign in and the public pages always use Classic" (DESIGN_SYSTEM, top), the existing
  `cp-page`/`cp-card`; and UX-22: no admin stylesheets (the #269 review's should 1).
- Admin history: the admin rules (Tables, Admin polish, Pop-ups MA3).

## 1. CRM: Settings > Security and privacy > Data management > Whole business export
Existing `Card` (SettingsKit) and `zs-rows` list. No new layout.
- **Card text:** one sentence for what is in it (owner Q5): everything except call transcripts and recordings; one for
  where it goes (emailed to the owner who asks; also opens here, signed in). No "7 days" in the card sub.
- **Action:** `zs-btn primary` "Ask for an export" (the card's one primary), disabled while one is open or running with
  the reason next to it (DESIGN_SYSTEM Buttons: a disabled primary always has a short reason). Owner only; others see
  the existing "Only the owner can ask for a whole business export."
- **Confirm (CRM `Confirm`, owner decision 1, SEC-18):** title "Ask for a whole business export?"; body: what is in it
  (the Q5 sentence), where it goes (masked email), that it runs at once and Zella Voice owners are told, that it works
  until a date; then **a fresh two step code** field (6 digits, `inputMode="numeric"`, `autocomplete="one-time-code"`),
  using the existing `mfa.js` verify; the confirm button waits until the code is filled. Wrong code: the field's error
  in words, "Nothing was asked." Buttons: "Cancel" / "Ask for the export".
- **Rows (one per export, newest first):** line 1 "Asked Dec 6, 2026 at 2:14 PM" (business clock via the existing CRM
  formatter); line 2 the state sentence; right side the one action when there is one ("Open files", `zs-btn sm`).
  State sentences (writer words; truth from the server only):
  Preparing; Ready, mailed (with "until Dec 12"); Ready, email off ("No email was sent"); **Downloaded** ("Downloaded
  Dec 6 at 2:14 PM", and "3 times" when more than once); Expired ("until Dec 12" passed); **Ended because a customer's
  records were erased**; **Started again after a customer's records were erased**; **Files deleted after it ended**;
  **Failed** ("Nothing was sent." + support was told); **Final export, business canceled** as a label before the
  state for the automatic one (owner decision 3). Gone: "Rejected", "Asked, waiting for approval".
  Each state starts with its status word so it can be read at a glance (UX-14): use the CRM `Pill` with the word
  (Preparing info, Ready success, Downloaded success, Expired neutral, Ended neutral, Failed danger, Files deleted
  neutral). CRM keeps its pills (the admin DotText rule doesn't apply to the CRM).
- **Open files:** as #269 today: the list of files (one per table, owner Q6) with "These links work for 5 minutes" and
  the audit line; fix #269's must 1 (the EXPIRED / EXPORT_OPEN words).
- **Pop-ups after events:** "Your export has been mailed." (D-88 exact words, with the masked address and the date it
  works until) once, the first time the card is seen after mailing; and a notice on the **first download** (owner Q7)
  through the CRM's notification bell and toast ("Your export was downloaded on Dec 6 at 2:14 PM."), not a pop-up.
- **Phone (360):** the card is the existing settings card; rows stack (state under the date), "Open files" full width
  under the row text, 44px; the confirm is the CRM bottom sheet with `SheetGrip`, code field full width.

## 2. Public `/export` page (Classic look, `cp-page` / `cp-card`, no admin CSS)
- Before press: brand, "Download your export", the business name, one line on what is in it (Q5), the audit line,
  primary "Download your export" (48px on a phone).
- After press: the file list (one per table, owner Q6), grouped under two small headings "Tables" and "Files" with a
  count each ("Tables, 14"), each link 44px tall on a phone (whole row clickable), "These links work for 5 minutes",
  and a secondary "Get fresh links" (not the same label as the first button).
- Expired / ended / invalid / too many tries / unavailable: the `cp-card` with an icon tile in the state's tone, one
  heading, what happened, **what to do**: "Ask for a new export in Zella Voice: Settings, Security and privacy, Data
  management." (owner-reviewer); no Download button on expired, ended or invalid.
- No sideways scroll at 360; focus moves to the heading when the state changes (`aria-live` stays on the card).

## 3. Admin: Settings > Businesses > Data lifecycle > Whole business export (read-only history)
Remove: the business picker, "Request export", Approve and Reject (owner decision 2).
- `Card` "Whole business exports", caption: businesses ask for and receive their own exports; Zella Voice can't open
  them (no full stop, P9).
- `Filters` row: `Search` (business name) and a `Select` for the state; Clear filters.
- `DataTable` with `cards`, no action cell, no row click (nothing to open):
  Business | Asked by (role word "Owner", never a name or email) | Asked | Ready | Downloads (count, `num`) | Ended |
  State (`DotText`: Preparing info, Ready success, Downloaded success, Expired neutral, Ended neutral, Failed danger,
  Files deleted neutral; "Final export, business canceled" as `.owner-table-secondary` under the business name).
  Times on the business's clock, labeled once in the column header ("Asked (business time)") and per cell as
  "Dec 6, 2026 at 2:14 PM ET" via `formatDateTime` + the zone abbreviation (DB-10, owner decision 2).
- `Pager` ("Showing 1 to 25 of 96").
- States: loading, "Results are unavailable. Try again.", empty "No business has asked for an export yet."
- Zella Voice owners are told of each new export (owner decision 1): through the admin's existing notifications bell,
  no new UI.

## 4. Checks the mock-up must pass before main sees it
`design/rules-check-admin-patterns.md` P1 to P17 for the admin history; the CRM card and confirm against "CRM look" and
"CRM polish" sections plus UX-1 to UX-24 and BRD; the `/export` page against Classic and UX-22. Side by side with the
current #269 screens at 360 and 1280.
