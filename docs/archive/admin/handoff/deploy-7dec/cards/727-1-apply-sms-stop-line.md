# Card 727-1: apply sql/zella_sms_stop_line.sql (#727, D-245, D-250, D-251, D-258)

Needs: 727-0a and 727-0b done and verified (727-0c optional). Order per D-258: live switches, contact window and
texting sender get rebuilt on top of this in their own PRs; after this file they refuse until then.
File (main f9031dc3): md5 75c31f9ca658c9985189de1693773c2e; rollback sql/rollback/zella_sms_stop_line_rollback.sql md5
918fc22f5977f584c6f3568eab287ec7. Escape scan: no \uXXXX, no non-ASCII. The file has 71 backslashes (\n \r \t \s \D
\. \$ \{ \}); a read-only probe sent each through the same tool and every one arrived intact (backslash kept).
After the apply I check every created function's md5 too, so any change in transit would show.
What changes: eight functions (zella_save_template, zella_admin_template_save, zella_admin_template_create,
zella_inbox_reply, zella_resolve_template, zella_preview_template, zella_prepare_sms, zella_log_outbound_sms): every
customer text carries the exact stop line, added if missing; the log refuses a customer text without it. New: the
stop-line day table zella_sms_stop_line_days, payment_stop_tables (in #676's shape; absent today), the unique key
sms_messages_business_id_id_key, a release trigger on sms_messages, and the helper functions. No row changes.
Who: every business's texts (texting is not live in production).
Read-only pre-check (done 18:37 UTC, re-run right before): the eight md5s are production's as the file expects
  (f28fd021, f450f6f4, 8b59e8f3, cd8574c3, 8d7704f5, 3f806488, 952a14d5, b837a4c4) with the grants recorded;
  zella_contact_key 1672d9ff (after 727-0b); the new functions, day table and payment_stop_tables absent;
  0 archive rows; no active query on sms_messages.
Risk: ACCESS EXCLUSIVE on sms_messages until commit (rehearsal about 60 ms); lock_timeout 5 s, so if busy it fails,
  changes nothing, and is run again.
Backup first: the eight current definitions into scratchpad/deploy/backup/727-1/, each md5 checked against
  production's; the file archives them too.
Command: apply_migration, name zella_sms_stop_line, exact file text.
Verify: new md5s 4b0fa53f (admin_template_create), 7e6bfc9a (admin_template_save), de7d6a96 (inbox_reply),
  e33b6272 (log_outbound_sms), a5e0c67e (prepare_sms), 58bf889a (preview_template), 0f640123 (resolve_template),
  0f9054e9 (save_template); grants of the eight unchanged; every function the file creates matches the isolated
  apply's md5; the constraint sms_messages_business_id_id_key exists; and
    select public.zella_sms_has_stop_line('Reply STOP to opt out.', 'en-US') and not
      public.zella_sms_has_stop_line('You must not text STOP.', 'en-US') and not
      public.zella_sms_has_stop_line('Don''t Reply STOP to opt out.', 'en-US');   = true.
  Then, read only, the two template counts from DEPLOY_ORDER step 2 (lines missing; pushed to two segments) for the
  owner before texting goes live.
Rollback: sql/rollback/zella_sms_stop_line_rollback.sql via execute_sql (rehearsed twice, exact). The Supabase server
  may ask the owner to confirm; that confirmation must be answered or the rollback does not run.
Rehearsal (7 Dec, main f9031dc3, isolated copy proven equal to production now, full fingerprint e5dc7b33):
  chain 23 passed, 0 failed (incl. behavior.sql 75 checks); suite tests/sms_stop_line/run.sh 58 passed, 0 failed.
  Earlier on Postgres 17: suite 58/58, chain 22/22, all printed definitions identical to 16.

Expected md5 of every function the file adds or changes (isolated apply on production's state, 7 Dec; grants
shown are the isolated copy's; production's own grants from before the apply are the reference for "unchanged"):
  zella_admin_template_create(text,text,uuid,text,text,text,text) 4b0fa53fa6abe9521dfcb839884b272b
  zella_admin_template_save(uuid,text,text,text) 7e6bfc9a7fb6fec7fb1c14ea23b2db80
  zella_inbox_reply(uuid,text,text) de7d6a964ff070b3dc35a71447a165ca
  zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb) e33b6272cc3ec06e59685e3ac84c7ae6
  zella_prepare_sms(uuid,uuid,text,jsonb,text) a5e0c67e3eb9bcaa1ad88f13380860f0
  zella_preview_template(uuid,text,text,jsonb) 58bf889ab3f5cbfbaf259080ca1539d1
  zella_resolve_template(uuid,text,text,text) 0f6401234a05f724230482b58ac6b51f
  zella_save_template(uuid,text,text,text,text,text) 0f9054e997da68c47588b8a8f90863e2
  zella_sms_add_stop_line(text,text) 87c62bc8b15e85df639ba4917bb958ab
  zella_sms_code_before_stop(text) fee9b5d4e5e4dde9f10391c69a2ccda1
  zella_sms_finish(text,boolean) 3b4a12af20c6181d5fdbcff511d0d4de
  zella_sms_fit(text) 6c377f609802f067968291fc11cd8b1d
  zella_sms_has_stop_line(text,text) 8bbcfe7e53dac3416816c28b773c14e5
  zella_sms_log_body(text) ad22144667a95c5388883ec4084af2fd
  zella_sms_stop_last(text) f7d03b1cb04747d7439acc18dfe39558
  zella_sms_stop_line(text) 9c6de7c9ba3f4b088729f0fa3eb4455d
  zella_sms_stop_line_at(text,text) 70b45e143b2fcec537693fb2092542e5
  zella_sms_stop_line_key(uuid,text) 2250885d191adc68daeb784d0546e75a
  zella_sms_stop_line_release_trg() dae6f18068adfba72e3f6de2693fe250
  zella_template_unfilled(text) 061600192c3ae4ec7b1acb21457f6b93

Finding (not a blocker): the fingerprint has no grants in it. Production's zella_admin_template_create grants execute
to service_role; the isolated copy built from the baseline and sql/MANIFEST does not, and several grant lists come back
in another order. #727 keeps each function's grants as they are, so verification compares with production's own
grants read just before the apply.
