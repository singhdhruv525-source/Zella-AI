# Building a screen: the checklist

Owner, 14 Dec 2026: "be like a senior frontend specialist and backend while building, use shadcn ui kit for front end
and supabase mcp for backend, and make sure everything goes like Zella Voice architecture", and "make sure we follow
this throughout". Every screen, for every session working on Zella Voice. It adds no rule: it says how the rulebook
(`ZELLA_VOICE_RULES.md`) and `docs/ARCHITECTURE.md` are applied while building.

1. **Today's screen beside its mock-up.** Screenshot the screen as built and the approved mock-up side by side. No
   mock-up yet: make one first (`web/src/dev/`, the `/dev/mockups/<name>` page) and wait for the owner's approval.
   Mock-ups show layout and words; the built screen shows the business's own data.
2. **Read production first, read only,** through the Supabase connection: the tables, functions, grants and settings
   the screen uses, so the screen matches what is live. Never change production from a build (`NN-4`).
3. **Front end: the shadcn UI Kit.** Its blocks and components (found through the UI Kit connection), never the old
   `owner-field` or `wiz-*` styles for new work. Times the US way (8:00 AM), the business's own words (`UX-9`), every
   state shown as it is: loading, empty, error, saving, saved (`UX-1`, `UX-2`), 44 px touch targets (`UX-19`),
   keyboard and screen reader names (`UX-17`, `UX-18`), phone and desktop widths (`UX-21`).
4. **Back end: every rule in the database** (`NN-6`, `ARC-2`), one copy of each rule (`ARC-7`), each business's data
   kept apart (`TEN-1` to `TEN-15`), admin access only through audited admin functions with a named permission
   (`TEN-6`). Database changes are version guarded, archived, safe to run twice, with an exact undo, tested on the
   isolated copy, and applied only with the owner's approval of that exact change (`DB-1` to `DB-14`, `NN-10`).
5. **Architecture and docs in the same change** (`ARC-11`, `AGT-8`): `docs/ARCHITECTURE.md`, a decision in
   `docs/DECISIONS.md`, and for a database change its deploy order, schema status and deploy steps files.
6. **One word for each thing** across screens (`BRD-4`): check the words against the other screens before pushing.
7. **Tests that fail first** (`QA-3`): watched failing, then passing; the whole web, server and database suites run.
   Screenshots of the built screen beside the mock-up before anything is pushed.
8. **The pull request goes to the PR steward session.** The building session doesn't handle pull requests (owner,
   14 Dec 2026). Nobody merges but the owner.
