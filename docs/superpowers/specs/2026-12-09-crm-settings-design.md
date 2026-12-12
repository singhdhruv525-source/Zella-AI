# CRM Settings redesign (batch 1 of the CRM redesign)

Date: 9 Dec 2026. Owner, 9 Dec: "While building the setting make sure act like specialist building the setting how
actually crm setting should be and then make it according to zella voice." Settings is the first batch of the CRM
redesign (`2026-12-09-crm-redesign-design.md`); the owner asked to start building.

## Part 1: how CRM settings should work (the specialist view)

Good CRM settings, from the products that do it well, follow eight principles:

1. **Organised by the owner's mental model, not by database tables.** Sections answer "what am I setting up": my
   business, my people, how customers reach me, how my work runs, my money, my data. Never "modules" or "config".
2. **A settings home that shows health, not a list of links.** The first screen says what still needs doing
   (a phone line not connected, no payment method) and lets you search every setting by name.
3. **One page, one job.** A page is a short form with one save bar. Related variants are tabs on one page, not
   sibling pages (Usage and charges, Calling usage and AI usage protection are one Usage page with tabs).
4. **Each setting lives in exactly one place.** Anything also reachable elsewhere is a link to its one home, never a
   copy.
5. **Business settings and personal settings are clearly apart.** My profile, my sign in and my look sit at the
   bottom, separate from what changes the business for everyone.
6. **Who can change it is visible.** A setting a role can't change is shown read only with one line saying who can
   ("Owners and admins can change this.").
7. **Dangerous actions sit at the end of their section, set apart.** Cancelling the plan, deleting data.
8. **Plain words and live status.** Each section card says the state in a few words ("Connected", "3 of 5 seats
   used"), from data the backend already returns.

## Part 2: fitted to Zella Voice

Today: 16 sections and 95 pages, about 25 of them repeating another settings page or a menu page
(`crm-feature-map.md`, "Settings" rows). After: **12 sections, about 65 pages**, every current page kept, merged into a
tab, or moved to its one home. Nothing is lost.

### The settings home

- Search across every setting by name (the existing settings search).
- **Needs your attention:** at most four rows, only from data the CRM already loads (the workspace's receptionist status
  and phone connection, and `zella_integration_summary`): phone line not connected, AI receptionist not live, no payment method, invitations waiting. Each opens
  its page. Hidden when nothing needs attention.
- **Section cards** in four groups, each with its icon, one line on what it covers and, where the data exists, a live
  status in a badge.

| Group on the home | Section | Pages after (current pages merged in) | Live status on the card |
| --- | --- | --- | --- |
| Your business | Business profile | Business information, Address, Hours and holidays, Time zone and locale, Branding | none |
| Your business | Your industry | Industry profile; What your business does (capabilities, with Modules merged in); Words (terminology); Services (one catalog: service catalog, appointment types, the receptionist's services); Tables and seating (restaurants only); Workflow rules | industry name |
| Your business | Team and access | Team members (members and invitations as tabs); Roles and permissions; Availability; Assignment (work and lead assignment rules as tabs) | seats used |
| How customers reach you | AI receptionist | Overview; Voice and personality; Languages; Knowledge (business knowledge and website sources as tabs; links to Questions to answer); Call handling (with escalation and fallback); Booking by phone; Testing; Version history | Live or Not live yet |
| How customers reach you | Phone | Phone numbers, Phone setup, Call routing, Recording and privacy, Troubleshooting | number connected |
| How customers reach you | Messages and email | Messaging setup, Business email address, Templates, Communication rules, Delivery history | none |
| How your work runs | Calendar and booking | Calendar settings, Scheduling rules, Appointment notifications (title in the industry's booking word) | none |
| How your work runs | Customers and records | Record types and fields (customer records, custom fields and industry fields merged); Leads (lead management with qualifying questions); Pipeline; Website forms; Customer communication; Import and export (both export pages merged) | none |
| How your work runs | Notifications | Team notification rules, Usage notifications (history lives in the bell) | none |
| Money and safety | Billing and plan | Current plan; Usage (usage and charges, calling usage, AI usage protection and the phone section's voice usage as tabs); Invoices and payments; Balances and packs; Auto reload; Offers and promo codes; Payment methods; Plan changes; Cancellation (last, set apart) | plan name |
| Money and safety | Security and privacy | Account security (with team security), Approvals (moved from the menu), Audit history (the security log's one home), Privacy, Data management (last, set apart) | two step sign in on or off |
| Money and safety | Help and support | Support requests, System status, Feedback (the help center stays hidden until there are guides) | open requests |
| (apart, at the bottom) | My profile | Profile, Sign in and security, Appearance, Sign out | none |

Moved out of Settings to their one home (the redirects keep old links working):

- Automations (5 pages) → the menu's Automations page.
- Integrations (3 pages) → the menu's Integrations page.
- Reports and preferences: reporting preferences → Reports; business performance → Reports; dashboard preferences
  hidden (not built).
- Review link → Reviews.
- Notification history → the bell.

### Zella Voice rules applied

- Writing guide: sentence case, plain words, "AI receptionist", "Try again", no dashes; a missing setting shows the
  existing `MissingSettings` banner, never a fake value.
- Every page keeps its current data calls and permissions; the redesign changes where a page sits, its title and how
  related pages combine into tabs, never what it reads or writes.
- Industry words in titles where the setting is about the industry's work (Calendar and booking says "Appointment
  notifications" for dental, "Reservation notifications" for a restaurant).
- Phone: the settings home is a single column of section cards; inside a section, the page list is a full-width list
  and the page opens on its own screen with a back button (the existing phone pattern).
- Old settings routes (`settings/<section>/<page>`) redirect to the new section and page, tab selected.

## Build order inside the batch

1. The settings structure as data (sections, groups, pages, tabs, redirects) in one module with tests: every current
   page appears exactly once (in a section, as a tab, or moved), every old route redirects.
2. The settings home (health rows, section cards with status).
3. Tabbed pages for the merges.
4. Redirects and the menu entries that moved.
5. Review: screenshots of the home and three sections for dental, HVAC and restaurant at 1280 and 390, the Classic
   and Glass contrast check, accessibility, writing check, CodeAnt.
