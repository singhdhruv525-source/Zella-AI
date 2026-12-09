## Every text says how to stop (owner decisions D-245, 6 Dec 2026, and D-250, 7 Dec 2026)

`sql/zella_sms_stop_line.sql` is built, not applied. It changes no row when applied. Only our exact standard line
counts, word for word, in either English or Spanish (D-250, D-251; templates resolve the default locale by design and add a missing line in English; typed inbox replies use the business's language until the customer-language follow-up (remembering each customer's language for AI replies and the stop line)): " Reply STOP to opt out." or " Responda STOP para cancelar.", and only as
its own sentence (after the start, a line end (CRLF, LF or CR) with optional spaces or tabs, or ". ! ?" and a space; before the end or whitespace; the coordinator's
ruling on #727). A missing line is added after a space, or on its own line when the text has no sentence end. Afterwards
a text template is still saved without it (saves are never refused for it, and the admin functions' earlier
marketing-only `SMS_NEEDS_STOP` refusal is gone), a text without the exact line is sent and previewed with it added,
one that has it never gets a second, and a typed inbox reply carries the line once a day per number, counted only once
a reply with the line was sent or delivered: until then every reply carries it (the day row names the reply that reserved it, and
only that reply failing releases the day). The outbound log refuses a customer text
without the exact line (`SMS_NEEDS_STOP`). It needs the owner's approval (`NN-4`), with a backup of the eight
functions' definitions before (its archive keeps them too) and proof after.

0. Owner step before applying (owner decision D-249, 7 Dec 2026): the inbox's once-a-day record keeps a keyed hash of
   the business and the number, keyed with one vault secret, `zella_contact_hash_key`, shared with #726's held lead key.
   Skip this step if the secret already exists (never replace it: a new key makes the day records start over, so at
   worst one extra stop line per number that day, and it changes #726's keys too). Otherwise create it once, in the
   Supabase SQL Editor: `select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'),
   'zella_contact_hash_key', 'Zella Voice contact hash key (D-249)');`. The database makes a random 64 character key
   itself, so nobody sees it and it is never written in a file, chat, ticket or log (`NN-2`, `SEC-1`). Never select
   `decrypted_secret`. Verify it exists without printing it: `select count(*) = 1 and min(length(decrypted_secret)) >= 32
   from vault.decrypted_secrets where name = 'zella_contact_hash_key';` returns `true`. Then apply
   `sql/zella_contact_key.sql` at read committed (one server-only function, `zella_contact_key`; if #726 already applied
   it, it checks the version and changes nothing) and verify `select public.zella_contact_key(gen_random_uuid(), '1')
   is not null;` returns `true` (the key is read; only `true` is printed). Without the secret nothing breaks and nothing
   is weaker: every typed reply carries the stop line and no day is written, never an unkeyed hash.
0b. Owner step before applying, its own approval (`NN-4`; `TEN-5`, coordinator's rulings on #727): build the index
   for the unique key `sms_messages_business_id_id_key` on `sms_messages (business_id, id)` first, without blocking
   texts. It lets a stop-line day row name only its own business's message; `id` is already the primary key, so no row
   can violate it. First, read only: `select count(*) as rows, pg_size_pretty(pg_total_relation_size('public.sms_messages'))
   as size from public.sms_messages;` (texting isn't live, so it should be small). Then, as its own statement outside any
   transaction (the SQL Editor runs one statement at a time): `create unique index concurrently if not exists
   sms_messages_business_id_id_key on public.sms_messages (business_id, id);`. Check `select indisvalid from pg_index
   where indexrelid = 'public.sms_messages_business_id_id_key'::regclass;` returns `true`; if `false`, run `drop index
   concurrently public.sms_messages_business_id_id_key;` and build it again. The file then takes it over with `alter
   table public.sms_messages add constraint sms_messages_business_id_id_key unique using index
   sms_messages_business_id_id_key;` (no second build). Without this step the file builds the index itself, inside its
   transaction. Either way, adding the constraint takes an ACCESS EXCLUSIVE lock on `sms_messages`, and the foreign key
   and the release trigger lock it too, so reads and writes on `sms_messages` are blocked until the file commits. The
   file waits at most 5 seconds for each lock (`lock_timeout`): if `sms_messages` is busy it fails, changing nothing, and
   you run it again. If the file is then not applied (or you stop here), remove the prebuilt index without blocking:
   `drop index concurrently if exists public.sms_messages_business_id_id_key;` (only while no constraint uses it, that
   is, before the file is applied; after it, the file's rollback drops the key and its index). Either way the file
   records that it added the key, and its rollback drops the key (and its index) only in that case.
1. Order: `sql/zella_contact_key.sql` first (step 0; this file stops with `VERSION_MISMATCH` without it). It accepts production's six template, preview and inbox functions only, and no other built file changes them. It
   edits `zella_prepare_sms` once (the rendered text it returns for sending goes through `zella_sms_fit`, so the
   variables and the confirmation code sentence can't push the stop line off, and a code sentence it added is moved
   right before the exact line, D-250; the coordinator and CodeAnt on #727): production's
   version, `zella_live_switches.sql`'s, `zella_contact_window.sql`'s or `zella_texting_sender.sql`'s (and so
   `zella_texting_range_guard.sql`'s, which leaves it as it is), so it goes after all of them (tested on each). Those
   files guard `zella_prepare_sms` against the versions before them only: applied after this file they refuse
   (`VERSION_MISMATCH`, changing nothing). Owner decision D-258 (7 Dec 2026): this file deploys first, and each of them
   is rebuilt to accept its result, in its own pull request: `sql/zella_live_switches.sql` (#730; `a5e0c67e` to
   `4724dbb5`, Messaging safety order step 1), `sql/zella_contact_window.sql` (#731; `4724dbb5` to `57a87a76`),
   `sql/zella_texting_sender.sql` (#732; `57a87a76` to `b99cfa39`, and the log `e33b6272` to `e0da1b39`) and
   `sql/zella_texting_range_guard.sql` (#736; the log `e0da1b39` to `d44ad95c`). Any file that replaces `zella_prepare_sms` and merges after this one adds
   this file's result versions to its own guard (`a5e0c67e3eb9bcaa1ad88f13380860f0` on production's,
   `4724dbb5adca331d7074fdfdd2b59f17`, `57a87a76d551898afe5d6c8c6ade47e0`, `b99cfa39e0e6d52c9ce7103d8734fb15` on the
   three files' in that order) and keeps the fit (conduct 20). It edits `zella_log_outbound_sms` once (its 1600-character cut
   keeps the stop line, CodeAnt on #727): production's version, `zella_texting_sender.sql`'s or
   `zella_texting_range_guard.sql`'s, so it goes after those two in the deploy order (`docs/admin/deploy-order.d/`) (tested on each).
   With the failed payment stop (#676) either order works (tested).
2. The estimate calls the runtime rule itself, `zella_sms_has_stop_line(body, locale)` and `zella_sms_stop_line(locale)`,
   so it matches what is sent exactly (D-250, D-251: any wording but the exact line, English or Spanish, counts as
   missing, such as "Don't reply STOP" or "Reply STOP to stop"; CodeAnt on
   #727). The functions exist only once this file is applied, so run these right after step 3, read only, before
   texting goes live (applying changes no row): how many active text templates lack the line (the send-time line covers
   them; nothing is rewritten): `select purpose, count(*) from public.message_templates where channel = 'sms' and status
   = 'active' and not public.zella_sms_has_stop_line(body, locale) group by purpose;`.
   Cost (CST-1, BIL-9): the line adds 23 characters (29 in Spanish), which can push a text from one segment to two.
   Count those, read only: `select count(*) from public.message_templates where channel = 'sms' and status = 'active'
   and not public.zella_sms_has_stop_line(body, locale) and ((body ~ '^[ -~]*$' and length(body) <= 160
   and length(body || public.zella_sms_stop_line(locale)) > 160) or (body !~ '^[ -~]*$' and length(body) <= 70
   and length(body || public.zella_sms_stop_line(locale)) > 70));` (printable ASCII stands in for the GSM-7 alphabet;
   accents, as in Spanish, make a text use 70-character segments). Show the owner the number before go-live. (The
   isolated copy holds no text templates, so there is no count from tests; the earlier seed-file figure was made under
   the old detection and is withdrawn.)
3. Apply at read committed. Verify: `select public.zella_sms_has_stop_line('Reply STOP to opt out.', 'en-US') and not
   public.zella_sms_has_stop_line('You must not text STOP.', 'en-US') and not
   public.zella_sms_has_stop_line('Don''t Reply STOP to opt out.', 'en-US');` is true.
   After it, a business saving a text over 1600 characters gets `BODY_LENGTH`, and a typed inbox reply over 1600, or
   that would pass 1600 with the line, gets `MESSAGE_TOO_LONG`, and a text over 1600 is shortened before its stop line with three plain
   dots ("...", inside the GSM alphabet, so it never forces the costlier encoding), its last exact line kept whole
   wherever it sat (before a footer, mid line or mid text) and moved to the end, a booking's confirmation code sentence
   kept with it (the screens show the raw code until a message is designed, D-227). No screen words change: the admin
   app's message for `SMS_NEEDS_STOP` (`web/src/admin/adminOps.jsx`) stays as it is and is no longer reached from a
   template save.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_sms_stop_line_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; exact; refuses
   `ROLLBACK_DRIFT` on any drift). Templates saved meanwhile stay. It removes the day table's row in `payment_stop_tables`,
   and the list itself, only when the file made them (its "created" records); a list or row that was there before stays
   (CodeAnt P2 on #727; DB-4, NN-10). It keeps `zella_contact_key`. To remove that too, once nothing else
   uses it (#726 rolled back or never applied): `sql/rollback/run.sh sql/rollback/zella_contact_key_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file)
   (refuses `HELPER_IN_USE` while a function calls it; drops it only if `sql/zella_contact_key.sql` created it). The
   vault secret stays; removing it is the owner's own step.
5. Postgres 17: the md5s were built on the isolated Postgres 16; apply once on an isolated 17 copy before the deploy
   window (never production). The phrase detection (`zella_sms_stop_at`, with `regexp_count` and `regexp_instr`) is gone
   (D-250); the rule and the fit use `strpos` and one short regular expression on what comes just before the line. Check there that
   `tests/sms_stop_line/behavior.sql` passes too, including the exact-line and footer cases.
6. Never apply `sql/zella_sms_sender.sql` after this file. It is history from before the schema baseline
   (`docs/admin/before-baseline.txt`; its effect is already in production) and replaces `zella_log_outbound_sms` in
   full, without a version check: run again, it would remove this file's exact-line refusal (`SMS_NEEDS_STOP`) and fit
   at the log.
