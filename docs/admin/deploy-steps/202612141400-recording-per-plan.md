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
verified and Zella Voice keeps nothing of that call (no transcript, recording link or AI summary; the call's
summary is replaced by "Not kept. The caller asked not to be recorded."). It also (owner, 14 Dec 2026): tells the receptionist of an English
and Spanish business to say the Spanish opening, with the Spanish recording wording while recording is on, when a
caller switches to Spanish part way, and the receptionist of a Spanish first business that also speaks English to say
the English opening when a caller switches to English (the first message is always in the business's primary language: Vapi fixes it
before the caller speaks); keeps nothing of an inbound call that ended before its opening finished (its words at 2
words a second); and queues Vapi's own copy of both kinds of call for deletion straight away (deleted only once
`vapi_deletion_live` is on; until then Vapi's copy stays at Vapi) on the existing
`provider_deletions` queue, with two new reasons (`caller_opt_out`, `opening_not_finished`; the check constraint is
replaced). Nothing is sent to Vapi while `vapi_deletion_live` is off (production today): the queued rows wait. The voice path reads the opening and Vapi's settings from the database on every call. Two edge
functions are deployed after the migration (step 3): `owner-provision-business`, so the Recording policy panel can
save the Spanish wording, and `voice-rules`, which answers the `do_not_record` tool (until it is deployed the tool is
answered "not available", and nothing is marked).

**What changes the moment it is applied:** while `recording_legal_approved` or `vapi_deletion_live` is off (both off in
production today; owner, 15 Dec 2026, D-304: nothing records until Zella Voice deletes Vapi's copy, and turning a
business's recording on is refused then with `RECORDING_NEEDS_PROVIDER_DELETION`), no business records, as now, and **no new call transcript is kept for any business**: each new call's transcript is replaced by
"Not kept. Call transcripts are off for this business." and no AI call summary is queued from it. The opening changes
at once to the approved wording (without the recording sentence) for every English or Spanish business with no saved
greeting of its own (the language list's default opening counts as none). A business with a saved greeting keeps its
own words: any recording line in it is removed, the AI sentence is added when missing, and the recording sentence
counsel approved is added only while recording is on (`zella_call_greeting`). Apply it together with, or just
before, the separate step that turns on the legal switch, if transcripts should keep flowing.

1. Before (read only): `select md5(pg_get_functiondef(p)) from unnest(array['public.zella_recording_effective(uuid)'::regprocedure, 'public.zella_call_greeting(uuid,text)'::regprocedure, 'public.zella_assistant_config(uuid)'::regprocedure, 'public.zella_recording_legal_set(uuid,boolean,text,text)'::regprocedure, 'public.zella_recording_setting_guard()'::regprocedure, 'public.zella_recording_policies(uuid)'::regprocedure]) p;`
   gives `104511e50db0dc4c549ce555d2578b74`, `8d458c39b5d6f69f5d51f1891a56cc8d`, `36ba71051bc6382c08e782d0a9754e20`,
   `675ef5b4b57a97652cdf55f2984fb2cb`, `6d3ebb3ae696080e27205a1f6d326e77`, `24008889cb73a40039aff433a86b53b8`;
   `select to_regclass('public.call_recording_optouts');` is null;
   `select pg_get_constraintdef(oid) from pg_constraint where conname = 'provider_deletions_reason_check';` gives
   `CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text])))`; and
   `select key from platform_settings where key = 'recording_disclosure_text_es';` returns no row. Back up: the file
   archives the six definitions itself (`zella_function_archive`, migration `zella_recording_per_plan`).
2. Apply at read committed. Verify: the same query gives `58b136f8baa392fd5a55ec05799a18c5`,
   `a399adfa1e2d372fa90c24fc6f05abe5`, `8855b416528f1a50618d982fb5ac77cf`, `094b114e5a1eb19fc3e6c8e78b28b9e5`,
   `3afcbcb428b092af5bb5aab69bda972d`, `50ae7f5ab6a9ef4e3e2f7d388c0903bb`; the new
   `zella_recording_legal_set(uuid,boolean,text,text,text)` gives `ff70f890ec79a96c881ff477c73778a5` and
   `zella_recording_disclosure_gaps(uuid)` `f4fa65d7d779f640d2515b75a22000fc`, `zella_call_recording_optout(text,uuid)`
   `6c083b13cf61ae106a2b3e6e8936791c`, `zella_recording_calls_trg()` `127fd72e7030df7ca0493b7fe4a71399`,
   `zella_call_opening(uuid,text)` `6383b035ae4c5f70ff51bd9b8f321bb8`, `zella_language_switch_prompt(uuid)`
   `4cbb01ee41001b7d6ba6e51be57d8a31`, `zella_opening_seconds(uuid)` `0e7ce7094c391d75f82742c4a384b3e6`,
   `zella_recording_provider_deletion_guard()` `8117b0f92255192e514ef807fcddf740` (and its trigger on
   `business_recording_policies`) and `zella_recording_optout_neutralize(uuid)` `e16490ec1825bf42a8bc6c8e04bc68f8`;
   `call_recording_optouts` exists and is empty; the reason check adds `'caller_opt_out'::text,
   'opening_not_finished'::text`; the Spanish setting query returns one
   row, value `""`; and
   `select tgname from pg_trigger where tgrelid = 'public.calls'::regclass and tgname = 'zella_calls_recording_plan';`
   returns one row. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612141400-zella_recording_per_plan.txt`, refresh `sql/live/production.fingerprint`
   read only.
3. Then deploy `owner-provision-business` (its `recording_legal_set` passes `disclosureEs` to the five argument
   function; deployed before the migration it would fail when the panel sends the Spanish wording) and `voice-rules`
   (`--no-verify-jwt`, as now; it answers `do_not_record` through `zella_call_recording_optout`). Each deploy needs the
   owner's approval. Proof after: a test call with recording on, asking not to be recorded, keeps no transcript or
   recording link (`calls.transcript` = "Not kept. The caller asked not to be recorded.") and has a `provider_deletions`
   row with reason `caller_opt_out`, status `queued` (sent only once the owner turns `vapi_deletion_live` on, a separate
   approval); a test call hung up during the opening keeps nothing and is queued with `opening_not_finished`; on an
   English and Spanish business, switching to Spanish part way gets the Spanish opening and the rest in Spanish, and
   on a Spanish first business, switching to English gets the English opening and the rest in English. Only a
   real call proves these; the isolated tests prove the database side.
4. Separately, only with the owner's own approval: turn on recording with
   `zella_recording_legal_set(<owner>, true, '<the English wording counsel approved>', '<the Spanish wording counsel approved>', <reason>)`
   (or Record legal approval on the Recording policy panel). English callers hear the English wording and Spanish
   callers the Spanish wording, each exactly as saved, so save the approved text itself. Without Spanish wording, no
   business whose receptionist speaks Spanish records; a business that speaks any other language never records.
5. Rollback if needed: `sql/rollback/zella_recording_per_plan_rollback.sql` restores the six functions exactly from the
   archive, drops the trigger and the eleven new functions, puts the deletion reason check back exactly (kept while a
   queued deletion uses one of the two new reasons: a deletion is never dropped), drops `call_recording_optouts` only while it is empty (a
   caller's request is never deleted: kept, nothing reads it), and removes `recording_disclosure_text_es` only if the file
   added it and it is still empty (saved wording is kept, unread by anything that remains; it is also in `audit_logs`).
   Transcripts already replaced by the "Not kept" line stay replaced (nothing was kept to bring back). It refuses
   (`ROLLBACK_DRIFT`) if a definition changed since. Roll back the two edge functions first if they were deployed.
