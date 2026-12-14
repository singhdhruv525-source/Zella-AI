## Call recording and transcripts follow the plan, with the approved opening (owner, 14 Dec 2026, D-294)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_recording_per_plan.sql` makes recording and transcripts follow each business's plan (Nova, Apex, Custom, or
Core with the "Call recordings and transcripts" add-on), off by default for sensitive industries, and speaks the
opening the owner approved with the receptionist's own name. No row is written. No edge function deploy is needed: the
voice path reads the opening and Vapi's settings from the database on every call.

**What changes the moment it is applied:** while `recording_legal_approved` is off (production today), no business
records, as now, and **no new call transcript is kept for any business**: each new call's transcript is replaced by
"Not kept. Call transcripts are off for this business." and no AI call summary is queued from it. The opening changes
for every business at once to the approved wording (without the recording sentence). Apply it together with, or just
before, the separate step that turns on the legal switch, if transcripts should keep flowing.

1. Before (read only): `select md5(pg_get_functiondef(p)) from unnest(array['public.zella_recording_effective(uuid)'::regprocedure, 'public.zella_call_greeting(uuid,text)'::regprocedure, 'public.zella_assistant_config(uuid)'::regprocedure, 'public.zella_recording_legal_set(uuid,boolean,text,text)'::regprocedure]) p;`
   gives `104511e50db0dc4c549ce555d2578b74`, `8d458c39b5d6f69f5d51f1891a56cc8d`, `36ba71051bc6382c08e782d0a9754e20`,
   `675ef5b4b57a97652cdf55f2984fb2cb`. Back up: the file archives the four definitions itself
   (`zella_function_archive`, migration `zella_recording_per_plan`).
2. Apply at read committed. Verify: the same query gives `301092cc78be9856604ba2f2da3b03c8`,
   `495570834fea297ad585328c024c2782`, `7de86d2928777381c5bc9f4758229541`, `9d746ff5753567ebbbbe39e5f7f7f014`; and
   `select tgname from pg_trigger where tgrelid = 'public.calls'::regclass and tgname = 'zella_calls_recording_plan';`
   returns one row. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612141400-zella_recording_per_plan.txt`, refresh `sql/live/production.fingerprint`
   read only.
3. Separately, only with the owner's own approval: turn on recording with
   `zella_recording_legal_set(<owner>, true, '<the wording counsel approved>', <reason>)`. Callers hear that wording
   exactly as saved, in every language (English and Spanish included), so save the approved text itself.
4. Rollback if needed: `sql/rollback/zella_recording_per_plan_rollback.sql` restores the four functions exactly from the
   archive, drops the trigger and the five new functions. Transcripts already replaced by the "Not kept" line stay
   replaced (nothing was kept to bring back). It refuses (`ROLLBACK_DRIFT`) if a definition changed since.
