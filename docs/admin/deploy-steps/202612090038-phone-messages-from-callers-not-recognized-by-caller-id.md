## Phone messages from callers not recognized by caller ID (owner decision D-128, 5 Dec 2026)

**Done, 7 Dec 2026 (owner's approval, card 725-1; order D-256).** Steps 1 and 2 ran: the pre-check matched
production's `923639e6` and `4fb68a46`; after the apply `zella_ai_voice` is `fa8c1422`, `zella_resolve_duplicate`
`da85e9e8` and `zella_message_customer` `a5303149`, grants unchanged. The apply tool decoded the file's two `\u`
escapes, so the first apply (migration log `zella_message_caller_match`, 20261207181242) made `zella_message_customer`
`0fdaba66`; a separately approved exact fix (option A, rehearsed on an isolated copy; migration log
`zella_message_caller_match_exact_fix`, 20261207182148) made it the file's `a5303149`. A rollback attempt in between
timed out and took no effect (checked read only). Step 3's rollback was a working way back again after the fix; not
run. Step 4 is not started. Lesson: scan a file for `\u` escapes before applying it through the tool, and check the md5
of every function a file creates.
**What an operator does now: nothing for steps 1 and 2.** They are kept below as the record of the 7 Dec 2026 apply,
not as instructions: their allowed values are production's before it, and production's `zella_ai_voice` is now
`cf2dacc9` (#725's apply, card 725-2, on top), so step 1's check would fail against production today. Step 3's
rollback accepts only this file's own `zella_ai_voice` (`fa8c1422`, `6a0e0618` or `b91f68de`;
`sql/rollback/zella_message_caller_match_rollback.sql`), so while #725's `sql/zella_callback_customer.sql` sits on top it
refuses (`ROLLBACK_DRIFT`, changing nothing): that file's rollback goes first. Step 4 is still a separate, later step.

`sql/zella_message_caller_match.sql` changes two blocks of `zella_ai_voice` (the message
action's match and its callback), one block of `zella_resolve_duplicate` (the review's tasks close on every path) and
adds the server only function `zella_message_customer`. No edge function, workflow, web or voice
assistant change goes with it: the `take_message` tool keeps its fields. Each step needs the owner's approval on its
own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. **Done 7 Dec 2026 (card 725-1); the record, not to run now.** Read only, before applying: `select md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure));`
   must be `923639e65151324cdeb431e26367fea1` (production), `d1b0fa83bce646e586692ad4d95a442b` (after
   `sql/zella_tool_policy_shared.sql`) or `1e2176ba3a7f0d4f1b6fcadeba49e341` (after `sql/zella_emergency_alert_email.sql`),
   and `select md5(pg_get_functiondef('public.zella_resolve_duplicate(uuid,text)'::regprocedure));` must be
   `4fb68a46448421454f1c1b4482f3b4e1` (production).
   Any other value: stop and report (the file refuses anyway). If those two files are to be applied, apply them first.
2. **Done 7 Dec 2026 (card 725-1, then the exact fix); the record, not to run now.** Apply `sql/zella_message_caller_match.sql`. Verify: the same query returns `fa8c14221eccf54a589ad2b1e43dce8f`,
   `6a0e0618bb735d5b4645b212e7261f1f` or `b91f68de5f1669bb2678902c9db448a3` respectively, and
   `select md5(pg_get_functiondef('public.zella_message_customer(uuid,text,text,text)'::regprocedure));` returns
   `a5303149351791ef979a5895888dbe67`, and `zella_resolve_duplicate`'s returns `da85e9e8c0192121b255377403b98609`.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_message_caller_match_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses if any
   function changed since; brings back linking by the number alone). Leads and duplicate reviews it created stay for
   staff to resolve.
4. Later, a separate approved step (D-128 6a): `take_message` gets fields for a booking confirmation code, date, time
   and service; a matching confirmation code then counts as a detail. It changes the live assistant's tool, so it needs
   the AI evaluation set first (`AI-15`).
