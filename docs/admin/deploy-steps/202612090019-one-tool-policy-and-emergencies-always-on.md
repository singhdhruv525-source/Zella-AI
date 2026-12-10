## One tool policy and emergencies always on (owner decisions, 4 Dec 2026; pull request #235)

**Rebuilt on top of #678 and #725 (D-256, D-258): merged, not applied** (#733, merged 8 Dec 2026). Its earlier guards
(`zella_ai_voice` `923639e6`, `zella_create_callback` `f9221c13` or `d64861c5`) no longer match production after #678
and #725; the rebuild accepts production's `cf2dacc9` and `da0bf254` (step 2). **It cannot be deployed until the AI
evaluation set exists (`AI-15`, `AI-16`); none exists yet.**

The migration and the web app change together what the receptionist does and what the CRM promises, so the order keeps
the screens honest (UX-1, NN-11). Each step needs the owner's approval (`NN-4`), and the evaluation set runs before
step 2 (AI-15).

1. Deploy the web app (it can go first). Until the migration is applied, `zella_emergencies_always_on` doesn't exist:
   the receptionist settings keep showing the "Treat emergencies as urgent" switch and save it as today, and the
   settings summary says On or Off from it. Nothing about emergencies changes.
2. Apply `sql/zella_tool_policy_shared.sql`. From then on emergencies are always recorded and alerted; the screens ask
   the server, show "always urgent", and the editor stops writing `emergency_enabled` (a stored value is kept as it is).
   Screens already open update after a reload, or when their window comes back into view (they ask again at most every
   30 seconds; a window that comes back sooner asks once when the 30 seconds end); the editor also asks right before every save and writes the setting only if the server still uses it,
   so a screen opened before the migration never saves the old switch afterwards. An emergency never overrides a
   switched off "pass calls to a person" (owner decision D-81, 4 Dec 2026): it is recorded and alerted, and nobody is
   connected, also at the provider's destination check. With passing calls on and the business closed, an emergency
   still tries the on call person (owner decision D-83); if nobody answers, the email, the pop-up and the callback
   remain. If `sql/zella_transfer_numbers_us.sql` or `sql/zella_contact_window.sql` is to be applied too, apply it
   first: each refuses after this file.
   A draft saved in the minutes around this step can still carry an edited emergency flag; it is dormant while
   emergencies are always on, so check a draft staged then before publishing it ahead of a rollback.
   Production has #678 and #725 (D-256), so this file is rebuilt on top of them (owner decision D-258, 7 Dec 2026):
   exact pairs, `zella_ai_voice` `cf2dacc9` becomes `45d405b3` and `zella_create_callback` `da0bf254` becomes
   `9285ad0b` (`3a3e563f`, contact window's with #725, becomes `8786da22`), exactly the md5s #725 lists for this file
   under it, each checked after the edit. #678's and #725's rollbacks refuse while it sits on top; its own rollback
   puts back the version it found (archive md5 checked against its pair); a re-run over its own versions refuses
   (`VERSION_MISMATCH`) when an archived original is missing, changed or not the exact pair of the version found. It runs only at read committed, under the
   schema change lock. Contact window can go after this file only with #731 merged: #731's rebuilt
   `sql/zella_contact_window.sql` accepts `9285ad0b` and gives `8786da22`, the same text as this file on contact window's;
   main's contact window before #731 refuses `9285ad0b` (`VERSION_MISMATCH`). So merge #731 before applying contact
   window after this file; with contact window applied first (the order above), either merge order works. Tests: `tests/tool_policy_shared/after_caller_match.sh`. The AI evaluation set this step needs (AI-15, AI-16) does not
   exist yet in the repository (only knowledge test questions, `sql/zella_ai_eval_admin.sql`): this step waits for it.
   Verify: `select public.zella_emergencies_always_on();` returns true, and
   `select public.zella_tool_refusal(id, 'report_emergency') from public.businesses limit 5;` returns only nulls.
3. Rollback, if needed: `sql/rollback/zella_tool_policy_shared_rollback.sql`. While an emergency call is still in
   progress for a business whose old emergency setting is off, it stops with ROLLBACK_BLOCKED and changes nothing (the
   old destination check would honor that call's emergency marker); run it again once those calls have ended. It drops `zella_emergencies_always_on`,
   so the screens show the switch again and the business's stored setting decides again, matching what the server then
   does (open screens after a reload or when their window comes back into view). The web app can stay; no data needs
   changing either way.
