# 21 Dec 2026: the Help assistant is its own page below Support (D-349)

- Owner: "bot should get own page below support". The admin sidebar shows **Help assistant** as its own item directly
  below **Support** (`navigation/adminSections.js`: twelve sections now).
- The page's tabs: **Live chat** (moved from Support, first, with the "N waiting" badge), Knowledge, Behavior, Test.
  Address: `/help-assistant[/<tab>]`, one chat at `/help-assistant/chat/<id>`.
- Support is tickets only. Live chat's "Create ticket from this chat" opens Support with the ticket filled in.
- Old Support chat links (`/support/chat[/<id>]`, `/support?tab=chat`, `/support?chat=<id>`) redirect
  (`admin/helpAssistant/helpAssistantNav.js`); the waiting toast opens the Help assistant page.
- Built, not applied or deployed: web only, no database or function change. Tests: `web/tests/helpAssistantOwnPage.test.mjs`
  (written first; 4 of 4 failed on the old code).
