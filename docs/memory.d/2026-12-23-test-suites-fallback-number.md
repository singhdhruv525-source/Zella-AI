# 23 Dec 2026: the suites after the fallback number rule

- `sql/zella_fallback_number_required.sql` turned about a hundred suites red: their made-up live businesses had no fallback number. The rule
  is right, so the test data changed: `tests/lib/live_businesses.sql` (`ZLIVE_BUSINESSES=1`, see `tests/README.md`) makes such a business in the
  steps a real one goes through. The rule itself stays on in every copy.
- A database suite must not depend on the hour: the reminder checks failed at night (UTC), outside the contact window. They now pick a time
  zone where it is midday.
- The suites of files applied on 23 Dec run twice through `tests/lib/own_state.sh`; the wrong "again on production" steps are gone.
- Six suites stay red on purpose, each for a gap a new SQL file has to close: `consent_tie_opt_out` (`zella_send_refused` reads a number's
  latest answer without the opt-out rule); `same_business_links`, `tenant_isolation` (F-10) and `tenant_isolation_fixes`
  (`business_addons.checkout_addon_id` has no same-business key, and `staff_invitation_admin_reasons.invitation_id` and `.audit_log_id` have none at all; `tenant_isolation_fixes` also because `staff_invitation_admin_reasons` is
  not named in the export list); `payment_stop_writes` (`outbound_call_attempts` is not in the payment stop list); `voice_model_list` (the
  pending `sql/zella_voice_model_list.sql` is written against an older `zella_assistant_config`, so it refuses on production now).
- A full run leaves many databases behind and can fill the disk, which stops the test server: run the suites in parts and drop what the run made.
