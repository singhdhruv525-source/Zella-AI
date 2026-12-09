# CRM redesign: phone design from the admin dashboard

Date: 9 Dec 2026. Owner, 9 Dec (replacing the earlier UXKIN direction): every phone screen of the redesign copies
the Zella Voice admin dashboard on a phone (below), built with the Zella Voice tokens, components and approved phone
navigation (`docs/DESIGN_SYSTEM.md`: "Phone navigation", "CRM look",
"CRM polish", the CRM motion rule). Each batch's pull request names the admin pages it copies.

## Admin dashboard reference

Owner, 9 Dec 2026: the only reference for the CRM phone pages is the Zella Voice admin dashboard itself, on a phone
viewport. Each CRM phone page copies an admin page and its components: spacing, sizes and order as the admin draws
them, nothing new (`docs/DESIGN_SYSTEM.md` "Top tabs (MA6)", "Admin polish", "Admin pages polish", "Pop-ups (MA3)").

| CRM phone page | Admin page it follows | Components |
| --- | --- | --- |
| Today | A business's page (`BusinessDetails.jsx`: the band in the industry identity) and Automations (its stat cards) | `TopTabs tint="ind"` with `IndustryArt` as the mark; the week as `PillTabs`; figures as `Metric` in `owner-stat-grid`; bookings as list rows in a panel with `DotText`; a booking's actions in the `Popup` phone sheet |
| Inbox | Messaging (its overview tabs) and Support (its list) | `TopTabs` band; the filters as `PillTabs`; list rows in a panel with `DotText` states |
| Customers and Leads | Businesses (its status pills over the list) | `TopTabs` band; the page's own filter as `PillTabs`; list rows with `DotText`; a customer's actions in the `Popup` phone sheet; a lead opens its panel as before |
| Settings | The admin's Settings and Industry configuration (the band over grouped lists) | `TopTabs` band with a back link; grouped rows as admin list panels; statuses as `DotText` |

Earlier research, superseded by the owner on 9 Dec: UXKIN references (Structured's day agenda and inbox sheet, Apple
Stocks' dashboard, Fresha's browse and discover, Superlist's messages, and Revolut and Asana settings) were studied
for the first phone designs. They are no longer used for the CRM phone pages.

## Phone rules that follow (in Zella Voice terms)

1. **The admin's band opens each page:** `TopTabs tint="ind"`, sticky under the phone's top bar, compact past 48 px.
2. **Figures are the admin's stat cards,** two to a row; a missing figure is "Not available" at 13 px faint.
3. **States are words with a dot** (`DotText`), never a coloured pill in a list.
4. **Tap a row, get its actions in the admin pop-up's phone sheet** (`Popup`), as 48 px buttons with one primary.
5. **Choices are the admin's pill tabs** (`PillTabs`): the week on Today, each page's own filter elsewhere.
6. **The page leaves room for the floating button and the live strip** (the approved phone navigation).
7. All of this inside the approved phone navigation (bottom bar, side panel), tokens only, CRM motion rule.
