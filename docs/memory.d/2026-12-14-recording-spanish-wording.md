# 14 Dec 2026: Spanish recording wording, a caller who asks not to be recorded, and Vapi's copy (D-294)

- **Owner decision ("Yes spanish as well"):** callers hear the recording wording counsel approved in the call's
  language, exactly as saved: English (`recording_disclosure_text`) on an English call, Spanish
  (`recording_disclosure_text_es`) on a Spanish call. A business records only when there is saved wording for every
  language its AI receptionist speaks; any other language has none, so a business that speaks one does not record.
- **Built on `claude/recording-per-plan` (#826), not applied, not deployed:** `sql/zella_recording_per_plan.sql`
  (new setting, guard, five argument `zella_recording_legal_set`, `zella_recording_disclosure_gaps`), the Recording
  policy panel and `owner-provision-business` (`disclosureEs`). Deploy the edge function after the migration.
- **Owner decision (option a):** a caller who asks not to be recorded has nothing of that call kept at Zella Voice. Built on the same
  branch: the `do_not_record` tool (only while recording is on), voice-rules' handler (the verified call only),
  `zella_call_recording_optout` and the `call_recording_optouts` table; the `zella_calls_recording_plan` trigger keeps
  no transcript or recording link for a marked call, before or after its report. Deploy voice-rules after the
  migration. The Recording policy panel now says calls follow the policy.
- **Owner decisions, later the same day:** Vapi's own copy of a marked call is queued for deletion straight away
  (`provider_deletions` reason `caller_opt_out`, once the call ended) and deleted only once `vapi_deletion_live` is on
  (off in production today: until then it stays at Vapi); an inbound call that ended before its opening finished (its words at
  2 words a second) keeps nothing and its Vapi copy goes the same way (`opening_not_finished`); a caller of an English
  and Spanish business who switches to Spanish part way hears the Spanish opening, then the call goes on in Spanish;
  the same in reverse for a Spanish first business whose caller switches to English ("Same thing should happen").
  Nothing is sent to Vapi while `vapi_deletion_live` is off.
- **Lesson:** Vapi's first message is fixed before the caller speaks, so a Spanish caller of an English first business
  always hears the English opening (and English recording wording) first; the Spanish opening follows their switch.
- **Open:** none of this has been tried on a real Vapi call (local tests only): the tool round trip, the switch to
  Spanish, Vapi's real call durations for cut short calls, and the deletion at Vapi.
