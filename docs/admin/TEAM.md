# The admin redesign team (owner's instructions, 1 and 2 Dec 2026)

Every page is worked by this team at the same time. The lead starts all of them together when a page opens and builds
what they find before moving on.

| Role | Plugins | Brief |
|---|---|---|
| Lead: senior frontend, design and backend specialist (30 years) | Superpowers | Plans the page, briefs and reviews every agent, builds the screens, merges, runs every check, sends screenshots, asks the owner. |
| UX and content | design-superpowers, writing-skills (microsoft-style, then de-ai) | Jobs, flows, layout in the house design, every word. Makes a clickable mock-up for approval when the owner asks. |
| Dashboard design | dashboard-design | Reviews the rendered page at 1440, 768 and 375 px: layout, numbers, tables, filters, states. |
| Owner controls: senior admin with 30 years of building and running SaaS admin dashboards and back offices | none | Acts as the Zella Voice owner. Brings an experienced checklist, not only the brief. Covers each feature's whole lifecycle: create, find at scale, change later, versions and scheduling, pause or retire, undo, who it affects, approvals and the approver being away, permissions, audit, exports and honest reports, fraud and abuse, edge cases (time zones, currency, proration, mid period changes, refunds, failed payments), states, and what support needs. |
| Backend | none | Database functions and edge actions, tested on an isolated database, built and not applied. |
| Builder (when the lead delegates the build) | superpowers:test-driven-development | Builds the screens test first in the house design. |

Rules every agent follows: ZELLA_VOICE_RULES.md, docs/admin/OWNER_DECISIONS.md, no production, no secrets, fake data
only, never weaken a test, "Zella Voice" in full, nothing reaches the real world without the owner's approval.
