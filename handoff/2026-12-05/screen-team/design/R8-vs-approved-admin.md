# R8 mock-up vs the approved, built admin look (read only comparison)

Compared: `mockups/R8/R8-staff-invitations-mockup.html` (measured in Chromium at 1280; computed styles) against
(1) the real admin business page built on the branch with the app's CSS (`r169/shots/r7-people-*`, `r7-role-dialog-*`,
real ActionConfirm on the shared pop-up system), (2) `docs/DESIGN_SYSTEM.md` on origin/main (773 lines: "Top tabs"
MA6, "Pop-ups" MA3, "AI and phone" MA1, "Shared components", "Tables", "Admin polish", "Admin pages polish"), and the
approved mock-up shots in the scratchpad (`aiphone-mock-shots/`, `sidepanel-shots/`).
Side by side (left: real, right: mock-up), in `scratchpad/screen-team/design/shots/R8-vs-real/`:
`page-1280.png`, `page-360.png`, `popup-1280.png`, `popup-360.png`.

**Why my rules check passed anyway:** I checked the mock-up against the rulebook's generic UX/BRD rules and the short
version of DESIGN_SYSTEM.md in the stale main checkout (45 lines, Classic only). I did not check it against the
owner-approved admin patterns (MA3 pop-ups, MA6 top tabs, the admin table and polish rules) in the current 773-line
DESIGN_SYSTEM.md on origin/main, and the R8 design I wrote put some of these deviations in (primary button in the card
header, underlined danger link, coloured status pills). That is my miss.

## Differences

### A. Page shell (MA6 top tabs, admin shell)
1. **No admin shell.** Real: sidebar (desktop), top bar, phone bottom nav. Mock-up: a bare page with a dark
   "Mock-up controls" bar on top.
2. **No top tabs header band.** Real (`TopTabs`): tinted header band with back link (44px), 52px business mark,
   eyebrow (industry), the business name, status chips ("Marked live, checks not shown", "Workspace active", "AI
   receptionist off"), and Edit setup / Refresh / Manage on the right; sticky, compacts past 48px. Mock-up: a white card
   with the name, one line of text, and a typed breadcrumb "Businesses > Harbor Hair Studio" (typed ">" instead of an icon).
3. **Tabs are not the approved PillTabs.** Real: one `tablist` of pills in groups (Run it, Set up, Money and support)
   with thin lines between groups, group names shown at 1280; selected pill is the soft tint with a hairline. Mock-up:
   one ungrouped row of buttons, different order (Overview, Billing, Support, Configuration, People, Phone, Receptionist
   vs real Overview, Calls, Automations | AI receptionist, Phone & integrations, People, Configuration | Billing,
   Support), and `aria-current` instead of the `tablist` roles.
4. **Missing page elements.** Real People tab has the "Show contact details" action (masked emails, reveal with a
   reason, BIZ-22); the mock-up shows full emails and no reveal.

### B. Pop-ups (MA3, the one pop-up system)
5. **Not the `Popup` component.** Mock-up uses the old `owner-modal` (520px wide). Real: `Popup`/`ActionConfirm`
   with a header band (tint gradient), a 46 to 52px icon tile, eyebrow, 20 to 23px title, and a 44px round Close button;
   dialog 460 or 560px; side panel 480px for one-step forms. The mock-up has no header band, no icon tile, no eyebrow,
   no Close button.
6. **Wrong size class.** An invite with four fields is a one-step form: MA3 says a 480px side panel (full screen on a
   phone), or a 460/560 dialog; the mock-up is a 520px centred modal.
7. **Footer order.** MA3: Back or Cancel on the left, one primary on the right, side by side, also on a phone (real
   360 shot: "Go back" left, "Change role" right). Mock-up at 360: primary full width on top, "Go back" full width
   under it, partly off the first screen.
8. **No drag strip on the phone sheet.** MA3: a 44 by 5px drag strip, drag down closes. Real 360 has it; mock-up has none.
9. **Reason field.** MA3: a field with a chat icon and "Kept in the audit log." Real has the icon; mock-up's reason has
   no icon and a placeholder sentence.
10. **"What happens" part missing.** MA3 confirms lead with `What` (icon rows) or an info box; the real role dialog
    has the info box with the icon tile; the mock-up puts the emails-off fact as a plain paragraph under the title.

### C. Tables and actions (DESIGN_SYSTEM "Tables", Admin pages polish)
11. **Two actions per row.** Rule: the action cell holds at most one `.owner-secondary-button.sm` plus an optional
    `more_horiz` overflow; "no underlined bare links, actions never stack". Mock-up: every row has "Resend invitation"
    plus an underlined red "Cancel invitation" link (measured: `link-danger`, underline). Approved: one small button
    (Resend) and Cancel in the overflow menu, or the row opens a side panel with both.
12. **Danger on a row.** Rule A12: a row danger action is a quiet button with red text (36px, border
    `--zella-border-strong`); only the dialog's confirm is full red. Mock-up: underlined text link.
13. **Button size in tables and card headers.** Rule: `.sm` (32px) for buttons inside tables and card headers on
    desktop (44px on phones). Mock-up: 44px full-size pill buttons in every row and in the card header at 1280.
14. **Status as coloured pills.** Rule A9/A33/A51: "States in a table are plain text with the same dot (`DotText`):
    green connected or accepted, grey not yet, red failed, never a coloured pill." Mock-up: coloured pills
    ("Emailed" blue, "Saved, not emailed" grey, "Email failed" red). (The real Members table also uses pills; that is an
    existing deviation, but the mock-up should follow the rule.)
15. **Card header primary.** Rule: one primary per page header (`PageHeader`), cards use small secondary buttons.
    Mock-up: a full-size midnight primary "Invite a staff member" in the card header (from my R8 design).
16. **Dates.** Shared formatter `formatDateTime` gives "Dec 4, 2026 at 2:41 PM". Mock-up: "Dec 4, 2:41 PM" (no year,
    no "at").
17. **Long emails.** Rule: `.owner-cell-truncate` (220px, ellipsis, full value in a `title`); the mock-up wraps.
18. **Filter control.** Rule: yes/no filters are toggle chips (`aria-pressed`) in the Filters row. Mock-up: "Show
    closed (3)" as a 44px secondary pill button beside a sentence.
19. **Phone cards.** Rule (`DataTable cards`): under 600px the action cell sits top right (grid column 2, row 1).
    Mock-up: actions full width under the facts (my R8 design) and the card layout kept up to 900px.

### D. Type and notes
20. **Card title weight/size**: matches (16px, 600). OK.
21. **The business name** is an `h1` at 18px weight 700 in Inter Tight in the mock-up. Rule: no admin text is 700;
    the page title in the band is the TopTabs title (Inter Tight, 500 per Admin polish "Weight").
22. **Info note**: matches A8 (grey surface, hairline, 18px grey icon). But the icon is `mail`, not the `info` icon the
    rule names. Minor.

## What it means
The mock-up uses the right tokens and theme but hand-built layout and the old modal, so it looks like a different
product next to the real admin page. Rebuilding it from the real components (TopTabs shell, `Popup`/`ActionConfirm`,
`DataTable` with `cards`, `DotText`, `.sm` buttons, overflow menu) would remove items 1 to 19. I'll rewrite the R8 design
(and the R9 and R11 designs) against these patterns once main says how the owner wants mock-ups built, and add an
"approved admin patterns" section to my rules check so this can't pass again.
