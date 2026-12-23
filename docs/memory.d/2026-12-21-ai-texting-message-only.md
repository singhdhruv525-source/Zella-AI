# Two way AI texting: the message only guard follows the payment stop (21 Dec 2026)

- **What happened:** on that day's production copy `sql/zella_ai_texting.sql` (#851, merged, not applied) refused with
  `VERSION_MISMATCH: public.zella_message_only(uuid) is not a version this file was written for`. Its guard still
  expected `sql/zella_live_switches.sql`'s version (`176ea134ef1067b01619d89c5ff4decd`), and
  `zella_payment_stop_automations`, applied that morning, had replaced it (`273deb7f67247660b9fc309cf9191673`).
- **The fix:** the guard takes the new version. The file only calls `zella_message_only`, so no function of its own
  changed and its rollback, which never touches `zella_message_only`, is unchanged.
- **Behaviour checked:** the new `zella_message_only` also answers true while a business is stopped for a failed payment
  (with `payment_stop_live` on). AI texting reads it in `zella_ai_text_answers` and in the claim's decision, so a
  stopped business gets no AI reply: the text is skipped (`message_only`) and nothing is queued. A new check in
  `tests/ai_texting/run.sh` covers it.
- **Tests:** `tests/ai_texting/run.sh` 133 passed, 0 failed, on an isolated copy built from that day's `sql/MANIFEST`,
  under the default collation and again under `ZPG_COLLATION=icu:und`. Not applied to production.
