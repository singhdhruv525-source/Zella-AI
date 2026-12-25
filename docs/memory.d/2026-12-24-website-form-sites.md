# Website forms name their websites (24 Dec 2026)

- Built on `claude/website-form-origins`, not applied: `sql/zella_website_form_sites.sql`. A form with no allowed website takes submissions from any website, and the database accepted one.
- **Lesson:** CodeAnt found it on the page (#1013) and the page was fixed; the audit then asked whether the database would still allow it, and it did. A rule the page keeps is kept by the
  function too (`NN-6`).
- **25 Dec 2026, after #1016 merged (audit, not blocking):** `zella_website_form_save` cleaned the list before it checked the role, so someone not allowed who sent a wrong website
  got `BAD_ORIGIN`, not `NOT_ALLOWED`. Not a leak (the answer depended only on their own text), but the role now comes first in both functions. The file was not applied yet, so the
  pending file itself is corrected (its fingerprint in the file and the rollback), on `claude/form-save-order`.
