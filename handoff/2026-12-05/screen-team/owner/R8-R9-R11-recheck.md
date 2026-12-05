# Owner recheck: R8, R9 and R11 against the current design rule (DESIGN_SYSTEM.md on main, 773 lines)

Reviewer: owner-reviewer, 5 Dec 2026. Read: `scratchpad/DESIGN_SYSTEM.main.md` (Buttons; Top tabs MA6 with Manage
menu and section links; Shared components with DataTable, Pager and Tables; Badge tones; Admin polish and Admin pages
polish, including DotText and quiet danger buttons; AI and phone; Pop-ups MA3 with ConfirmPopup presets; Rules of
use; CRM look and CRM polish), conduct points 14, 28 and 29.

My briefs said **what** each screen must do, and that stands. Some of my **how** wording ("one primary in the card
header", "two actions per row", "rows become stacked cards", "a check box or typed confirm") was written without the
approved patterns. Where they clash, the design system wins. The changes:

## R8: staff invitations (my brief was sent to the builder by message, 704.md, R8 answer)

| What I asked | Clash | Change |
|---|---|---|
| Card header holds one **primary** "Invite a staff member" | Buttons: primary is one per page header, dialog or save bar; buttons in card headers are `.sm` secondary | "Invite a staff member" is a **secondary `.sm`** button in the Invitations card header. The page header keeps its own single primary (none needed here). |
| Per row "Send again" **and** "Cancel" | Tables: the action cell holds **at most one** `.owner-secondary-button.sm` plus an optional icon-only `more_horiz` overflow; actions never stack | One visible action per row (**Resend invitation**, the UX writer's agreed word), and **Cancel invitation** in the row's `more_horiz` overflow. The owner's invitation row follows the same rule. |
| Row status words ("Saved, not emailed", "Emailed", "Email failed", "Expired", "Canceled") | Admin pages polish: states in a table are plain text with a dot (`DotText`), never a coloured pill | Status column uses `DotText` with those words: grey Saved, not emailed; green Emailed; red Email failed; grey Expired and Canceled. |
| Switch-off notice on the Invitations card | Admin pages polish: an information note is neutral (`--zella-subtle`, grey `info` icon) | Neutral note at the top of the card, two lines at most. |
| "At 360 px rows become stacked cards" | Fine: that is `DataTable` with `cards` | Use `DataTable cards`, `Pager` for 50+ rows. |
| Invite pop-up with role lines and reason | Fine: `ActionConfirm` (ConfirmPopup) with the page's own content in its fieldset | Use `ActionConfirm`; role picker and role lines as the page's content; reason last; the server's authenticator prompt through the preset. |
| Seats line in the pop-up | Fine: `IconRow`/`Facts` inside the pop-up | Use `Facts` for "Seats on the plan: 3 of 5". |

Also seen on the same tab (not R8's to fix, record for the People tab owner): the Members row today shows Deactivate,
Change role and Reset two step as **three** buttons in one action cell. That breaks the Tables rule. One visible
action plus `more_horiz`.

## R9: closed days, read only on the admin page (re-scoped by D-163)

| What I asked | Clash | Change |
|---|---|---|
| A read-only list next to Opening hours on the AI receptionist tab | Fine | `Panel` with `DataTable` (cards on a phone) and `Pager`. No action cell at all (read only). |
| "Full day" or "Special hours" per row | Badge tones / DotText | Plain text, no pill; it is a kind, not a status. |
| "Closed today: Christmas" hint on the business page header | Top tabs: status chips sit in the header band, each on the surface | One status chip in the TopTabs header band, only when true; it folds like the other chips when compact. |
| "The business sets these in its app. Zella Voice can't change them." | Admin pages polish: neutral note | Neutral note under the panel heading. |
| CRM hours page overlap refusal | CRM keeps its own pop-ups and banners (never `Popup`); D-148 functional only | The refusal uses the CRM's existing error banner on the hours form. No new component. |

## R11: change plan (upgrade only from the admin, D-159 to D-161)

| What I asked | Clash | Change |
|---|---|---|
| "Upgrade plan" from the Billing tab | Top tabs: lifecycle actions on a record go in **Manage** (`ManageMenu`), each opening the page's dialog | "Upgrade plan" is a **Manage menu item** ("Upgrade plan: move to a higher plan; the owner pays the difference now") and may also be a `.sm` button on the Billing tab's plan card. Not a new page. |
| Three plan cards, money summary, sticky phone bar (the plan step's PlanCards and PhoneBar) | Pop-ups: wide 940 px side panel only with a live preview column; the setup wizard's plan step is its own approved layout | Use a **`Popup` side panel in the `apex` tint** (plans, money). Plan choice as a radio group of compact rows (higher plans enabled, lower plans shown disabled with the D-160 line), **`BeforeAfter`** for Now (Apex) → After (Nova), **`Receipt`** for the amount ("Today $84.20", the lines, the new monthly price), `FootNote` for "Valid until 2:41 PM". Narrow 480 px; on a phone full screen with the sticky footer. Reuse PlanCards only if the designer shows they fit the panel; don't build a new layout. |
| "Second confirmation: typed confirm or check box" | Pop-ups: confirms are `ConfirmPopup` presets; `GuardConfirm` takes the reason, the typed word and a new authenticator code when the server asks | Use **`GuardConfirm`**: reason (who called and when), the typed word only if the server asks for one, the authenticator code when the server asks. No ad hoc check box. |
| Waiting for the owner to pay, paid, failed, expired | Pop-ups: `Timeline` (done midnight, now coral, failure red), `Done` check, red alert for failed | While waiting, the panel shows a short **`Timeline`**: Started by you → Waiting for the owner to pay (now, coral) → Plan changes. Paid: `Done`. Failed or expired: the red alert with "The plan didn't change." and **Start again** as the one primary. |
| The business owner's confirm screen in the CRM | Pop-ups: the CRM never uses `Popup`; CRM redesign comes later (D-148); the CRM has an approved pay page (`BillingPayRoute`, GlassCheckout) | The owner's confirm is the **existing CRM pay page** for the prorated upgrade invoice (same receipt, "I agree" box, card handling, states), opened from the in-app notice. No new CRM layout; only the upgrade's lines and words. |
| Billing tab status while a change waits | Top tabs: a tab hint is a small chip beside the name | Billing tab hint "Upgrade waiting" (warning) while one is pending. |

## Nothing else changes

All MUST items in R9.md and R11.md stand as written; only the components above change. The UX writer's words fit
these components; the labels in the tables above are theirs.
