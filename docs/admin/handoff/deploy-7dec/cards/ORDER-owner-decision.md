# Card ORDER: owner decision on deploy order

Fact (tested on the isolated copy today): once #678 is applied, these merged-but-not-applied files refuse
(VERSION_MISMATCH, changing nothing) until rebuilt on top of it:
- sql/zella_tool_policy_shared.sql (#235: emergencies always on)
- sql/zella_emergency_alert_email.sql
#725 then also blocks sql/zella_contact_window.sql's version of zella_create_callback (contact_window already cannot
apply today: it needs earlier files first). Per its DEPLOY_ORDER, #727 would likewise block later applies of
zella_live_switches.sql, zella_contact_window.sql and zella_texting_sender.sql (zella_prepare_sms).
DEPLOY_ORDER says #678 and #725 go AFTER those files "for whichever of them go in".

Options:
A. Ship #678 + #725 now (closes the D-128 cross-customer hole). Later, #235 and the emergency email file each need a
   reviewed rebuild PR on the new versions before they can go in.
B. Ship the earlier chain first (live switches, contact window, tool policy, emergency email: each its own approval),
   then #678 and #725. More steps before the fix lands; no rebuilds.
C. Ship #235 and the emergency email file first, then #678 and #725. Tested on the isolated copy today: the four apply
   in that order. #235 changes the live receptionist's tools, so it needs the AI evaluation set first (AI-15).
Recommendation: C if the owner wants #235 soon anyway (no rebuild, two extra approved steps); otherwise A.
Note: production has 0 callbacks and 5 calls today, so the hole has no live exposure right now.

## Owner decision D-256 (relayed 7 Dec 2026): option A
#678, then #725 now. sql/zella_tool_policy_shared.sql (#235) and sql/zella_emergency_alert_email.sql get rebuilt on
top of #678 later, each in its own reviewed PR, before they can be applied. Planning decision only: every production
step still needs its own approval.
