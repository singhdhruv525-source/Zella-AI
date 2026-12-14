# 14 Dec 2026: Spanish recording wording beside the English one (D-294)

- **Owner decision ("Yes spanish as well"):** callers hear the recording wording counsel approved in the call's
  language, exactly as saved: English (`recording_disclosure_text`) on an English call, Spanish
  (`recording_disclosure_text_es`) on a Spanish call. A business records only when there is saved wording for every
  language its AI receptionist speaks; any other language has none, so a business that speaks one does not record.
- **Built on `claude/recording-per-plan` (#826), not applied, not deployed:** `sql/zella_recording_per_plan.sql`
  (new setting, guard, five argument `zella_recording_legal_set`, `zella_recording_disclosure_gaps`), the Recording
  policy panel and `owner-provision-business` (`disclosureEs`). Deploy the edge function after the migration.
- **Open:** the opening is spoken in the business's primary language only. A Spanish caller of an English business
  that also speaks Spanish hears the English wording at the start; whether the receptionist should also say the Spanish
  wording when it switches to Spanish is for the owner to decide.
