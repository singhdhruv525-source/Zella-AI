# 25 Dec 2026: the Integrations page, approved and built (not applied or deployed)

- The owner: "we will first complete integration page then industry page". Drawn on `claude/integrations-mockups`: `/dev/mockups/integrations-page`, `-panel`, `-add` and
  `integrations-admin` (`web/src/dev/KitIntegrationsPage.jsx`). **Approved the same day ("Approve, build it") and built, D-387**, on `claude/crm-integrations`: the tab
  (`web/src/settings/crm/IntegrationsTab.jsx`, `IntegrationPanels.jsx`, `BrandLogo.jsx`, rules in `integrationsModel.js`, reads in `integrationsApi.js`) and the two admin cards
  (Operations, Integrations). Tested locally only (`web/tests/integrationsPage.test.mjs`, rules without a browser); not deployed.
- Its own reads (`zella_integrations_overview`, `zella_other_crm_save`, `zella_integration_request`, `zella_admin_integration_asks`) come from `sql/zella_integrations_page.sql`,
  built separately and not applied. Until it is applied the figures for leads and last sync, the activity, the saved CRM and requests say they didn't load; the cards, the side
  panel and the calendar's connect and disconnect work from what was already live.
- Left out because nothing real stands behind them: "Sync now", the calendar's own name, "Connected by", "appointments synced in 30 days", and new reviews in 30 days on the card.
  Website chat has no status of its own (it uses the website form's key): it reads as connected once its leads arrived in the last 30 days.
- The owner's changes to the drawing: "make smaller cards", "integration card should be smaller", "with their official logo". Each connection is one short row in a card, three
  across, with the service's own logo (`web/src/assets/brands/`, with a note on each owner's brand rules, to be checked before launch).
- **Decided, D-39:** WhatsApp and Facebook or Instagram messaging are left out of launch ("Leave them out"). Facebook and Instagram stay for lead ads only.
- How another receptionist product does it (Reception.ai, from search summaries of its documents; the pages could not be opened from here): a few built in connections, the
  rest through Zapier, webhooks or a tool server. Zella Voice builds each connection itself: no public API, keys or outgoing webhooks (owner, 16 Nov 2026, ARCHITECTURE §36).
- A business connects by signing in to the other service (calendar, mailbox, reviews), or by a one time copy and paste (Google Ads lead forms, website form), never through MCP.
- Planned on the page as "Not available yet": import clients from a file (ARCHITECTURE §35, designed, not built) and HubSpot as the first other CRM. "Using another CRM?" and
  "Request an integration" tell the admin (Operations, Integrations) which to build.
- **Lesson:** a regular expression on a line with quotes or angle brackets is read as text by `check-dashes.mjs`: keep it on its own line, without `<`, `>` or a hyphen between letters.
- **Lesson:** the UI Kit has no integrations page. Its app tiles (Workflow automation), connections list (Profile) and figure cards (Finance) were the parts to borrow.
- **Its own functions are built (25 Dec 2026, not applied):** `sql/zella_integrations_page.sql` adds the four functions and nothing else; rollback, order file, status row and
  steps beside it; `tests/integrations_page/run.sh` (62 passed on PostgreSQL 16 and 17, isolated copy only; without the file every check fails).
  - **Who:** the overview, the CRM and a request are for the owner or an Admin only (the row "Lead sources, integrations" of ARCHITECTURE §27, as `zella_website_forms`); a manager
    is refused, although the first note to build it said managers too: the matrix wins. The admin read asks for `businesses.view`, as Operations, Integrations does.
  - **The CRM's name is kept in `businesses.setup_data` (`other_crm`)**, where the review link and the message policy already are: no new column or table, so the export, the purge,
    row security and the payment stop guard needed nothing new. Every member can read that row, so the name is not private within the business.
  - **A request is a feature request made by `zella_business_request`**, then marked `metadata.tag = 'integration_request'`. The ticket's category list is fixed by a check
    (it stays "other") and `metadata.kind` stays "feature", so every screen has words for it and no table changes. Like any feature request it sends no alert to the team: it
    shows in Support and in Operations, Integrations. The database allows it while the plan is unpaid (D-132); the page's Send button is off then, which is the page's choice.
  - **No data source, left out:** a lead's name or the service asked for (who sees a customer's details by role is D-381, open; a submission's summary is the visitor's own
    words); how many appointments a pull read (only its latest time is kept); a calendar error that was put right since (only one still waiting is a line, at the time its owners
    were told); when Facebook and Instagram were disconnected by the team (only "Remove" in Settings is recorded); when a website form was switched off or removed; anything for
    the chat box apart from its leads. Reviews count by the day they were written on Google, not the day they were fetched.
- **Lesson:** a function a platform admin calls can't prove its answer by reading tables in the same session: row security hides them from the admin. Check as the test's own role.

**Two notes from the audit of #1021 (25 Dec 2026), built, to go with the next push of this branch.** (1) Characters nobody sees (zero width
spaces, direction marks, the byte order mark) are taken out of the other CRM's name before it is saved, so the same name with and without
them is one CRM for the business and in the team's count. (2) A business can send at most 10 new integration requests in 24 hours
(`TOO_MANY_REQUESTS`, with its own sentence on the page); the same words again within 10 minutes are still the same ticket, and every other
request from Settings (`zella_business_request`) is as before. Both failed first on the suite (`tests/integrations_page/run.sh`, 68 checks).

**A security point from CodeAnt on #1021 (25 Dec 2026).** `zella_admin_integration_asks` asked only for `businesses.view` and returned the words of
support tickets, which Support shows only with `support.manage`. Now the CRM counts need `businesses.view` and the requests are sent only to an
admin who also has `support.manage`; anyone else gets `requests_hidden: true` and nothing of any request, and the card says so in place of "No
integration requests yet". Tested with made-up roles: one with businesses only, one with both (three checks failed first). Lesson: a new read
over an existing table asks for what that table's own screens ask for.

**The other half of that point (the lead and the audit, 25 Dec 2026).** A business's page did the same with one more step: `business_detail`
(`owner-provision-business/detail.ts`, `businesses.view`) returned the newest ten tickets with their subjects, and an integration request's subject
holds the first 80 characters of its note. It now reads and returns the subject only with `support.manage` (`ticketSubjectsShown`); the Support tab
names a ticket by its category and says "You need Support access to see what a ticket says." So this change now needs `owner-provision-business`
deployed (deploy steps, step 4). Still open, for the live fixes pull request: the same subject is in the audit record of the request
(`new_data.subject`) and in urgent tickets' platform alerts, which admins without Support access can read.
