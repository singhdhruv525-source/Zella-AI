# Card 725-1-FIX: make zella_message_customer byte-exact (needs its own owner approval)

Situation: 725-1 applied. zella_ai_voice (fa8c1422) and zella_resolve_duplicate (da85e9e8) are exact.
zella_message_customer is 0fdaba66 instead of a5303149: the two `̀`, `ͯ` escapes arrived decoded (evidence/725-1.md).
Same behavior (62,921 strings), but the exact rollback file refuses (ROLLBACK_DRIFT) until it is a5303149, so we have
no tested way back right now (NN-10).

Step 0 (read only, first): re-check the state after the timed-out rollback call: the three md5s, archive rows, and
the migration log. Expected unchanged: fa8c1422, da85e9e8, 0fdaba66, 2 archive rows.

Options:
A. (recommended) Replace only zella_message_customer with the file's exact text, built on the server so no escape can
   be decoded in transit: one DO block that runs the file's own `create or replace function` text with each backslash
   written as chr(92) (`replace(<text>, '<<BS>>', chr(92))`), then checks md5 = a5303149351791ef979a5895888dbe67 and
   raises (changing nothing) otherwise. Grants unchanged (revoke repeated exactly as the file does). Rehearsed on the
   isolated copy first: start from the 0fdaba66 state, run the block, expect a5303149, then run the exact rollback file
   and expect production's 923639e6 / 4fb68a46 back.
   Risk: replaces one function nobody calls except zella_ai_voice's message path; no table lock; milliseconds.
   Backup: the current 0fdaba66 definition (equal to ../backup/725-1/decoded_variant.sql's function).
   Verify: zella_message_customer a5303149; the other two unchanged; grants unchanged.
   Rollback of this fix: run the same block with the decoded text (back to 0fdaba66), or go on to the exact rollback file.
B. The owner pastes the file's zella_message_customer block (create function plus its revoke) into the SQL Editor,
   which keeps the backslashes. Then I verify md5 a5303149 read only.
C. Not recommended: keep 0fdaba66 and change the rollback guard in a PR (an undocumented version stays in production).

Process lesson, applies to every later card: before any apply, I scan the file for `\uXXXX`; apply_migration and
execute_sql can decode them. Every pending file (#725 x3, #727 x4 and their rollbacks) has none. After every apply I
check every created function's md5, as done here.
