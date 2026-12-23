# Create Business in one merge (14 Dec 2026)

- **Decision (owner, 14 Dec 2026):** the Create Business work merges as one pull request, `claude/create-business-all`,
  instead of about twelve. It contains #819, #821, #826, #827, #828, #829, #830, #831, #833, #834, #835 and #836; they
  stay open until it is merged and GitHub then marks them merged.
- **What combining found:** `sql/zella_business_ai_model.sql` (#827) still expected the recording file's older
  `zella_assistant_config` and refused to apply after #826's latest. Fixed on the combined branch: it takes
  `8855b416528f1a50618d982fb5ac77cf` and gives `6d603e06934a166a52d2d3be94b254ea`.
- **Lesson:** two migrations that rewrite the same function need their checks re-run in deploy order whenever either
  changes, not only on their own branches; the release rehearsal of every pending file catches it.
- **Still the owner's:** each production apply in deploy order, the `owner-provision-business` deploy, and every switch.
