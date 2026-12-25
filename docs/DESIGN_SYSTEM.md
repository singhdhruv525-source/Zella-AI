# Zella Voice design system

How the admin dashboard and the CRM look and are built. Rewritten from scratch on 13 Dec 2026 (owner: "rewrite the
design rule completely", moodboard approved, D-283). Everything before this date is retired; it stays in git history
(this file at `c02dc8b43`).

**Authority.** `ZELLA_VOICE_RULES.md` still binds: where this file and the rulebook disagree, the rulebook wins (for
example `UX-16` to `UX-19` on contrast and touch size). Words (writing, notifications, emails) live in
`docs/WRITING.md`.

**Source.** Layouts, shapes and parts come from the owner's shadcn UI Kit (shadcnuikit.com), through its MCP server.
Colours come from the Zella Voice palette. The approved moodboard is `docs/superpowers/specs/moodboard-kit-zella.html`.

## 1. Palette

One palette for the whole product: the admin dashboard, the CRM, sign-in and every customer link page (owner, 13 Dec
2026). Industries share it (section 7). Tokens live once, on `:root` in `web/src/styles/tokens.css` (`ARC-7`, `UX-13`);
nothing re-points them, except the CRM themes a person picks in Customize (section 12), which live in the same file. shadcn and Tailwind read them through `web/src/styles/shadcn-bridge.css`. The emails are their
own templates and keep their own colours. Never write a colour anywhere else.

| Role | Token | Value | Use |
| --- | --- | --- | --- |
| Paper | `--zella-bg` | `#FFFFFF` | The page behind cards: white, as the cards are (D-386); a card is set apart by its line and shadow |
| White | `--zella-card`, `--zella-sidebar` | `#FFFFFF` | Cards, sidebar, dialogs |
| Mist | `--zella-subtle`, `--zella-alt` | `#F1F2F4`, `#F7F8F9` | Quiet fills, table heads, icon squares |
| Midnight | `--zella-primary`, `--zella-text` | `#0B0F1A` | The main action, text, the leading chart series |
| Coral | `--zella-live`, `--zella-nav-marker` | `#FF4F2E` | What is selected or live: the side mark, the live light, "now" in a chart. Never text |
| Coral tint | `--zella-nav-active`, `--zella-primary-soft` | `#FFE9E3` | The selected item's fill |
| Slate | `--zella-text-secondary`, `--zella-text-faint` | `#5B6474`, `#626B7B` | Secondary text (4.5:1 or more on every surface) |
| Hairline | `--zella-border` | `#D9DCE1` | Card edges and dividers |
| Control line | `--zella-border-strong`, `--input` | `#7C8597` | Edges that mark a control: fields, search (3:1) |
| Success, info, warning, danger | `--zella-success` ... | `#0B7A5E`, `#3150E0`, `#A15F00`, `#B8263F` | Status only, always with a word, on their own tints |

## 2. Type

Geist everywhere (`--zella-font`, `--zella-display`). Sizes come from `--zella-text-*`; nothing below 12px.

| Role | Size and weight |
| --- | --- |
| Page title | 24px, semibold, tracking -0.025em |
| Card title | 16px, semibold |
| Key figure | 26 to 32px, semibold, tabular figures |
| Body and table text | 14px |
| Secondary and labels | 13px, slate |
| Badges and captions | 12px |

## 3. Shape and depth

- Corners: 10px for buttons, fields and menus (`--zella-radius-control`, `-sm`, `-md`); 14px for cards and dialogs
  (`--zella-radius-lg`, `-card`, `-panel`).
- **CRM pages: a section is a card** (owner, 24 Dec 2026: "Boxes like Siva"), as on the receptionist's page, with its heading, content and a line between rows. The Staff page
  has no cards, as the owner approved it (D-383). Never a card inside a card, and no box around the tabs on top.
- **Figures and charts on a CRM page** (Billing, D-379, from the UI Kit's Finance Dashboard; `web/src/billing/crm/parts.jsx`): a figure card (a tinted icon, the label, one
  large number, one line under it); a bar in parts with its rows; bars by day or month with the last one in the full color; a ring with its rows. One meaning for each color on the
  page (minutes `--zella-info`, texts `--zella-warning`, emails `--zella-success`, the brand's coral for what is selected or bought extra, `--zella-danger` for overdue). Every chart has
  its figures beside it as text and a spoken summary; nothing is said by color alone. A status is a pill with a colored dot and the word.
- **Brand logos** (D-387; owner, 25 Dec 2026: "with their official logo"). The logo of a service a business connects is shown only on Settings, Integrations, through one component
  (`web/src/settings/crm/BrandLogo.jsx`): the service's own mark, unchanged (never recolored, cropped, stretched or combined), 24px on a 40px white tile with a hairline edge
  (`tw:bg-[var(--zella-paper)]`; 48px in the side panel). The files are copied into `web/src/assets/brands/` (its `README.md` names each source and license), so nothing loads from
  another site. Zella Voice's own features (website form, website chat, your own domain, import, export) keep the app's icons on their tint. The status is a dot on the tile (green
  connected, amber action required) and is always said in words too. Before launch each company's own brand rules are checked.
- **A small connection card** (D-387; owner: "make smaller cards"): one row in a card, three across on a wide screen: the tile, the name with one line under it, one button
  (quiet for Manage and Open, outlined for Connect and Request, filled for Reconnect), or the pill "Not available yet" on a gray card.
- Cards are flat: white, a hairline edge, `--zella-shadow-md` (a 1px soft shadow). Only floating layers (menus,
  dialogs, sheets) use `--zella-shadow-pop`.
- Floating surfaces are never see-through (`--zella-surface-solid`).

## 4. The app frame

From the kit's dashboard shell (`components/zv/AppShell.jsx` on the shadcn sidebar):

- **Sidebar**, 256px from 1024px wide, a sheet below that. Top: the Zella Voice logo and the workspace card. Middle: the
  menu, in groups, each item an icon and a word; a section with sub pages opens them in place. Bottom: platform status
  (admin). Groups sit 8px apart with 20px labels, rows are 44px, and a count sits in the middle of its row, 8px from the
  edge. The selected item is the coral tint with a coral side mark.
- **CRM header** (owner approved 22 Dec 2026): the menu button, the business switcher; on the right notifications,
  light and dark (when ready), Customize and the account menu. Search (Cmd+K) is at the top of the sidebar.
- **Admin top bar**: breadcrumb on the left; business search (Cmd+K), alerts and the profile menu on the right.
- **Content**: 24px padding on phones, 32 to 40px from 1024px; the page uses the full width (the CRM: a
  1240px centered column, or the full width, as each person picks).
- The menu is data (`navigation/adminSections.js` for the admin, `navigation/navConfig.js` and each industry's
  configuration for the CRM). No screen has a branch for one industry (`BIZ-10`).

## 5. Page patterns

| Pattern | Kit source | Shape |
| --- | --- | --- |
| Admin home | Website Analytics | Title, date range and one primary action; a row of 5 number cards with their change (Live businesses, Setups in progress, Calls in the last 30 days, AI receptionists live, Open support tickets); a wide chart card beside a ring card; lists below |
| CRM home | CRM Dashboard | Title, date range; a performance strip; tasks, pipeline and sources cards; the leads table |
| List page | Users list, Orders | Status tabs with counts, search and filters, a paged table, row actions |
| Detail page | User profile, Project detail | A header card with the record's name and status, tabs for its sections |
| List and open item (Calls, D-367) | Mail app | One card fills the page: on top the title with its buttons (dates, filters, export), and under it the choices as plain words with counts and a coral line under the open one, never a box around them (`TabsList variant="line"`; owner, 23 Dec 2026), the list on the left (20rem, 24rem from 1280px) and the open item on the right, each scrolling by itself; never a second sidebar. The list is cards in named groups: name and time, one line on what it is about, a small line and one badge; the open one is outlined in midnight. The open item has its actions on top (one midnight button, two ghost ones, the rest under More) and what people save about it at the bottom. Under 1024px the list comes first and the item opens over it with a Back button; what is open is in the address, its name gets the keyboard focus, and Back returns to the same row (`web/src/calls/CallsHub.jsx`, `parts.jsx`) |
| Settings | Settings page | Category tabs in one row, the category's pages in a dropdown under the selected tab (D-222, D-225), cards of fields, a save bar |
| Checkout (choose and pay) | Pricing 2, order summary | Monthly or Yearly tabs above plan cards (the chosen card in a coral ring), then extras as a compact list in one card: a row each with an icon, name, one line, the price on the right and a `Switch`, and what the plan already includes on one line under it (owner, 21 Dec 2026); a sticky summary card on the right with the total and one Pay button, a bar at the bottom on a phone. Every figure is the server's (`web/src/billing/RenewPlanPage.jsx`) |
| Dialogs and sheets | Dialog, Sheet | One question, one primary action, Escape closes the top layer, focus returns to the opener |
| Sign in (every sign in page) | Register v1 (auth split) | `web/src/auth/AuthSplit.jsx` (owner, 21 Dec 2026: "this should be for everyone"): a midnight panel on the left with the Zella Voice logo (light), a looping live call with made-up data (`LiveCallDemo.jsx`: the caller and Siva line by line, then the booking lands on a small calendar; still with reduced motion) and three promises; the form centred on the right, about 400px wide. Below 1024px the panel is hidden and the logo sits above the form. The panel is decorative (hidden from screen readers, one sentence for them instead). Plain CSS with the shared tokens (`authSplit.css`), not the kit stylesheet, because sign in pages ship without it (UX-22). Used by the business sign in, its email link pages and the Zella Voice admin sign in (which says "For Zella Voice staff only"); only the layout is shared, each page keeps its own sign in logic |
| Log and incident detail | Sheet | Security and abuse and Audit logs (20 Dec 2026): the list stays in place and one row opens a side panel on the right (full screen on a phone); shared parts in `web/src/admin/secaudit/parts.jsx` (heading, one row of tabs with the tab keyboard, number cards, fact rows, the empty value, a failed read in words with Try again) |

**One primary action per screen** (`UX-7`): the midnight button. Everything else is outline or ghost.

## 6. Parts

Pages import Zella Voice blocks from `web/src/components/zv/` and shadcn and kit parts from `web/src/components/ui/`.
Tailwind and the shadcn bridge are one stylesheet, `web/src/styles/kit.css`, loaded only for the admin dashboard and the
CRM (`web/src/kitLoad.js`; `<KitStyles>` in `web/src/KitStyles.jsx` waits for it), and for the `/dev/` pages in
development only, so customer link pages ship without it (`UX-22`). A page that uses `tw:` classes must render inside
one of those two apps (or a `/dev/` page).

| Part | Rule |
| --- | --- |
| `PageHeader` | Title, a one line summary, at most one primary action |
| `StatusBadge` | Always a word; colour only supports it (`UX-14`) |
| Empty value | One small en dash "–" for a value that is empty or not set, in the muted text colour, with a spoken name for screen readers (`EmptyValue` in `admin/adminOps.jsx`; owner decision D-317, 20 Dec 2026). `EMPTY` and `orDash` in `lib/format.js` are the bare dash as plain text, without the muted colour or the spoken name, for where only text fits (an export, a `title`); on a page, use `EmptyValue`. Admin pages only: the settings kit, shared with the business app, keeps its words. Every admin page uses it (the Create business wizard too: it opens only in the admin dashboard), and so do the admin's format helpers (`ownerFormat.js`: a missing time or length is the dash); `web/tests/adminEmptyValue.test.mjs` fails on a new hand typed "None", "Not set", "n/a" or dash there (a real state such as a zero discount keeps its words and is listed in that test). Never for a value that failed to load (that says so in words, with Try again, `UX-1`), never inside a sentence (`docs/WRITING.md`) |
| Help chat (`web/src/signup/HelpChat.jsx`, D-341) | A round message icon bottom right (above the sticky step footer on a phone), a floating window 400 wide on a computer and full screen on a phone; the assistant's messages on the subtle grey with "Zella Voice assistant (AI)", a person's on the info tint with their name and a "Zella Voice team" badge, the person's own in midnight on the right, system lines centered between rules; buttons under a message are outline (Connect is primary); the composer always shows "Never send card numbers or passwords here." |
| Count badge (a tab's number) | Midnight behind white text (`--zella-primary`, `--zella-on-primary`), never coral (D-285) |
| `StateView` | Loading (skeletons in the real layout), empty (what will appear and how), error (what happened, was anything saved, Try again), stale, denied. An unknown state is an error, never empty (`UX-1`) |
| `DataTable` | Paged on the server, sortable, scrolls inside itself, shows a state instead of rows until loaded |
| `FormField` | Label, hint, an error that is announced and tied to the control (`UX-18`) |
| Settings page parts (`web/src/settings/kit/SettingsParts.jsx`) | The owner's UI Kit settings page, ported (owner, 20 Dec 2026): `SettingsLayout` (max width 5xl, a side menu 12rem wide and sticky on wide screens, one row that scrolls on phones with the active item scrolled into view), `SettingsCard` (title, description, rows split by dividers), `SettingsField` (label and description in a 14rem column beside the control once the card is wide enough; `inline` keeps a switch or badge on the right), `SettingsFooter` (Reset and Save changes, both off until something changes; "You have unsaved changes."; a refusal shown in words). Admin Settings, Users & access (roles) and the Plans and offers bills cards use them |
| Checkbox in an owner field | Keeps its own size beside its words, never the text field look (`.owner-field input:is([type="checkbox"], [type="radio"])` in `web/src/styles/components.css`); the whole label is the tap target |
| Number card | Label, figure, and a change that says what it compares with, only when the server sends a figure to compare with (never a made up one, `UX-1`); a number that didn't load says so, never 0 |
| Charts (`recharts` via `ui/chart`) | Midnight leads, greys support, coral only for "now"; numbers also shown as text. Supporting bars are the control line grey (`--zella-border-strong`), at least 3:1 on the card (WCAG 1.4.11), never mist (owner, 13 Dec 2026) |
| Buttons | Primary (midnight), outline, ghost, destructive. 44px on touch screens (`UX-19`): shadcn buttons 44px tall at every size (`tw:pointer-coarse:min-h-[var(--zella-tap-min)]`) and the icon sizes 44px wide too (`tw:pointer-coarse:min-w-[var(--zella-tap-min)]`; a text button is wider than that from its words); the CRM's own buttons 44px tall and wide with one `@media (pointer: coarse)` rule at the end of `BusinessApp.css`; the admin filter selects (`.ao-filter select`, `.op-filters select`) 44px tall on touch screens in `styles/components.css` |

## 7. Industries

All 28 industries share the palette. A screen draws an industry with `displayIdentity` (`admin/spaces/identity.js`):
a mist square, the industry's own icon, its name. The selected industry takes the coral tint like any selection. The
colours stored per industry (`sql/zella_industry_identity.sql`) are kept as data and are not shown, and they can no longer
be edited (D-287): Industry configuration's Picture card changes only the picture, and sends the stored colours back
unchanged.

## 8. Accessibility (from the rulebook)

- Text 4.5:1, control edges and focus rings 3:1, on every surface (`web/tests/kitLook.test.mjs` checks the tokens).
- Focus is always visible: a solid midnight ring; dialogs trap and return focus.
- Touch targets 44px; animations only when the person allows motion (`tw:motion-safe:`).
- Every screen works at 360px and 1280px with no sideways page scroll; tables scroll inside themselves.

## 9. Building a page

1. Pick the kit page (section 5) and fetch it from the kit's MCP server (`list_dashboards`, `get_dashboard`); install
   it into a scratch copy first.
2. Convert: plain JavaScript, the `tw:` prefix, Material Symbols through `web/src/Icon.jsx` (no lucide), colours from
   the tokens only, `tw:motion-safe:` animations, our `cn()` from `lib/utils.js`.
3. Make a mock-up with example data at `/dev/mockups/<page>`; the owner approves it.
4. Connect the page to its real reads and writes (the page's RPCs and edge function actions stay as they are; rules
   stay in the database, `ARC-2`), with every state from section 6.
5. Test: unit tests for any logic, a browser check of the page in `tests/browser/` at 360px and 1280px, then a pull
   request with screenshots.

## 10. Guards

| Test | Checks |
| --- | --- |
| `web/tests/kitLook.test.mjs` | Palette and shape values; contrast of every text, line and ring |
| `web/tests/shadcnBridge.test.mjs` | Every shadcn variable is one token; no page reset; the `tw:` prefix |
| `web/tests/noRawColours.test.mjs` | No raw colour in components |
| `web/tests/oneIconSet.test.mjs` | One icon set; animations behind motion-safe |
| `web/tests/twPrefix.test.mjs` | Every Tailwind class carries `tw:` |
| `web/tests/kitCss.test.mjs` | Builds the app: the stylesheet every page links holds no Tailwind; the kit's stylesheet is fetched only by `kitLoad.js` (`UX-22`) |
| `web/tests/industryOnePalette.test.mjs` | Industries drawn in the shared palette |
| `web/tests/crmTapTargets.test.mjs` | Every CRM button and link-button (`.ba-btn`, `.zs-btn`, link-buttons, segmented and Today tabs) is 44px tall and wide on touch screens (`@media (pointer: coarse)`, `--zella-tap-min`); switches, floor-plan tables and breadcrumb links get an invisible 44px hit area (`::after`), and so does a month day with no bookings (a day with bookings gets 31px tall, so it never covers them; 44px wide), Today's date input padding with an equal negative margin, selects a 44px height; month booking chips reach the cell's edges and the gap below (never over the day or the next booking); menu items are 44px rows; calendar events keep their box (the time column books on a tap); the desktop sizes stay |
| `web/tests/crmThemes.test.mjs` | Every CRM theme, light and dark: contrast of button text, text, focus ring, status words; exact palette names; 12px text and 44px targets at every scale; no fixed white or raw theme color as text; themes only in the signed in CRM |
| `web/tests/oneLook.test.mjs` | One look: no theme attribute, Glass token or Glass stylesheet; every `--zella-*` token read is defined |
| `tests/browser/foundation.cjs` | The parts rendered: axe, contrast, focus, states, 360px, reduced motion, an old saved look opening in the Zella Voice look |

## 11. One look

The Zella Voice look above is the product's only look (D-283). The older Classic and Glass looks are removed: the
Glass stylesheet (`glass.css`), every rule for another look, the theme, background picture and picture colour choices
in Settings, and the code that switched looks. The old theme attribute on `<html>` is gone. The palette is on
`:root` in `tokens.css`; `zella-theme.css` keeps only the look's element rules for the two apps (headings, the control
corner, the selected menu item, the top bar, field corners, search edges), which start with
`html:root:has(.ba-root, .owner-app)` and weigh the same as the attribute they replaced.

- **Where it applies.** Every page: the signed-in admin dashboard and CRM, sign-in, and every customer link page
  (reschedule, waitlist, documents, unsubscribe, status, privacy and terms, the broken link and unknown address pages,
  continue plan, welcome; owner, 13 Dec 2026). `web/tests/kitLook.test.mjs` checks the palette's contrast for all of
  them, status words and field edges included.
- **Old saved choices.** A person who saved Classic or Glass gets the Zella Voice look. `appearance.js` keeps only the
  sidebar choice: an old theme, picture, dimming or palette is ignored, dropped from the browser's copy at start-up and
  from the account at the next save.
- **What Appearance still holds.** The sidebar (full list or slim dock; `data-zella-sidebar` and `styles/sidebar-dock.css` for the
  admin, the kit sidebar's own folding for the CRM), the notification sound and, for the CRM, the look picked in Customize
  (section 12).
- **Light only for now.** The product is light only (`index.css`, `color-scheme: light`). The CRM's dark mode is built but
  not offered (section 12).
- **Guards.** `web/tests/oneLook.test.mjs` fails if a look attribute, a Glass token or the Glass stylesheet comes back,
  if Appearance offers a look again, or if a stylesheet reads a `--zella-*` token that nothing defines (`UX-16`);
  `web/tests/appearanceLoad.test.mjs` checks an old saved look gives the Zella Voice look.

## 12. CRM themes (Customize)

Owner, 22 Dec 2026 (D-357, D-358). Each person can change how the CRM looks for themselves: the UI Kit's own panel
(`customize/CustomizePanel.jsx`), opened from the header.

- **Where it applies.** Only the signed in CRM. `useCrmLook` (`crmLook.js`) puts `data-crm-*` attributes on `<html>` while
  the workspace is on screen and takes them off when it leaves, so the admin dashboard, sign in, sign up, setup, payment
  and customer pages never have a theme. No attribute is Zella Voice's own look (section 1), unchanged.
- **Where it is kept.** On the person's sign in account, beside the sidebar choice (`appearance.js`,
  `zella_appearance.crm.look`), with a copy in the browser. No database table. Every value is checked against the choices.
- **Where the values are.** Only in `tokens.css`: `--zella-palette-<color>-<shade>` (17 colors, the kit's exact shades 600
  to 200, and a darker one for text) and one rule per choice.

| Choice | Token it changes | Notes |
| --- | --- | --- |
| Theme color | `--zella-primary`, `--zella-on-primary`, `--zella-primary-text`, `--zella-primary-ring`, `--zella-nav-active`, `--zella-nav-marker` | Dark button text on orange, amber, yellow, lime, green, emerald, teal, cyan and sky |
| Chart colors | `--zella-chart-1` to `-5` | Yellow and lime lines are a little under 3:1 on white, so a chart always writes its totals too |
| Font, display font | `--zella-font`, `--zella-display` | A font is downloaded only when picked |
| Scale | the text sizes, `--zella-spacing` | XS never goes under 12px, and tightens spacing only with a mouse |
| Radius | the corner tokens | 0, 4.8, 8, 16 or 24px for controls, the rest in proportion |
| Layout, sidebar | none (props of `AppShell`) | Full or centered; folds to icons or away; sidebar, floating or inset |

**Rules for new CRM styles.** Text or an icon in the action color uses `--zella-primary-text` (`tw:text-primary`), never
`--zella-primary`. Words on a filled button use `--zella-on-primary` or `--zella-on-danger`, never a fixed white. Status
colors never change with a theme. Spacing utilities read `--zella-spacing`.

### Dark mode

Built and measured (`:root[data-crm-mode="dark"]`), **not offered**: `DARK_READY` in `crmLook.js` is false, so the header
button and the panel's row aren't drawn and a saved dark choice shows light. Checked on 22 Dec 2026 with dark forced on and
made up data, measuring every piece of text on 34 pages:

- **No unreadable text found, with rows on screen:** Home, Calendar, Callbacks, Check ins, Reports, Lead sources, Voice and
  setup.
- **No unreadable text found, but only the frame, empty or loading state could be seen:** Needs attention, Inbox, Messages,
  Calls, Transcripts, Suggested messages, Sending failed, Spam protection, Leads, Customers, Tasks, Follow through,
  Resources, Recurring visits, Waitlist, Knowledge base, Automations, Reviews, Money, Team, Scorecards, Team access,
  Approvals, Security log, Integrations, Customize records.
- **Not checked:** every Settings page (the made up answers didn't fill it), Tables, Dispatch, the industry record pages,
  an open conversation, a customer's profile, and pop ups.
- **Known fixed light colors left:** the floor plan's tables, staff and record colors, switch knobs, and the gold of
  review stars and celebration notes (`BusinessApp.css`, `styles/crm-look.css`).

Turn it on only when each of these is checked with real looking rows.
