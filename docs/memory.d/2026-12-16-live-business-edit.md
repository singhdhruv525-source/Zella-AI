# 16 Dec 2026: a live business edits its AI receptionist on its own page

- **Owner:** "if the live business setup changes so they should have their own screens there"; mock-ups on the business
  page approved on 13 Dec (#804) with the AI receptionist tab of #816; layout **B** chosen (the tab turns into the
  section's form, header and tabs kept). Mock-up: `/dev/mockups/business-live-edit` (`web/src/dev/KitLiveEdit.jsx`).
- **Built on `claude/live-business-edit` (stacked on #816), not merged, nothing applied or deployed:**
  `web/src/business/LiveSectionEdit.jsx`, `liveEdit.js`, `ReceptionistTab.jsx`; the save bodies moved to
  `web/src/wizard/stepSaves.js`, used by the setup wizard and the page alike.
- **Read on production first (read only):** `zella_setup_save_receptionist` and `zella_setup_save_operations` already
  accept a live business (they only advance the ladder when it is behind), write the audit row with the admin, and the
  edge's live sync follows. So no new database rule or migration: the page uses the same saves.
- **Lesson:** setup's saves take the whole step (`capabilities` and `personality` are replaced, a missing one is
  cleared), so a section edit must send the step as read with only its section changed, never a partial body.
- **Lesson:** Hours and services sends the industry's details with their labels from the industry's own questions; read
  without the industry, it would drop them. The form doesn't open until the industry is read.
- **Seen locally:** Vite with the edge function answered by the browser test (sample answers, no server): the saves
  sent the right bodies (voice not resent; Monday's hours checked before sending). Not tried on staging or production.
- **Next:** Business information on Overview, then the other tabs' setup steps, in the same way.
- **CodeAnt on #857:** a select answer is saved as its words ("Both") and was read back as words, so the next Hours and
  services save matched no choice and dropped it (setup too); it is now read back to its choice
  (`stepSaves.js detailsFromSaved`). The area question is the industry's own (`service_area` or `areas_covered`,
  `areaDetail`). A service saved with only minutes (`duration_minutes`) shows and keeps them as its length
  (`servicesFromSaved`; the save keeps only `duration`). Local unit tests (`web/tests/stepSaves.test.mjs`, failed first)
  and the local browser check with sample answers.
