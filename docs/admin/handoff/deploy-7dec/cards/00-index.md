# Zella Voice deploy cards (prepared 7 Dec 2026, main at 5be84de0)

Nothing here has touched production. Each card is one step. Each needs the owner's approval of that exact step (DEC-1).

Blockers before any production step:
- B1. Postgres 17 check: DONE, passed (card P17). 16 and 17 print every definition identically.
- B2. Order: DECIDED, D-256 option A (#678 then #725). Backfill: D-257 (skip at 0, else stop and ask).
Remaining: the owner's approval of one exact card at a time.

#725 chain (merged):
- 725-1  apply #678 sql/zella_message_caller_match.sql (required first; production does not have it)
- 725-2  apply sql/zella_callback_customer.sql
- 725-3  OWNER-ONLY backfill sql/zella_callback_customer_backfill.sql (production has 0 rows to mark today)

#727 chain (MERGED in main f9031dc3; its four sql files are byte-identical to the rehearsed head a1f9a04e):
- 727-0a OWNER-ONLY create the vault secret zella_contact_hash_key (D-249)
- 727-0b apply sql/zella_contact_key.sql
- 727-0c OWNER-ONLY prebuild the sms_messages index CONCURRENTLY
- 727-1  apply sql/zella_sms_stop_line.sql

Evidence: ../rehearse_725.log (29 passed, 0 failed), ../rehearse_727.log (22 passed, 0 failed),
../../deploy-725-tests.log (69 passed, 0 failed), ../../deploy-727-tests.log (58 passed, 0 failed).

- Pre-check for the #731 and #732 cards (backend review, 7 Dec): run read-only on production and expect 0: select count(*) from public.zella_function_archive where migration in ('zella_contact_window','zella_texting_sender'). Rows written another way would be refused by the new archive check.
