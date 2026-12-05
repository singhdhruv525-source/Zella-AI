# R8 design v2: staff invitations on the admin business page (People tab)

Replaces `design/R8.md`. Built on the CURRENT `docs/DESIGN_SYSTEM.md` (origin/main, 773 lines) and conduct 14, 28.
Every part is an existing component from the app; nothing hand-written. Words: `ux/R8-words.md` (UX writer); strings
below in quotes are placeholders unless they are already final there. Checked against
`design/rules-check-admin-patterns.md` (P1 to P17) before main sees it.

## 0. How the mock-up is built (conduct 28)
- Render the REAL admin app page: `/businesses/<id>` with the People tab open, inside `OwnerApp` (sidebar, top bar,
  phone bottom bar), the default Zella Voice look, the app's `main.jsx` stylesheets. Data from a stand-in (fake reads)
  wired into the page's existing data hooks, not a separate HTML file. States are chosen by URL parameters or the
  stand-in's scenario (`?scenario=emails-off`, `...=empty`, `...=error`, `...=loading`), never by a controls bar on
  the page.
- New UI is written as the real React components the builder will ship (in a branch), so the mock-up IS the build's
  first draft. Shots: the real page at 360, 768, 1280, deviceScaleFactor 2.

## 1. Page shell (P4, P13, P16) - unchanged, from the app
- `TopTabs` header band of the business (tint biz): back link "Businesses", the 52px business mark, eyebrow (industry),
  name, status chips, Edit setup / Refresh / Manage. Sticky, compacts past 48px.
- `PillTabs` in their groups: Run it (Overview, Calls, Automations) | Set up (AI receptionist, Phone & integrations,
  People, Configuration) | Money and support (Billing, Support). People selected (primary-soft + hairline). If open
  invitations exist with a problem (Email failed), the People tab carries a hint chip "1 failed" (warning), part of
  the tab's name (P4).
- The existing "Show contact details" action and masked emails stay (BIZ-22): emails show masked (`o•••@example.com`)
  until revealed with a reason.

## 2. Members card - unchanged (R5 limits line and R7 Change role come from those PRs)
Shown first, as today. Not redesigned here.

## 3. Invitations card
`Card` (business/shared.jsx; owner-panel, radius 16, heading 20x24) titled "Invitations", caption without a full stop.
- **Card header action:** one `.owner-secondary-button.sm` with `add` icon: "Invite a staff member" (P3: card headers
  use small secondary buttons; the page's one primary stays in the band). Hidden without `businesses.manage` or when
  the business is canceled.
- **Emails-off note:** the neutral info note (A8: `--zella-subtle`, hairline, 18px grey `info` icon, text colour),
  inside the card above the list, only while invitation emails are off. Two lines at most.
- **Filter row:** the shared `Filters` row with one `Toggle` chip "Show closed" (`aria-pressed`), a count in the chip
  when there are closed ones ("Show closed, 3"). No sentence beside it.
- **List:** `DataTable` with `cards`, `rowKey` = invitation id, `onRow` opens the invitation's side panel (section 4);
  rows are `.ao-clickable`; the open row is marked (primary-soft + 3px inset bar).
  Columns (header, cell, class):
  1. "Person": name on line 1 (or the email when no name); line 2 `.owner-table-secondary` masked email;
     `.owner-cell-truncate` with the full value in `title`.
  2. "Role": the word (Admin, Manager, Staff, Viewer, Owner).
  3. "Status": `DotText` (A9): Emailed (success dot), Saved, not emailed (neutral), Email failed (danger), Expired
     (warning), Canceled (neutral), Accepted (success). Plain text + dot, never a coloured pill.
  4. "Invited by": "Zella Voice admin" or the member's name; role on `.owner-table-secondary`.
  5. "Sent": `formatDateTime` ("Dec 4, 2026 at 2:41 PM"); "Never" as `EmptyValue` for a held one (writer, section J).
  6. "Expires": `formatDate`.
  7. actions, `col-actions`: at most ONE `.owner-secondary-button.sm` "Send again" (when the server allows it now)
     plus the icon-only `more_horiz` overflow button (`aria-label="More for <person>"`) whose menu holds "Cancel
     invitation" (danger label) and "View details" (opens the side panel). No bare links (P7). When Send again isn't
     possible (emails off, the wait), only the overflow button is in the cell; the reason is in the side panel.
- **Pager:** the shared `Pager` under the table ("Showing 1 to 25 of 31") when more than 25.
- **Phone (under 600px):** `DataTable cards`: Person as the card title, Status `DotText` under it, labelled facts,
  the one Resend `.sm` button in the card's top right (`td.col-actions` grid column 2, row 1, as the shared rule draws
  it). 44px on phones.
- **States (inside the card, shared parts):** loading = the table's loading line or skeleton rows; read failed =
  "Results are unavailable. Try again." (the `DataTable` error) plus the card's Try again; empty = `op-empty` with the
  writer's teaching line; never "No invitations yet" on a failure.

## 4. Invitation side panel (the record) - `Popup` narrow 480, tint biz, icon `mail`
Opens from a row (P11, the AI and phone "list and panel" pattern). Full screen on a phone with the drag strip.
- Header band: eyebrow = business name; title = the person's name or email; status chip line = the `DotText` word.
- Body: `Facts` (draws as `IconRow`s): Email (masked), Role, Invited by, Sent, Expires, Last email attempt (when
  failed: the plain reason in words, never provider text).
- Reason lines where an action is not possible: "Invitation emails are off..." or "You can resend at 2:47 PM." as the
  footer's status line (`FootNote`).
- Footer: left `CloseButton` "Close"; right the one primary "Send again" (disabled with its FootNote reason when
  not possible). "Cancel invitation" is a quiet red-text button (A12, 36px, `--zella-border-strong`) in the body under
  the facts, opening the cancel confirm.

## 5. Pop-ups
- **Invite** - `ActionConfirm` (ConfirmPopup preset, the business page's actions; owner-reviewer recheck), tint biz,
  icon `person_add`, eyebrow business name, title "Invite a staff member". Its own content (in the fieldset that is
  disabled while saving):
  1. `What` box only when emails are off (one icon row: saved, not emailed).
  2. Email (`EmailField`, the shared trimmed input), Name (optional).
  3. Role: a radiogroup of rows, 44px+, each with the role's one line. Default Staff. Never Owner.
  4. Seats from R5's limits read as `Facts` (draws as an `IconRow`: "Seats on the plan: 3 of 5"); left out when the
     read isn't there.
  5. Reason last: the pop-up system's reason field (chat icon, "Kept in the audit log."); the server's authenticator
     prompt through the preset when asked.
  Footer: left `CloseButton` "Cancel" (writing guide: Cancel closes a dialog); right primary "Send invitation" or,
  emails off, "Save invitation"; status line between ("Add an email address to continue" while incomplete). Saving:
  `Saving` spinner and verb. Refused: the red alert, "...Nothing was saved.", values kept. Done: closes; the page notice
  says the answer (one of the four outcomes); the row comes from the reload.
- **Resend (when confirm is needed)** - `ActionConfirm` dialog 460: `What` (who gets it, where), reason; footer
  "Go back" / "Send again".
- **Cancel invitation** - `ActionConfirm` dialog 460, tint danger: `What` (the link stops working; the seat is freed),
  reason; footer "Back" (safe, focused first; never a second "Cancel" next to "Cancel invitation") / red "Cancel invitation".
- Phone: dialogs rise as bottom sheets, panels open full screen, both with the 44x5 drag strip; footers stay side by
  side (dismiss left, primary right).

## 6. What changed from v1 (the 19 differences)
1 to 4 shell, band, PillTabs, contact reveal: from the real page (sections 1, 2). 5 to 10 pop-ups: shared `Popup` /
`ActionConfirm` with band, icon tile, eyebrow, Close, drag strip, side-by-side footer, reason with chat icon, `What`
(section 5). 11 to 13 one `.sm` action per row, Cancel moved to the side panel as a quiet red button, `.sm` sizes
(sections 3, 4). 14 `DotText`. 15 card header `.sm` secondary, not primary. 16 `formatDateTime`. 17
`.owner-cell-truncate`. 18 `Filters` + `Toggle` chip. 19 `DataTable cards` (action top right). 21 no 700 weight (the
band's title is the TopTabs title). 22 `info` icon.

## 7. Noted, not R8's to fix (owner-reviewer recheck)
The Members row shows Deactivate, Change role and Reset two step as three buttons in one action cell, which breaks the
Tables rule (one visible action + `more_horiz`). Goes to the People tab's owner (R7 / #697).

## 8. Open for main / owner-reviewer
- Words: `ux/R8-words.md` section J (writing guide: "Send again", "Cancel" closes a dialog, "Never" for a Sent time
  that doesn't exist, full dates).
- Send again on the row vs only in the side panel: the rule allows one `.sm` button; kept on the row because it is the
  everyday action. Owner-reviewer to confirm.
- The People tab hint chip for a failed invitation ("1 failed"): new hint on an existing tab; owner-reviewer to confirm.
