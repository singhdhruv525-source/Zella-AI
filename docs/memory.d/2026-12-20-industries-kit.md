# Industries and Modules & features in the UI Kit (20 Dec 2026)

- **What:** the owner asked to start with Industry configuration and Modules & features, reviewing what an admin panel
  needs before building. Built from the owner approved mock-up (`/dev/mockups/industries-v2` and its pages, branch
  `claude/industries-kit`) and the owner's four answers of 20 Dec 2026: cards then the industry's page; a Zella Voice
  owner changes launch status with a reason; safety lines shown to every admin, edited only by an owner with a reason
  (and a legal review tick for a regulated industry); changes stay direct after saying how many businesses they reach.
- **Review findings:** production (read only) has 28 industries, 22 launched and 6 regulated not launched, 7 sensitive,
  10 modules offered in every industry, and safety lines for 26 industries that no screen showed. Nobody could change
  launch status from the dashboard. The 14 Dec mock-up had invented modules and "launch steps"; they are gone.
- **D-283 kept:** the mock-up drew each industry in its own colours; the build uses the Zella Voice palette and the
  industry's icon, as the owner decided on 13 Dec 2026.
- **Replaced:** `IndustryConfiguration.jsx`, its CSS and `ModulesPage.jsx`. The new page keeps every rule of the old one
  (the same server actions, the switch-off warning with a reason, sensitive and offering with a reason, the unsaved guard
  covering the colours editor). Tests that checked the old picker and its styles were replaced by tests of the new page.
- **Records and Look tabs** reuse the existing records editor and colours editor inside a UI Kit card; rebuilding those
  two editors in the UI Kit is still to do.
- **Earlier work:** PR #170 (1 Dec, versions and drafts) was closed by the owner on 4 Dec; its versions design is not
  brought in (owner, 20 Dec 2026: versions come later).
