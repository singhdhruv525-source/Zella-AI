# CRM redesign: phone design from UXKIN (D-82)

The owner has no saved UXKIN collections (checked 9 Dec 2026); the references below come from searches for business,
booking, agenda, inbox, settings and dashboard screens.

Date: 9 Dec 2026. Owner, 9 Dec: phone design must use UXKIN. Every phone screen of the redesign starts from the
references below, studied as patterns only (no other product's branding, icons or copy), and is then built with the
Zella Voice tokens, components and approved phone navigation (`docs/DESIGN_SYSTEM.md`: "Phone navigation", "CRM look",
"CRM polish", the CRM motion rule). Each batch's pull request names the references it used.

## References and what each teaches

| Reference (UXKIN) | Pattern | Where Zella Voice uses it |
| --- | --- | --- |
| Structured, day agenda (https://uxkin.com/apps/a_k93aWzLVN-4e?platform=ios&screen=s_AhtVauOuo87R) | A week strip of dates across the top with the chosen day marked; under it the day as a timeline (time column on the left, one card per item); one large add button at the bottom right | Calendar and Today on phones: replace the full-width date field with a week strip; the day's bookings as a time column plus cards; the existing floating "New booking" button keeps its place, but the page leaves room under it so it never covers a card |
| Structured, completing a task from the inbox (https://uxkin.com/apps/a_k93aWzLVN-4e?platform=ios&journey=j_UDK5jRD-ZkkK) | A list of items, each with an icon, a short meta line and a title; tapping one opens a sheet with three large actions and one wide action under them; a done item moves to a Completed list | Inbox, Callbacks and Follow ups on phones: a tap opens the existing bottom sheet with the item's actions as large buttons (Call back, Mark done, More; Open conversation as the wide one); done items fold into a "Done today" list |
| Revolut, settings (https://uxkin.com/apps/a_lPGm_qNq1W5o?platform=ios&screen=s_EYu1z9tCWmJA) | One choice per row, a round icon on the left, a soft highlight on the chosen row, a back arrow at the top | Settings on phones: each section is a list of rows (icon, page name, its status on the right), tap opens the page on its own screen with a back button |
| Asana, settings (https://uxkin.com/apps/a_3cSD2P0Mx_V4?platform=ios&screen=s_5Hg0dAHpZaZY) | Settings as grouped lists under short group names | The settings home on phones: the four groups (Your business, How customers reach you, How your work runs, Money and safety) as grouped lists, My profile apart at the bottom |
| Fresha, browse and discover (https://uxkin.com/apps/a_Hw7pZhJNGo4x?platform=ios&journey=j_ojl80-XODdRl), a salon and spa booking app | A quiet four-icon tab bar with the selected icon filled; a row of filter pills (Sort, Price, Type) above a list; category tiles that pair a short name with a picture; list cards with a title, one key fact and a status line | Customers, Leads and the industry records on phones: one row of filter pills above the list (the page's existing filters), cards with the name, one key fact and a status badge; the settings home and "Your industry": tiles that pair the name with the industry picture (`IndustryArt`) |
| Apple Stocks, dashboard (https://uxkin.com/apps/a_xxmFiL4n1fTl?platform=ios&screen=s_ZY9d3KLNvm0N) | A compact row of figures at the top, each with its change, that scrolls sideways | Today on phones: the number cards become one compact row that scrolls inside itself (label above the figure, no wrapped labels), instead of a two-column grid of tall cards |

## Phone rules that follow (in Zella Voice terms)

1. **Labels never wrap inside a number card.** On phones the icon sits above the label or is dropped; the figure is
   32px weight 500, the change on one line.
2. **The page leaves room for the floating button.** Content ends at least the button's height plus 16px above the
   bottom bar.
3. **Tap a row, get its actions in the bottom sheet** (existing `BottomSheet`), as large 48px buttons; no small inline
   buttons in a phone list.
4. **Dates by week strip, not a date field,** on Today and Calendar; the date field stays as the "pick another date"
   option inside the strip.
5. **Settings on phones are lists of rows,** one page per screen with a back button; never a two-column layout.
6. All of this inside the approved phone navigation (bottom bar, side panel, sheets), tokens only, CRM motion rule.

## Today on phones (batch: Today and Inbox), from the current approved page

| Now (390 wide) | After |
| --- | --- |
| A full-width date field under the title | The week strip (Structured), today marked with the coral mark (selected) |
| Number cards two per row, labels wrapping to three lines | One compact row that scrolls inside itself (Stocks), labels on one line |
| "Spam: Not available" in large type | The small "Didn't load" note with Try again (writing rule) |
| The floating "New reservation" button covers the last card | Room left under the content |
| The bookings table folds under each name | A time column with one card per booking (Structured); a tap opens its actions in the sheet |
