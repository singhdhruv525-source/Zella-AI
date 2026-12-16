# 16 Dec 2026: two way AI texting is in the price list v12 (built, not applied)

**Decision (owner, 15 Dec 2026, D-312).** "Combine the price list": the two way AI texting add-on goes into the price
list v12 of #758 (D-277's pack minute change), not a separate version. `ai_texting`, "Two way AI texting", a $19 a month
service: Core and Nova add it for $19 a month, at most one per business; Apex includes it; Custom decides it per business
in its Custom plan ("custom we will customise according to business"). Its texts count against the plan's text
allowance. Built in `sql/zella_pricing_v12.sql` (v12 content md5 `bb5cbc99...`, was `22127b1c...`); the texting rules
(`sql/zella_ai_texting.sql`, branch `claude/two-way-texting`) read these rows from the current price list.

**Lesson.** A suite that applied files now in `sql/MANIFEST` on top of `tests/lib/build_live.sh` fails once those files
are applied to production ("needed first"): build the production copy, then `tests/lib/pending_until.sh <db> <name>`
for the pending files before it, and `build_live.sh --until <name>` for a past state (the v11 only copy).
