## Callbacks: at most 2 attempts (owner decision PL2, 5 Dec 2026, D-103)

`sql/zella_call_attempts_cap.sql` is built, not applied. It depends only on production (md5 checked). Each step needs
the owner's approval (`NN-4`).

**Data change approved (owner, 5 Dec 2026, `DB-5`):** on apply, saved callback settings, open callbacks and industry
defaults above 2 are set to 2, with the old values backed up for an exact rollback and one audit row per business.
The same approval also covers turning automatic AI calls off (`auto_call`) on open callbacks that have already used
all their attempts (the fourth count in step 2; owner decision D-195, 5 Dec 2026), backed up and audited the same way.
This approves that data change as part of applying the file. Applying the file itself still needs its own approval
(step 3).

1. Deploy `owner-provision-business` and the web app from this pull request: they offer 1 or 2 tries for missed-call
   and new-lead callbacks. An older app that still sends 3 keeps working after step 3 (3 is saved as 2).
2. Read only, before applying. Four counts, nothing else:
   ```sql
   select count(*) as call_automations_above_2 from public.automations
    where trigger_type in ('missed_call_follow_up', 'new_lead_callback') and jsonb_typeof(trigger_config -> 'max_attempts') = 'number'
      and (trigger_config ->> 'max_attempts')::numeric > 2;
   select count(*) as open_callbacks_above_2 from public.callbacks
    where max_attempts > 2 and status not in ('completed', 'cancelled', 'contacted', 'needs_review');
   select count(*) as waiting_for_a_third_try from public.callbacks
    where max_attempts > 2 and attempts >= 2 and auto_call
      and status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress');
   select count(*) as at_limit_with_ai_on from public.callbacks
    where auto_call and attempts >= max_attempts and max_attempts <= 2
      and status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress');
   ```
   The first two are set to 2 by step 3, each recorded for the rollback, with one audit row per business. The fourth
   (callbacks already at their limit with the AI still on, for example one staff reopened) get `auto_call` off in
   step 3, recorded the same way: staff call them, never a third AI call. The third
   must be zero: those callbacks were already promised a third try, and the claim doesn't read `max_attempts`, so the
   file refuses while any exist (`WAITING_FOR_A_THIRD_TRY`, nothing changes). AI callback calls aren't switched on
   today, so it is expected to be zero; otherwise staff close those first.
3. Apply `sql/zella_call_attempts_cap.sql`. Verify: the file's VERIFY lines, and the first, second and fourth counts above read 0.
4. Rollback if needed: `sql/rollback/zella_call_attempts_cap_rollback.sql` (refuses on drift, `ROLLBACK_DRIFT`; puts
   back every lowered value that still reads 2, and `auto_call` on a callback it turned off that is still open and
   off; the audit rows stay).

Step 3 also sets the industries' starting choice for these two automations to at most 2
(`industry_configurations.automation_defaults`, seeded with 3 for some industries by `sql/zella_industry_data.sql`, and
`industry_automation_defaults`), kept in `zella_call_attempts_cap_industry_backup` for the rollback: setup then offers
what the app offers (`BIZ-10`; `web/tests/industryDefaultsSeed.test.mjs` checks the two agree). Read only count:
`select count(*) from public.industry_configurations c, unnest(array['missed_call_follow_up', 'new_lead_callback']) t
where (c.automation_defaults #>> array[t, 'settings', 'max_attempts'])::numeric > 2;` (12 in a copy built from the
repository).
