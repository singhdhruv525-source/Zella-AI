# CRM phone pages: state at pause (9 Dec 2026)

Paused at the coordinator's request while the owner's direction is gathered. Nothing more will be built until it arrives.

## Branch

- Branch `claude/crm-phone`, from `origin/claude/crm-redesign-design`, pushed. No PR opened.
- Head: `25b94aebf531d981e59a3bd0929a49bca5e1481b`
- Worktree: /tmp/claude-0/-home-user-zella-ai/58823c8d-9af3-5361-a674-6d6aa3bb79c6/scratchpad/crm-phone
  (web/node_modules is a symlink; web/.env.local points at the fake preview project. Neither is committed.)
- Vite dev server running on port 5185 from that worktree.

## Done

1. `54101fd91`: plan `docs/superpowers/plans/2026-12-09-crm-phone.md`; pure helpers `web/src/crm/phonePages.js`
   (`weekStrip`, `shiftDay`, `kpiRow`, `filterPills`); tests `web/tests/crmPhonePages.test.mjs`, 8 of 8 passing,
   written red first. The whole suite has not been run yet.
2. `25b94aebf` (work in progress): `BusinessToday.jsx` changes:
   - `Kpi` and `SpamKpi` take a `phone` prop: no icon, and a figure that didn't load shows the small
     `.ba-kpi-missing` "Didn't load" note (with Try again on `Kpi`) in place of a big "Not available".
   - Imports added for the next steps (`BottomSheet`, `StatusBadge`, `kpiRow`, `weekStrip`). They are not used yet.
   - Nothing passes `phone` yet, so the page renders exactly as before on every screen size.

## Not started

- Today: the week strip, the number card row as one row that scrolls inside itself, the bookings as an agenda with a
  bottom sheet, and the check of the room under the floating button. No CSS written yet (`phone-pages.css` was planned).
- Inbox rows; Customers and Leads filter pills and cards.
- Docs (DESIGN_SYSTEM "Phone pages" subsection, PRODUCT, MEMORY), the four-industry JPG sheets, and the desktop
  before and after comparison.

## Evidence on disk (scratch only, never in the app)

- Before screenshots of the current app (dental, hvac, restaurant, beauty-salon x today, inbox, customers, leads; 390
  and 1280): /tmp/claude-0/-home-user-zella-ai/58823c8d-9af3-5361-a674-6d6aa3bb79c6/scratchpad/gen/phone/before/
- Playwright harness with invented sample data; every Supabase request is answered locally:
  /tmp/claude-0/-home-user-zella-ai/58823c8d-9af3-5361-a674-6d6aa3bb79c6/scratchpad/shots/shoot.cjs and fake.cjs
  (run with `NODE_PATH=/opt/node22/lib/node_modules node shoot.cjs <outdir> [widths] [industries] [pages]`).
- Saved UXKIN reference images:
  /tmp/claude-0/-home-user-zella-ai/58823c8d-9af3-5361-a674-6d6aa3bb79c6/scratchpad/gen/phone/refs/

What the before screenshots show at 390 (dental Today): the date field fills the width; the number cards are two per
row with labels wrapping, and Spam reads "Not available" in large type; the bookings table folds into a tall column
with stacked icon buttons; the floating "New appointment" bar and the live strip sit over the content.

## UXKIN references studied (patterns only: no branding, icons or copy)

| Reference | What it taught |
| --- | --- |
| Structured, day agenda: https://uxkin.com/apps/a_k93aWzLVN-4e?platform=ios&screen=s_AhtVauOuo87R | A month line over a Sun to Sat strip, with the chosen day as a filled mark. Under it, the day as a time column on the left and one item per row, plus one round add button at the bottom right. |
| Structured, completing a task from the inbox: https://uxkin.com/apps/a_k93aWzLVN-4e?platform=ios&journey=j_UDK5jRD-ZkkK | Rows show an icon, a short meta line and a title. A tap opens a bottom card with the item's header, three large tiles (Complete, Delete, More) and one wide action under them. Done items move to a "Completed" list. |
| Apple Stocks, dashboard: https://uxkin.com/apps/a_xxmFiL4n1fTl?platform=ios&screen=s_ZY9d3KLNvm0N | A compact row of figures across the top: name, figure and change, each on one line. The third item is cut at the edge to show that the row scrolls sideways. |
| Fresha, browse and discover: https://uxkin.com/apps/a_Hw7pZhJNGo4x?platform=ios&journey=j_ojl80-XODdRl | One row of pills (a filter icon, then Sort, Price and Type, each with a chevron), a count line ("111 venues nearby"), then cards with a title, one key fact and a status badge. A quiet four-icon tab bar with the selected icon filled. |
| Superlist, manage messages (found in this pass): https://uxkin.com/apps/a_mZEEI7eTUwbE?platform=ios&journey=j_QF2Us-1C55HP | An inbox as rows: avatar, then the title with the time at the right, then one preview line cut with an ellipsis, plus an unread dot at the left edge. The conversation opens with a compact header holding back, a Complete pill and more. |

Searched without a better result: "customer list CRM contacts" (mostly website design systems), "business appointments
schedule" (travel booking flows), "contacts list filter chips" (Search and filter flows in Crouton, Superlist and
Spoil me; not opened). Not yet studied: a customer profile reference.
