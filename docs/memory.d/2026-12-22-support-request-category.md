# Help requests from the CRM's Settings (22 Dec 2026)

- **Fault:** the fixed category list (`sql/zella_support_ticket_categories.sql`, applied 21 Dec) refused what
  `zella_business_request` wrote, so a question, problem, feature request or feedback from Settings failed. Production
  had 0 tickets. Fix: `sql/zella_business_request_category.sql`, built, **not applied**; the four are stored as `other`.
- **Screens:** the CRM's list and the Support page show what was asked (`metadata.kind`, `web/src/supportLabels.js`); a
  failed send says so in words, keeps the text and offers Try again, and a lost connection says it may have been sent
  (`web/src/settings/supportRequest.js`).
- **Open:** a viewer is told "Viewers can't send requests", but the function accepts one (unchanged here, an owner
  decision). The Support tab of a business in the admin still shows the category only: its server read
  (`owner-provision-business/detail.ts`) doesn't return the kind.
- **Lesson:** before adding a check to a column, search every function for what it writes there; a suite that only
  inserts rows itself doesn't find a writer that breaks.
