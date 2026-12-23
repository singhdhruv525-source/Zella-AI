# CRM by industry, decided (22 Dec 2026)

- The owner asked to write what each industry's CRM should have before any mock-ups, and to use the shadcn UI Kit's
  industry templates directly for every family the kit covers ("not only for three").
- Written in ARCHITECTURE §18.4a (REQ-CRM-IND-01 to 05) and PRODUCT §8.12. Nothing built.
- Lesson: the UI Kit has no per-template sidebar. Every template sits in one shared demo sidebar, so each family's
  sidebar is built from its template's pages inside our common six groups.
- Families: CRM Dashboard (salon, spa, photography, other); Real Estate (real estate, property management); Hotel
  (hospitality, travel); Hospital Management (healthcare, dental, pet care); Academy/School (education, childcare,
  fitness); Logistics (seven trades and automotive); POS (restaurant, tables only); E-commerce; Sales and Project
  Management (legal, financial services, insurance, professional services).
- Production read only on 22 Dec 2026: all 28 industries have the same ten modules; they differ by capabilities and
  record types. Classes and orders capabilities have no page today.
- The owner decided on 22 Dec 2026 (D-352 to D-355): six groups; calls and texts separate (Calls and Messages);
  new pages only from the kit (Orders, Classes, Jobs board from Kanban); quotes and estimates not in the kit, not planned
  now; optional no show deposits through Stripe. Still open: the build order of the families.
- D-351 is used on the unmerged signup provisioning branch, so these took D-352 onwards.
