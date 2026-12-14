# 14 Dec 2026: Spanish recording wording, and a caller who asks not to be recorded (D-294)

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
- **Owner decision (option a):** a caller who asks not to be recorded has nothing of that call kept. Built on the same
  branch: the `do_not_record` tool (only while recording is on), voice-rules' handler (the verified call only),
  `zella_call_recording_optout` and the `call_recording_optouts` table; the `zella_calls_recording_plan` trigger keeps
  no transcript or recording link for a marked call, before or after its report. Deploy voice-rules after the
  migration. The Recording policy panel now says calls follow the policy.
- **Open:** Vapi's own copy of a marked call's recording is deleted only when the retention period ends (30 days),
  like any other; deleting it at once needs a new `provider_deletions` reason (a constraint change) and the owner's
  say. A real call through Vapi has not been tried (local tests only).
