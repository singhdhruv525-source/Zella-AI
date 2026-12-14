## Call recording and transcripts follow the plan, with the approved opening (owner, 14 Dec 2026, D-294)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_recording_per_plan.sql` makes recording and transcripts follow each business's plan (Nova, Apex, Custom, or
Core with the "Call recordings and transcripts" add-on), off by default for sensitive industries, and speaks the
opening the owner approved with the receptionist's own name. Callers hear the recording wording counsel approved in the
call's language, English or Spanish, each exactly as saved; a business records only with saved wording for every
language its receptionist speaks (owner, 14 Dec 2026). Rows it writes: in `zella_function_archive` (migration
`zella_recording_per_plan`), the six replaced definitions and one note that it added the Spanish setting (the note only
when the setting was missing); in `platform_settings`, `recording_disclosure_text_es` = `""` when missing. It creates
the empty table `call_recording_optouts`. No business data is written. A caller who asks not to be recorded (owner, 14
Dec 2026, option a): while recording is on the receptionist gets a `do_not_record` tool; voice-rules marks the call it
verified and the database keeps nothing of that call. The voice path reads the opening and Vapi's settings from the database on every call. Two edge
functions are deployed after the migration (step 3): `owner-provision-business`, so the Recording policy panel can
save the Spanish wording, and `voice-rules`, which answers the `do_not_record` tool (until it is deployed the tool is
answered "not available", and nothing is marked).

**What changes the moment it is applied:** while `recording_legal_approved` is off (production today), no business
records, as now, and **no new call transcript is kept for any business**: each new call's transcript is replaced by
"Not kept. Call transcripts are off for this business." and no AI call summary is queued from it. The opening changes
for every business at once to the approved wording (without the recording sentence). Apply it together with, or just
before, the separate step that turns on the legal switch, if transcripts should keep flowing.

1. Before (read only): `select md5(pg_get_functiondef(p)) from unnest(array['public.zella_recording_effective(uuid)'::regprocedure, 'public.zella_call_greeting(uuid,text)'::regprocedure, 'public.zella_assistant_config(uuid)'::regprocedure, 'public.zella_recording_legal_set(uuid,boolean,text,text)'::regprocedure, 'public.zella_recording_setting_guard()'::regprocedure, 'public.zella_recording_policies(uuid)'::regprocedure]) p;`
   gives `104511e50db0dc4c549ce555d2578b74`, `8d458c39b5d6f69f5d51f1891a56cc8d`, `36ba71051bc6382c08e782d0a9754e20`,
   `675ef5b4b57a97652cdf55f2984fb2cb`, `6d3ebb3ae696080e27205a1f6d326e77`, `24008889cb73a40039aff433a86b53b8`;
   `select to_regclass('public.call_recording_optouts');` is null; and
   `select key from platform_settings where key = 'recording_disclosure_text_es';` returns no row. Back up: the file
   archives the six definitions itself (`zella_function_archive`, migration `zella_recording_per_plan`).
2. Apply at read committed. Verify: the same query gives `2cc00ed075753beeecaf4cd9bca80cfc`,
   `b4c0ae6fb53cb56800e53590264ac697`, `d6d47cd18bb7965063cd2d296c6b2acd`, `094b114e5a1eb19fc3e6c8e78b28b9e5`,
   `3afcbcb428b092af5bb5aab69bda972d`, `50ae7f5ab6a9ef4e3e2f7d388c0903bb`; the new
   `zella_recording_legal_set(uuid,boolean,text,text,text)` gives `ff70f890ec79a96c881ff477c73778a5` and
   `zella_recording_disclosure_gaps(uuid)` `6575eedaf3b92f89cfc76fa629c5c73f`, `zella_call_recording_optout(text,uuid)`
   `a0636a989a6335ca437b25d9d3265d9c` and `zella_recording_calls_trg()` `4e7fb6f672e171ab3b8ba0cff4d8551c`;
   `call_recording_optouts` exists and is empty; the Spanish setting query returns one
   row, value `""`; and
   `select tgname from pg_trigger where tgrelid = 'public.calls'::regclass and tgname = 'zella_calls_recording_plan';`
   returns one row. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612141400-zella_recording_per_plan.txt`, refresh `sql/live/production.fingerprint`
   read only.
3. Then deploy `owner-provision-business` (its `recording_legal_set` passes `disclosureEs` to the five argument
   function; deployed before the migration it would fail when the panel sends the Spanish wording) and `voice-rules`
   (`--no-verify-jwt`, as now; it answers `do_not_record` through `zella_call_recording_optout`). Each deploy needs the
   owner's approval. Proof after: a test call with recording on, asking not to be recorded, keeps no transcript or
   recording link (`calls.transcript` = "Not kept. The caller asked not to be recorded.").
4. Separately, only with the owner's own approval: turn on recording with
   `zella_recording_legal_set(<owner>, true, '<the English wording counsel approved>', '<the Spanish wording counsel approved>', <reason>)`
   (or Record legal approval on the Recording policy panel). English callers hear the English wording and Spanish
   callers the Spanish wording, each exactly as saved, so save the approved text itself. Without Spanish wording, no
   business whose receptionist speaks Spanish records; a business that speaks any other language never records.
5. Rollback if needed: `sql/rollback/zella_recording_per_plan_rollback.sql` restores the six functions exactly from the
   archive, drops the trigger and the eight new functions, drops `call_recording_optouts` only while it is empty (a
   caller's request is never deleted: kept, nothing reads it), and removes `recording_disclosure_text_es` only if the file
   added it and it is still empty (saved wording is kept, unread by anything that remains; it is also in `audit_logs`).
   Transcripts already replaced by the "Not kept" line stay replaced (nothing was kept to bring back). It refuses
   (`ROLLBACK_DRIFT`) if a definition changed since. Roll back the two edge functions first if they were deployed.
