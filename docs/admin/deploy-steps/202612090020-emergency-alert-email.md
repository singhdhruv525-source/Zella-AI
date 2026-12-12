## Emergency alert email (owner decisions, 4 Dec 2026; branch `claude/emergency-alert-email`)

**Rebuilt with #235 on top of #678 and #725 (D-256, D-258): merged, not applied** (#734, merged 8 Dec 2026). It needs
#235 (#733) applied first, so **it cannot be deployed until the AI evaluation set exists (`AI-15`, `AI-16`); none exists
yet.**

Needs #235 first: `sql/zella_tool_policy_shared.sql` must be applied (the file refuses otherwise), and #235 must be
merged before this pull request. Its own approval (`NN-4`). Production has #678 and #725 (D-256), so this file is
rebuilt on top of them (owner decision D-258, 7 Dec 2026): `zella_ai_voice` `45d405b3` (#235's with #678 and #725)
becomes `84dc18a8`, exactly the md5 #725 lists for this file under it, checked after the edit; its rollback puts back
the archived version it was made from, and #678's, #725's and #235's rollbacks refuse while it sits on top. Tests:
`tests/emergency_alert_email/after_caller_match.sh`.

1. Deploy the `platform-emails` edge function with the new N2 email (it still writes every other notification as N1).
   Until step 2 the claim names no N2, so emergencies keep going out as N1 and nothing changes. The worker writes N1
   whenever the claim doesn't name N2 with its time, so after a rollback of step 2 emergencies are still emailed, and
   a copy an earlier worker already queued as N1 is never sent again as N2.
2. Apply `sql/zella_emergency_alert_email.sql`. If `sql/zella_business_clock.sql` is to be applied too, apply it first:
   it refuses after this file. From then on each emergency is emailed to the owners and admins (always; no preference
   stops it), as a dry run while `email_live` is off. Verify: `select public.zella_emergency_email_facts(id, null, now(),
   null, null) from public.businesses limit 1;` returns a time with the zone named (the function takes the business,
   call, time, notification and person; `tests/emergency_alert_email/run.sh` runs this query as written).
3. Deploy the web app (the call view's "Emergency email" section and the link that opens a call). Before step 2 the
   section shows nothing.
4. Rollback, if needed: `sql/rollback/zella_emergency_alert_email_rollback.sql`, before #235's rollback. The web app
   and the edge function can stay.
