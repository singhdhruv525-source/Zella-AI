## Caller lead match guard (CodeRabbit finding, PR #241; 4 Dec 2026)

`sql/zella_caller_lead_match_guard.sql` changes one block of `zella_ai_tool` (the phone assistant's `update_caller`).
Nothing needs deploying with it. Needs the owner's approval (`NN-4`).

- It applies to production's `zella_ai_tool` or to PR #235's version (`sql/zella_tool_policy_shared.sql`). #235's file
  accepts only production's version, so if both go in, apply #235's file first, then this one. Applied the other way
  round, #235's file stops with VERSION_MISMATCH and nothing changes.
- Verify: `select md5(pg_get_functiondef('public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure));` returns
  `21a2b3204066d002304eb282cdccea10` (on production's version) or `6de80e5f1af8537c9192fdf2290735e2` (on #235's).
- Rollback if needed: `sql/rollback/zella_caller_lead_match_guard_rollback.sql` through `sql/rollback/run.sh`. Roll it back
  before rolling back #235's file.
