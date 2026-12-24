# The CRM tab on an industry's page (D-366)

- Built, not applied, not deployed. The owner approved the mock-up on 23 Dec 2026 ("yes" to "do you approve the CRM tab?").
- `industry_configurations.crm_dashboard` holds the UI Kit dashboard (D-354); the CRM reads it as `crm_dashboard` from
  `zella_workspace_navigation`. Names and shapes: `web/src/navigation/dashboards.js`. **When a family's pages are built, set its `built` to
  true in the same pull request:** the admin page says "Not built yet" until then.
- How the parts work: the industry's list (`features.capabilities`, `{on, optional}`) is read live, not copied. A business's own choice is a
  row in `business_capabilities` and always wins, but only while the industry lists the part as on or optional. So a part switched off goes
  to optional, never off the list; taking it off the list would take it from businesses that chose it.
- British spelling was only in the industries' starting records (18 labels, `industry_crm_presets`). A business's own records are a copy, never
  renamed by us. Left as they are: record keys (`colour_cards`), the salon safety lines ("colour", read by the AI, changed only by an owner with a reason),
  and the dental appointment status "Cancelled" in `statuses`, which nothing shows.
