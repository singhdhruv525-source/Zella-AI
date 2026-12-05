# R8 v2 mock-up check (real admin app, http://localhost:5181, worktree screen-team/wt-mock from main 812766f6)

Checked against the full current DESIGN_SYSTEM.md (origin/main, 773 lines; `design/rules-check-admin-patterns.md` P1 to
P17), UX-1 to UX-24, BRD-1 to BRD-5, conduct 14 and 28. Chromium at 360, 768, 1280; scenarios emails-off, emails-on,
empty, error, paused, canceled, readonly; keyboard; contrast at 1x; axe (serious and critical). Script
`scratchpad/sr/tools/r8v2check.cjs`, log `scratchpad/sr/r8v2.log`. Side by side with the real built People tab:
`scratchpad/screen-team/design/shots/R8v2-vs-real/{page,popup}-{1280,360}.png`.

Verdict: **5 must, 3 should.** The page now matches the approved admin look side by side (shell, band, grouped
PillTabs, cards, Members table, contact reveal): the 19 differences of v1 are gone.

## Passes (measured)
- No sideways scroll in any scenario at 360, 768, 1280. 0 texts under 4.5:1. 0 page errors.
- Phone (360): 0 controls under 44px. Desktop/tablet: table and card-header buttons are `.sm` 32px, as the design
  system's Buttons table says.
- Shell and band identical to the real page (side by side); People tab selected as primary-soft with hairline.
- DataTable with phone cards: Person title, DotText statuses, labelled facts, Send again `.sm` + `more_horiz` at top
  right; dates "Dec 4, 2026 at 5:32 AM CT"; masked emails; neutral info note with `info` icon.
- Invite: ActionConfirm (band, icon tile, eyebrow, 44px Close, drag strip on the phone sheet), footer Cancel left and
  primary right side by side with the status line "Add a reason to continue."; focus trapped; Escape closes and returns
  focus to "Invite a staff member".
- Cancel confirm: danger tint, "Back" safe button focused first, red primary disabled until a reason.

## Must fix
1. **Enter on a row also cancels.** Focusing a row and pressing Enter opens the side panel, focus lands on the panel's
   "Cancel invitation" (the first button in the body), and the same key press opens the Cancel confirm on top
   (`shots/R8v2/panel-1280.png`). UX-6, UX-17, MA3 ("focus moves to data-autofocus, else the safe button"). Fix: give the
   panel `data-autofocus` on Close (or the title), never a destructive button; and stop the row's Enter from reaching
   the panel (`preventDefault` on the row key handler, or open on the key's default only once).
2. **The overflow menu's Escape returns focus to the row, not to its `more_horiz` button.** DESIGN_SYSTEM Manage menu:
   "Escape closes it and returns focus" to the menu button. UX-17. Fix in the `trigger` variant of ManageMenu.
3. **axe serious `label-content-name-mismatch` on the People tab with its hint chip** ("People Invitation failed"):
   the tab's accessible name doesn't contain its visible text in order (WCAG 2.5.3). The hint was added by R8, so it is
   R8's to fix: build the name from the visible text ("People, Invitation failed") in the shared PillTabs hint code.
4. **Role choices look like check boxes** (square tick, `zp-ck`) but act as radios (`role="radiogroup"`). A square box
   says "pick several". Use a round radio mark for a one-of choice (UX-15, UX-18), still 44px rows with the role line.
5. **360: the Invitations card header squeezes its caption** to three words a line beside "Invite a staff member"
   (`R8v2/shots/invitations-on-360.png`). Under 600px the card heading must wrap the action under the title and
   caption, as R5 did for `.ao-panel` (`OwnerPages.css`); apply the same rule to the shared `Card` heading
   (`.op-card > .owner-panel-heading`), tokens only.

## Should fix
1. **360: "Filters" button and the "Show closed, 3" chip both show** for a single filter. The Filters row folds behind
   "Filters (n)" only when there are several; with one chip, show the chip alone.
2. **Panel's "Cancel invitation" as `zp-btn quiet`** (your question 4): keep it; no new variant (ARC-7). It reads as a
   quiet red-text action in the body, which is what A12 wants for a card action; the dialog's confirm stays full red.
3. Existing shared components, not R8's: the TopTabs band title and selected tab, and the Popup title and role labels,
   compute to weight 700, while Admin pages polish A6 says no admin text is 700. And the Members row's three buttons
   (Deactivate, Change role, Reset two step). Both to main / the People tab's owner.

## Your questions
1 card header squeeze: must 5. 2 Filters + chip: should 1. 3 square tick: must 4. 4 quiet Cancel: keep (should 2).

## Round 2 (same script, log `scratchpad/sr/r8v2b.log`)
- Must 1 PASS: Enter on a row opens only the panel, focus on Close; Escape returns to the row.
- Must 2 PASS: Escape on the overflow menu returns focus to its `more_horiz` button.
- Must 4 PASS: round radio marks in option rows (`zp-opt`), as LocationsTab.
- Must 5 PASS: at 360 the Invitations heading wraps, action under the title.
- Should 1 PASS: one filter shows as the chip alone.
- No sideways scroll, 0 contrast fails, 0 phone targets under 44px, 0 page errors, every scenario and width.
- **Must 3 still FAILS:** axe serious `label-content-name-mismatch` on `#bd-tab-people` at 360, 768 and 1280. The text
  content is now "People, Invitation failed", but axe compares the aria-label with the VISIBLE text, which skips the
  visually hidden ", " and reads "PeopleInvitation failed". Fix: drop the tab's `aria-label` when it has a hint, so the
  name comes from its content ("People" + hidden ", " + "Invitation failed"); axe's rule only applies to aria-label.
- Not R8 (existing on main, to main): the sidebar's "Platform status" button has the same axe finding at 1280
  (`aria-label="Platform status: view system health"` vs visible "Platform status View system health").
Verdict round 2: **1 must (3).**

## Round 3, FINAL (log `scratchpad/sr/r8v2c.log`): 0 R8 fails
- Must 3 PASS: the People tab has no aria-label when it carries a hint; its name is its content "People Invitation
  failed"; axe: 0 findings at 360 and 768 in every scenario; at 1280 the only finding is the sidebar's existing
  "Platform status" button (on main, not R8; with main's shared fixes).
- All earlier passes hold: no sideways scroll, 0 contrast fails, 0 phone targets under 44px, focus trapped and
  returned (Invite -> Invite button; row panel opens on Close and returns to the row; menu Escape returns to
  `more_horiz`), 0 page errors, at 360, 768 and 1280.
- Not R8 (shared, with main): weight 700 on the TopTabs band title and selected tab (A6), the sidebar status button's
  axe finding. Desktop `.sm` buttons at 32px follow the design system's Buttons table.

## Final table against the full current DESIGN_SYSTEM.md (P1 to P17, rules-check-admin-patterns.md)
| # | Pattern | Result |
|---|---|---|
| P1 | Zella Voice look (paper, white cards, midnight primary, coral only selected/live, pill buttons) | PASS |
| P2 | Admin corner steps, inputs 10, shadow on panels only | PASS |
| P3 | Buttons: card header `.sm` secondary, one primary per pop-up, `.sm` in rows, danger only after confirm | PASS |
| P4 | TopTabs band and grouped PillTabs; hint chip part of the name | PASS (real component; hint fixed) |
| P5 | Manage menu pattern (row overflow: Enter opens on first item, Escape returns focus) | PASS |
| P6 | Shared components: Card, Filters + Toggle, DataTable cards, DotText, EmptyValue, formatDateTime | PASS |
| P7 | Tables: one `.sm` + `more_horiz`, no bare links, `col-actions`, truncation, clickable row, open row marked | PASS |
| P8 | Badge/dot tones per word | PASS |
| P9 | Admin polish: sentence case, weights 500/600 in R8's own parts, Material Symbols, no full stop on captions | PASS (band 700 is shared, with main) |
| P10 | Admin pages polish: A8 neutral note, A9 DotText, A12 quiet danger, nothing under 12px | PASS |
| P11 | Pop-ups MA3: ActionConfirm / Popup narrow, band, icon tile, eyebrow, Close, drag strip, footer left/right, status line, focus, Escape | PASS |
| P12 | Rules of use: coral only selected/live, words with colour, no setting keys on screen | PASS |
| P13 | Phone navigation: admin top bar, bottom bar, side panel, sheets | PASS (real shell) |
| P14 | AI and phone / Locations parts | n/a |
| P15 | Writing guide ("Send again", "Cancel", full dates, "Never") | PASS (UX writer's section J) |
| P16 | Real shell, no controls bar | PASS |
| P17 | Side by side with the real built People tab at 360 and 1280 | PASS (`shots/R8v2-vs-real/`) |
Plus UX-1 to UX-24 and BRD-1 to BRD-5: PASS (as rounds 1 to 3 measured).
