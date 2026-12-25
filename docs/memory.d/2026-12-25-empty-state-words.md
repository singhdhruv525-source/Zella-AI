# 25 Dec 2026: what a screen says when there is nothing to show

- The owner saw a picture of the admin Overview with "Not available" in every number. Cause: the picture was taken with no answers behind the page (a test setup with no data), so
  every read counted as failed. Not a product fault, but the owner's rule followed from it: "If there is no business, no real customer, things should say not set up where this is
  required, number 0 or –" (added to D-317; the four cases are in `docs/WRITING.md`).
- Read: all 155 uses of "Not available" in `web/src` (128 decide shown text). 96 were right. Fixed on `claude/empty-state-words`: Reports (no show rate, average call), Reviews
  (average), Operations (success rate, average run time, n8n's answer while loading), AI and phone (provider not checked yet), a business's Billing in the admin (no plan, no unit
  cost), Providers (key not added), invoices with no PDF, the security list's address, closing a location with nothing to compare, and the places on Overview and Operations that
  said "Not available" while still loading.
- The opposite mistake, fixed too: `data_quality` in `owner-provision-business` sent 0 for a count whose read failed. It now sends null and the row says "Not available". This needs
  the function deployed to take effect (the owner's approval).
- **Second pass (owner, 25 Dec 2026: "Fix it and keep it here i will approve it in morning"):** the price list says "Not in this plan" where a plan doesn't offer something;
  an event with no business says "No business"; carrier status says "Not available yet"; calling usage with no included minutes shows the dash. The CRM never shows the
  database's own technical sentence ("JSON object requested, multiple (or no) rows returned"): `friendly` in `web/src/BusinessShared.jsx` says "That didn't work. Try again..."
  with the code as a reference, and still passes Zella Voice's own refusals.
- **Left as they are, on purpose:** "Not available yet" (the writing guide's own words for something not built or not switched on), "Not available on this plan" and "for this
  industry" (already say which), a time slot's "Available" and "Not available", and "Answered by the AI: Not available" over 100 calls (any shorter wording read as the AI
  answering over 100 calls). Unsure, not touched: admin Settings, Rules ("Not available yet" for a rule with no saved row) and the CRM's monthly total with no linked price.
- **Lesson:** a picture for the owner needs answers behind every page in it, and is looked at before it is sent. A page with no answers shows its failed state, which reads as a
  broken product.
