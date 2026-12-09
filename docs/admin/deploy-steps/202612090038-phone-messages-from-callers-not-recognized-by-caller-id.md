## Phone messages from callers not recognized by caller ID (owner decision D-128, 5 Dec 2026)

`sql/zella_message_caller_match.sql` is built, not applied. It changes two blocks of `zella_ai_voice` (the message
action's match and its callback), one block of `zella_resolve_duplicate` (the review's tasks close on every path) and
adds the server only function `zella_message_customer`. No edge function, workflow, web or voice
assistant change goes with it: the `take_message` tool keeps its fields. Each step needs the owner's approval on its
own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: `select md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure));`
   must be `923639e65151324cdeb431e26367fea1` (production), `d1b0fa83bce646e586692ad4d95a442b` (after
   `sql/zella_tool_policy_shared.sql`) or `1e2176ba3a7f0d4f1b6fcadeba49e341` (after `sql/zella_emergency_alert_email.sql`),
   and `select md5(pg_get_functiondef('public.zella_resolve_duplicate(uuid,text)'::regprocedure));` must be
   `4fb68a46448421454f1c1b4482f3b4e1` (production).
   Any other value: stop and report (the file refuses anyway). If those two files are to be applied, apply them first.
2. Apply `sql/zella_message_caller_match.sql`. Verify: the same query returns `fa8c14221eccf54a589ad2b1e43dce8f`,
   `6a0e0618bb735d5b4645b212e7261f1f` or `b91f68de5f1669bb2678902c9db448a3` respectively, and
   `select md5(pg_get_functiondef('public.zella_message_customer(uuid,text,text,text)'::regprocedure));` returns
   `a5303149351791ef979a5895888dbe67`, and `zella_resolve_duplicate`'s returns `da85e9e8c0192121b255377403b98609`.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_message_caller_match_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses if any
   function changed since; brings back linking by the number alone). Leads and duplicate reviews it created stay for
   staff to resolve.
4. Later, a separate approved step (D-128 6a): `take_message` gets fields for a booking confirmation code, date, time
   and service; a matching confirmation code then counts as a detail. It changes the live assistant's tool, so it needs
   the AI evaluation set first (`AI-15`).
