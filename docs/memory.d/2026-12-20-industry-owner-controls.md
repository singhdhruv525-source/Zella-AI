# Industry launch status and safety lines from the dashboard (20 Dec 2026)

- **Owner's answers (20 Dec 2026), Industries page in the UI Kit:** cards then each industry's page; a Zella Voice owner
  changes launch status with a reason; safety lines are shown to every admin and edited only by an owner with a reason,
  a regulated industry also ticking that legal review is done; changes stay direct, after saying how many businesses
  they reach (versions, REQ-IND-02 and REQ-IND-04, stay for later).
- **Production (read only, 20 Dec 2026):** 28 industries, 22 launched and the 6 regulated ones not launched (healthcare,
  dental, legal, financial services, insurance, childcare); 7 sensitive (the six plus pet care and veterinary); 26 have
  safety lines (professional services and other have none); no dashboard function changed launch status, and safety
  lines were neither shown nor changed anywhere in the dashboard.
- **Built (not applied):** `sql/zella_industry_owner_controls.sql`, the owner-provision-business actions
  `industry_status_set`, `industry_safety_get`, `industry_safety_save`, and the industries list now carries
  `launchState`, `regulated` and `safetyLineCount`. The owner is `zella_platform_is_approver` (the owner or the partner,
  D-80), as for voice prices and number orders.
- **Not reused:** the 1 Dec design on `claude/industries-backend` (versions, drafts, publish) was closed with #170 on
  4 Dec; only its idea of an owner-only status change with a reason is kept here.
