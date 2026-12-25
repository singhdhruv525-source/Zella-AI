# 25 Dec 2026: the Integrations page, drawn (not built)

- The owner: "we will first complete integration page then industry page". Drawn on `claude/integrations-mockups`: `/dev/mockups/integrations-page`, `-panel`, `-add` and
  `integrations-admin` (`web/src/dev/KitIntegrationsPage.jsx`). Not approved yet, nothing built.
- The owner's changes to the drawing: "make smaller cards", "integration card should be smaller", "with their official logo". Each connection is one short row in a card, three
  across, with the service's own logo (`web/src/assets/brands/`, with a note on each owner's brand rules, to be checked before launch).
- **Decided, D-39:** WhatsApp and Facebook or Instagram messaging are left out of launch ("Leave them out"). Facebook and Instagram stay for lead ads only.
- How another receptionist product does it (Reception.ai, from search summaries of its documents; the pages could not be opened from here): a few built in connections, the
  rest through Zapier, webhooks or a tool server. Zella Voice builds each connection itself: no public API, keys or outgoing webhooks (owner, 16 Nov 2026, ARCHITECTURE §36).
- A business connects by signing in to the other service (calendar, mailbox, reviews), or by a one time copy and paste (Google Ads lead forms, website form), never through MCP.
- Planned on the page as "Not available yet": import clients from a file (ARCHITECTURE §35, designed, not built) and HubSpot as the first other CRM. "Using another CRM?" and
  "Request an integration" tell the admin (Operations, Integrations) which to build.
- **Lesson:** the UI Kit has no integrations page. Its app tiles (Workflow automation), connections list (Profile) and figure cards (Finance) were the parts to borrow.
