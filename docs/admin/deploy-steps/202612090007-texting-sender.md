## Texting sender (owner decisions D1 and D8, separate from the steps above)

Four migrations, each its own approval (`NN-4`), in this order: `sql/zella_texting_registration.sql`,
`sql/zella_texting_sender.sql`, `sql/zella_texting_range_guard.sql`, `sql/zella_texting_inbound.sql` (which needs
`sql/zella_shared_number_stop.sql` first: see the next section, "STOP to the shared texting number"). Each refuses to
run before the one it needs (`VERSION_MISMATCH`). The sender file needs `sql/zella_live_switches.sql` and then
`sql/zella_contact_window.sql` first (Messaging safety order, above). Before step 2, record the registration of every business that may
text (`zella_admin_set_texting_registration`): from step 2 on, a business without an own active number and an
approved registration has its customer texts skipped with the reason. Rollback newest first; the rollbacks refuse out
of order. Details: `docs/admin/TEXTING_SENDER.md`. **Rebuilt on top of #727 (D-258): merged, not applied** (#732, merged
8 Dec 2026); it needs the owner's approval like every step above.
With #727 (`sql/zella_sms_stop_line.sql`) applied first (owner decision D-258, 7 Dec 2026; rebuild #736, merged 8 Dec 2026, not applied), `sql/zella_texting_range_guard.sql`
also accepts #727's `zella_log_outbound_sms` on the sender's (`e0da1b39`), as an exact pair: it becomes `4e198fda`,
exactly what #727's edit makes of the range guard's own version (`2c1420a6`), so the log keeps the stop line whole. On it
the change is made by exact edits and checked; the found version is archived, and the rollback puts it back (md5
checked against its pair). #727's and the sender's rollbacks refuse while it sits on top. #727 is applied and lists
only the range guard's earlier versions, so applied after the range guard it refuses (`VERSION_MISMATCH`, nothing
changed): #727 first. `sql/zella_texting_inbound.sql` doesn't change this function and still applies after it.
Tests: `tests/texting_sender/range_guard_after_stop_line.sh`.
Rolling back with #727 applied first: the list under "Messaging safety order" runs as written, newest first (inbound,
range guard, sender, contact window, live switches), and each step puts back #727's versions where it found them: range
guard `zella_log_outbound_sms` `4e198fda` to `e0da1b39`; sender `zella_prepare_sms` `b99cfa39` to `57a87a76` and the log
to `e33b6272`; contact window to `4724dbb5`; live switches to `a5e0c67e`. #727 itself is applied in production and is not
in that list: its own rollback (`sql/rollback/zella_sms_stop_line_rollback.sql`) comes only after all of them, and
refuses (`ROLLBACK_DRIFT`, nothing changed) while any of them sits on top. Rehearsed end to end on a local merge of main
with #730, #731, #732 and #736 (isolated server, 8 Dec 2026): every step ran, and #727's rollback, tried right after the
range guard's, refused as described.

**Work envelope at the dispatch boundary (owner ruling on #736, Option A; `TEN-13`, finding F-06).** With
`sql/zella_envelope_reminders.sql` and `sql/zella_envelope_followup_texts.sql` applied, a claimed reminder or follow-up
text is finished only with its claim token. Before this, `zella_text_item_finish` (the sender's) changed the item
without it, so on an enveloped follow-up task the trigger refused (`CLAIM_TOKEN_REQUIRED`) and the whole log call
failed: a held text lost its range hold and alert, and a blocked text (another number) was not skipped. This is #732's
blocked path too: **#732's blocked path is fixed when #736 applies, so the two deploy together, in this order:
`sql/zella_texting_sender.sql` (#732), then `sql/zella_texting_range_guard.sql` (#736)**, each with its own approval
(`NN-4`). The range guard file:
1. Re-creates `zella_text_item_finish` (the sender's `0b4ae294`, archived, becomes `540b2de1`; exact pair): an item
   claimed with an envelope is held or skipped only when the token in `p_meta` matches its `claim_token_hash`, checked
   as `zella_complete_followup_task` and `zella_complete_reminder` check it; the claim is cleared first, then the item
   is finished. No token or a wrong one: `CLAIM_LOST`, the item unchanged; the log still holds or refuses the text, so
   nothing is sent, and the range hold and alert are kept. An item claimed without an envelope is finished as before.
   Only an item of the calling business and of the text's customer (the log passes its own `p_customer_id`), in its
   claimed state, is touched (`TEN-3`), so a right token never holds or skips an item through an unrelated text of the
   same business (review of #736).
2. `zella_log_outbound_sms` removes `claim_token` from `p_meta` before anything is stored, logged or returned.
3. Takes execute on `zella_text_item_finish` from the service role (only the log calls it; repository searched). The
   rollback puts the sender's version and its grant back.
The n8n follow-up texts and SMS sender workflows put the claim token in the log call's `p_meta`
(`n8n/src/sms-decide-result.js`; generated `n8n/workflows/zella-followup-texts.json` and `zella-sms-sender.json`, one
line each). Import both after the range guard file is applied (credentials, webhook ids and published state kept,
`AUT-7`); a worker without the token still never sends a held or blocked text, but its enveloped item is then left
claimed until its claim expires instead of being held or skipped.
**Rolling back: re-import the previous Follow-up Texts and SMS Sender workflows (without the claim token) first, then
run `sql/rollback/zella_texting_range_guard_rollback.sql`** (`NN-10`, `PRV-7`). The rollback puts back the sender's
`zella_log_outbound_sms` exactly as archived (md5 checked), and that version stores `p_meta` whole: a worker still
sending `claim_token` would have it written into `sms_messages.metadata`. The restored log can't strip it instead,
because then it would no longer be the archived version and the rollback would not be exact (`DB-4`).
