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
- **Not changed, for the owner to decide:** about 20 places where "Not available" means "not in this plan" or "not built yet".
- **Lesson:** a picture for the owner needs answers behind every page in it, and is looked at before it is sent. A page with no answers shows its failed state, which reads as a
  broken product.
