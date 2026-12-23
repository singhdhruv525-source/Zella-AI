## A lead form never changes a customer on file (owner, 6 Dec 2026)

**Merge ledger applied, 8 Dec 2026 (owner's approval, card 13; migration log 20261208192357).** `sql/zella_merge_ledger.sql` is applied: `zella_evidence_time` 4be8b3fa, `zella_merge_marker_time` f4a0da98, `customers_business_id_id_key` valid. 13a, the CONCURRENTLY prebuild of that key, was skipped: `customers` had 2 rows. `sql/zella_form_lead_match.sql` itself is **not applied** (owner decision D4). Evidence: `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`.

`sql/zella_form_lead_match.sql` is built, not applied. It changes no row when applied. Afterwards a website or Meta
lead form whose typed phone or email is on file makes a new lead under duplicate review, records no consent and starts
no call, text or callback; a member who is staff or above resolving the review records the form's consent (D-243),
and in a business whose only active member is the owner a confirmed merge makes the form's callback (D-244 amended).
A form whose typed details match someone with do-not-contact, or are blocked on every channel the form would use, makes
a held lead with none of the details and only a staff task (D-254); with nobody current on file, a partial opt-out
skips just the blocked channels' opt-ins and a blocked call, and staff are told "This customer previously asked not to
be called, so we have not called them." (D-255). It needs the owner's approval
(`NN-4`), with a backup of the two functions' definitions before (its archive keeps them too) and proof after.

0. Owner step before applying (owner decision D-249, 7 Dec 2026): form leads keep a keyed hash of the typed phone and
   email as their idempotency key, keyed with one vault secret, `zella_contact_hash_key`, shared with #727. Order: the
   secret, then `sql/zella_contact_key.sql`, then this file. Skip creating the secret if it already exists (never
   replace it: a new key changes the keys, so a repeat within 10 minutes of a change makes a second lead). Otherwise
   create it once, in the Supabase SQL Editor: `select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'),
   'zella_contact_hash_key', 'Zella Voice contact hash key (D-249)');`. Nobody sees it and it is never written in a
   file, chat, ticket or log (`NN-2`, `SEC-1`). Never select `decrypted_secret`. Verify it exists without printing it:
   `select count(*) = 1 and min(length(decrypted_secret)) >= 32 from vault.decrypted_secrets where name =
   'zella_contact_hash_key';` returns `true`. Then apply `sql/zella_contact_key.sql` at read committed (if #727 already
   applied it, it checks the version and changes nothing) and verify `select public.zella_contact_key(gen_random_uuid(),
   '1') is not null;` returns `true`. This file refuses (`VERSION_MISMATCH`, naming it) without the helper. Without
   the secret nothing breaks: each form lead gets a random token and is never deduplicated, never an unkeyed hash.
1. Order: after step 0. Otherwise none needed with the other files: it accepts production's `zella_capture_web_lead` and
   `zella_meta_capture_lead` only, and no other built file changes them. #678 (`sql/zella_message_caller_match.sql`)
   may come before or after it (tested): this file closes its own review task when the review is merged, kept
   separate or dismissed, whether or not #678's change to `zella_resolve_duplicate` is applied. A later file that
   changes either function must accept this file's version.
1a. Owner-approved step before applying (`NN-4`; backend review on #726, `SCL-1`, `DB-15`): prebuild the file's three
   partial indexes on customers CONCURRENTLY, so no write to customers is blocked while they build
   (`customers_form_lead_key_idx`, unique; `customers_form_lead_phone_key_idx`; `customers_form_lead_email_key_idx`;
   each holds only form leads with that key). Back up nothing (no row or function changes). Run these in one psql
   session, one at a time, outside a transaction (not in a `begin` block), exactly as in the file's header. For each
   index: note whether it is there, build it if not, and mark it as this change's (a comment) only if this step built
   it; one already there stays unmarked, and the mark refuses (`PREBUILD_UNCHECKED`) if the note was not taken in the
   same session:
   `select set_config('zella.prebuild_customers_form_lead_key_idx', coalesce(to_regclass('public.customers_form_lead_key_idx')::oid::text, 'absent'), false);`
   `create unique index concurrently if not exists customers_form_lead_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'key')) where ((metadata -> 'form_lead') ? 'key');`
   `do $m$ begin if current_setting('zella.prebuild_customers_form_lead_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_key_idx') <> 'absent' then raise notice 'customers_form_lead_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_key_idx is 'zella_form_lead_match'; end if; end $m$;`
   `select set_config('zella.prebuild_customers_form_lead_phone_key_idx', coalesce(to_regclass('public.customers_form_lead_phone_key_idx')::oid::text, 'absent'), false);`
   `create index concurrently if not exists customers_form_lead_phone_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'phone_key')) where ((metadata -> 'form_lead') ? 'phone_key');`
   `do $m$ begin if current_setting('zella.prebuild_customers_form_lead_phone_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_phone_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_phone_key_idx') <> 'absent' then raise notice 'customers_form_lead_phone_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_phone_key_idx is 'zella_form_lead_match'; end if; end $m$;`
   `select set_config('zella.prebuild_customers_form_lead_email_key_idx', coalesce(to_regclass('public.customers_form_lead_email_key_idx')::oid::text, 'absent'), false);`
   `create index concurrently if not exists customers_form_lead_email_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'email_key')) where ((metadata -> 'form_lead') ? 'email_key');`
   `do $m$ begin if current_setting('zella.prebuild_customers_form_lead_email_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_email_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_email_key_idx') <> 'absent' then raise notice 'customers_form_lead_email_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_email_key_idx is 'zella_form_lead_match'; end if; end $m$;`
   Each build waits for transactions already running on customers, then builds. Verify all three are valid:
   `select indexrelid::regclass, indisvalid and indisready, obj_description(indexrelid, 'pg_class') from pg_index where indexrelid::regclass::text like 'customers_form_lead_%';`
   gives three rows, each `true`. One that is not (a failed concurrent build) is dropped with
   `drop index concurrently if exists public.<name>;` and built again; the file refuses while one is invalid
   (`INDEX_INVALID`) or has another definition (`VERSION_MISMATCH`), changing nothing. The file reuses them. If the
   file is then not going to be applied (check `select to_regprocedure('public.zella_form_lead_release_keys(uuid,uuid,text[])') is null;`
   gives `true`), remove the marked ones the same way, one at a time:
   `drop index concurrently if exists public.customers_form_lead_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_phone_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_email_key_idx;`
   Without this step the file builds any missing index itself, inside its transaction: writes to customers are
   blocked while it waits for its lock (at most 2 seconds, then it stops, changing nothing; AI-12, REL-1), and then while it builds
   the indexes, until it commits (79 ms for the whole file on an isolated copy with 50,000 customers; longer on a
   bigger table).
2. Apply: `psql ... -f sql/zella_form_lead_match.sql` at read committed. It waits at most 2 seconds for any lock
   (`lock_timeout`), then stops with "canceling statement due to lock timeout", changing nothing: run it again at a
   quieter moment. Verify: a test submission is not needed;
   `select md5(pg_get_functiondef('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)'::regprocedure))`
   gives fcef86b7365a5f4ee87bd87774331211 and the Meta one 1e1ac3ac423ec7d23f6d561d454eccb6.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_form_lead_match_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; exact; refuses
   `ROLLBACK_DRIFT` if a function changed since). It runs first: it takes no lock on customers, waits at most 1 second
   for any lock (`lock_timeout`), then stops, changing nothing. It restores the functions and leaves this change's
   indexes in place, then names them in a `NEXT_STEP` notice. Never drop the indexes first: the live
   `zella_form_lead_review` uses the key index (ON CONFLICT) until the rollback removes it, so every form lead with a
   phone or email on file would fail and be lost meanwhile (`AUT-4`; backend review on #726). Then, as its own owner
   step, drop the indexes it named with DROP INDEX CONCURRENTLY (so no read of customers, the voice path's caller
   lookup included, is held up; `REL-1`, `AI-12`), in one session, one at a time, outside a transaction. List the
   marked ones again:
   `select indexrelid::regclass from pg_index where indexrelid::regclass::text like 'customers_form_lead_%' and obj_description(indexrelid, 'pg_class') = 'zella_form_lead_match';`
   and drop each one listed (only those):
   `drop index concurrently if exists public.customers_form_lead_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_phone_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_email_key_idx;`
   After that step the structure is exactly what the file found (tested, with a matched form lead accepted after
   every step). An
   index with the same definition and no mark is not this change's and stays. Leads and reviews made meanwhile stay; a lead's pending form consent
   stays as evidence on it. It keeps `zella_contact_key`; to remove that too, once nothing else uses it (#727 rolled
   back or never applied): `sql/rollback/run.sh sql/rollback/zella_contact_key_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses
   `HELPER_IN_USE` while a function calls it; drops it only if `sql/zella_contact_key.sql` created it). The vault
   secret is the owner's and stays.
4. Postgres 17: the md5s were built on the isolated Postgres 16; apply once on an isolated 17 copy before the deploy
   window (never production). If 17 prints a function differently, the file refuses safely and 17's md5 is added in a
   reviewed change.
5. One consent rule (ARC-7): `zella_form_consent_confirm_trg` reads the customer it confirms onto with its own copy of
   the effective-consent lookup (own rows, own phone's and address's; an opt-out wins a tie; an opt-in dated in the future waits for its time, owner
   ruling on #728, option c; an opt-in a customer merge brought in dated after that merge never counts, option B). #728 adds the shared
   `zella_consent_latest` with the same rule. Its callback gate reads the customer the same way (call, service). Whichever of #726 and #728 merges second replaces both copies with
   `zella_consent_latest` in a follow-up file (new md5s, tests rerun). Until then `tests/form_lead_match/behavior.sql`
   checks the copy against `zella_can_contact`, and against `zella_consent_latest` when #728's file is applied.
   Every copy reads a row's merge time only through `zella_merge_marker_time` (f4a0da9805b015bd84fa1830e4cd8f78): it
   counts only when the merge ledger `zella_customer_merges` confirms that merge (#728's ruling; ARC-7, NN-8). Both come
   from `sql/zella_merge_ledger.sql`, shared byte for byte with #728 and applied first (this file refuses without it:
   `VERSION_MISMATCH: apply sql/zella_merge_ledger.sql first`). With #726 alone the ledger is empty, so no merge time
   counts, which is right: no merge has stamped one. Its key on customers is prebuilt CONCURRENTLY by the owner first
   and taken over (`create unique index concurrently if not exists customers_business_id_id_key on public.customers
   (business_id, id);`; a failed build is dropped with `drop index concurrently if exists
   public.customers_business_id_id_key;` and built again), and the file waits at most 2 seconds for its lock on customers (if it times out it changed nothing: retry at a quiet moment)
   (REL-1, SCL-4; the full step is in #728's section of this file). A bad or forged stored `merged_at` never breaks a form's consent
   check or its callback gate, and never makes an opt-in not count. The shared file's rollback comes last and refuses
   while this file is applied (`HELPER_IN_USE`); both apply orders with #728, and the rollbacks in both orders, were run
   on isolated copies and restore production's structure exactly (with the leads' concurrent index drops).
   The callback gate reads the typed phone's call consent rows only through `zella_form_detail_blocked` (service
   purpose; ARC-7): consent rows are purpose-scoped, so a marketing call consent row alone doesn't block the callback.
   The do-not flags are global by design (NN-8, fail safe): `zella_record_consent` sets `do_not_call` for any call
   opt-out, marketing too, and a customer with `do_not_call` (or with that flag on a record matching the typed details)
   is not called; the confirmed review records the reason (`callback_skipped: do_not_contact`) and makes no task
   (CodeAnt P2 on #726).
