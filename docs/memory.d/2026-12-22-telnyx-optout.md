# Opt out words and sends with no answer (22 Dec 2026)

Fixes from the audit of texting and email. Built and tested locally only: nothing was applied, deployed, published or
sent, and no provider was called.

- **T1, the stop rule on a business's Telnyx profile (NN-8).** It had only STOP. Our rule replaces Telnyx's built in one
  for the US, so the other ten opt out words would have done nothing at Telnyx. The list now lives once, in
  `web/supabase/functions/_shared/stopWords.ts`. Rules already on a profile are compared and replaced in place, never
  deleted first. Production had no messaging profiles on 22 Dec 2026 (read only check), so nothing needs correcting.
  One made before owner-provision-business is deployed is corrected only when another number is put on it; a profile with
  all its numbers already on it has no button for that, so the deploy steps have a person compare and correct it first. **Lesson:** a
  provider's custom rule can switch off its built in one, so read what a setting replaces before adding it.
- **T2, our own list and a text Telnyx blocked.** Three functions each had a copy of the stop words, all without REVOKE and
  OPT OUT. Now one function has the list and the tests compare it with the one given to Telnyx. Telnyx's 40300 (the person
  opted out) is kept as blocked and recorded as an opt out, never retried. `sql/zella_sms_stop_words.sql`, built, not
  applied; apply it before publishing the texting workflows, which send the new status.
- **T3, a text with no answer.** Follow-up texts were put back after 30 minutes and then dropped without a word; staff texts
  stayed queued for ever. Both are now held as unknown with one alert (`sql/zella_text_unknown.sql`, built, not applied;
  apply before publishing the workflows). **Open:** no admin screen records "it was sent" or "it was not": the functions
  exist (`zella_reminder_reconcile`, `zella_followup_reconcile`, `zella_staff_text_reconcile`), the screen needs an approved
  mock-up. **Lesson:** a stopped run is a missing answer too; what the sweep does with the leftover decides whether a
  message is lost or doubled.
- **CodeAnt on PR 950 and 951.** A staff text refused for the rate limit (429) said "trying again later" and never was: now
  the database sends the same text once more after 30 minutes, and no sender's reason promises a retry (a test reads every
  one). The rollbacks lock every table they check, and what waited for that lock is refused, proved with two sessions. The
  retired Owner Emails workflow (its claim hands out nothing) never calls an unanswered email failed. The stop words step
  published two workflows whose functions come in a later file: `tests/deploy_order/test.mjs` now refuses that.
  **Lesson:** a rollback's check needs a lock on what it checks, and a function already waiting for that lock still runs.
- **R1, an email with no answer.** Emails through Resend had no key, so a lost answer meant a dropped or doubled email. Each
  email is now frozen in the database with its key and tried again as the same email, held after 20 hours
  (`sql/zella_email_same_key.sql`, built, not applied). Resend's own pages (read 22 Dec 2026): a key lasts 24 hours, a failed
  request isn't stored, a changed body is a 409 and a running one another 409. A new key follows only a refusal of the
  first try: a refused repeat says nothing about the first. **Lesson:** a key only works if the body
  is identical too; freeze both together, where the retry reads them.
- **A new table needs the two step policy too, even a server only one.** `admin_alert_email_sends` lacked
  `zella_mfa_required`; `tests/mfa_policy_gap/guard.sh` found it. **Lesson:** run that guard for every file that makes a table.
- **CodeAnt on PR 950 again (23 Dec 2026): what counts as no answer from Telnyx.** A 408, a redirect and a 5xx that carries a
  Telnyx code (10007 "Unexpected error") were marked failed and could be sent twice; now only a 4xx other than 408 is a
  refusal, and everything else is held. Telnyx documents no key for a text, so asking again is never safe. **Lesson:** name the
  answers that prove nothing was sent and treat the rest as unknown, not the other way round.
