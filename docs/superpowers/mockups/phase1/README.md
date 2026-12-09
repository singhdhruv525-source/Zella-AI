# Phase 1 mock-ups (CRM redesign)

The new menu and the Today page for a dental clinic, an HVAC company, a restaurant and a beauty salon, at desktop
(1280) and phone (390) widths, in the Zella Voice look. Owner approval is needed before the live menu changes (D-227).

How to open them (development only, never in a production build): run the web app's dev server and open
`/app/mockup?industry=<dental|hvac|restaurant|beauty-salon>&view=<desktop|phone>&theme=<zella|classic|glass>`.
The page is `web/src/preview/PhaseOneMockup.jsx`. The menu comes from the real model (`navGroups.js`), the phone tabs
from the approved phone rule (`phoneTabs.js`) and the words from `makeTerm`, so the mock-up shows what the code builds.
The figures and names are invented samples (`mockupData.js`); every panel maps to an existing feature
(`docs/superpowers/specs/crm-feature-map.md`).

## UXKIN references (phone, D-82), studied as patterns only

- Apple Stocks, dashboard (https://uxkin.com/apps/a_xxmFiL4n1fTl?platform=ios&screen=s_ZY9d3KLNvm0N): a row of figures,
  each with its change, above the detail. Used for the "what changed" strip and the summary tiles.
- Apple Weather, dashboard (https://uxkin.com/apps/a_TBWmHKUsjX9U?platform=ios&screen=s_PzfBw8S8mBq8): summary cards in
  a two-column grid on a phone. Used for the two-per-row tiles on phones.
- World App, explore booking options (https://uxkin.com/apps/a_-Sw3CFFW_qZo?platform=ios&journey=j_8UKeuso_JKOY): a list
  of bookings with one status pill each. Used for the day's list (appointments, service calls, reservations).

## What the owner is asked to decide

1. The new menu: five groups, the industry's words for page names.
2. The Today page layout: what changed, four summary figures, the day's list, then waiting for a person, follow ups
   and spam protection.
3. The building blocks and their states (a figure, a true zero, didn't load, still loading; status badges; empty state).

## Known and shown honestly

- Resources and Recurring visits still show for every business that books (a restaurant sees them). Hiding them per
  industry needs new capabilities in the database; that is listed in the feature map's gaps.
- The phone tab for field work says "Dispatch" (the approved phone rule); the menu says the industry's job word. Batch 3
  makes the tab use the same word.
