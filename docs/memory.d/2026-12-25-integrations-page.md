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
