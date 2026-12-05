# Post-merge review: changes CodeRabbit did not review (5 Dec 2026)

Reviewed against origin/main bcc1d044 (merge of #247). Scope per PR: the PR's own non-merge commits after the last
CodeRabbit review, plus the conflict resolution of each merge in that range (`git show --remerge-diff`, and a script
that checks every line added by either side is still in the merge result unless the other side deliberately removed
it). Commits that came in from main or from another PR's branch were not re-reviewed here.

## Correction to the starting table (confirmed with `gh api pulls/{n}/reviews` and `pulls/{n}`)

All 10 merged heads match the table. #237's last CodeRabbit review is at its head 47130c54, so it was skipped.

For 5 PRs, the "last reviewed" commit in the table is a CodeRabbit review event with an empty body. Each is only a reply
in an existing comment thread, anchored to an older commit, not a review of new code. The last full review (body
"Actionable comments ...") is earlier, so I reviewed from there:

| PR | Table said | Last full CodeRabbit review | Extra commits that came into scope |
|---|---|---|---|
| #248 | 290e99b0 | 0fbd442c (review 6194577110) | 6de55a20, 6e00fe60, merges 6dfa684e, 290e99b0 |
| #231 | 8bba9bd9 | 6003c02b (6191911547) | 8bba9bd9 |
| #246 | 519592c4 | c1a8916f (6195592324) | 519592c4 |
| #240 | f415d584 | eb5e256d (6195833250) | fd1e5de4, f415d584 |
| #247 | c2d6c0a5 | 748737ab (6194759454) | 468d19fd, b873cfdf, 0fda7adb, e2c9178d, merges 03072191, e97b83b4, 9457bdb9, c2d6c0a5 |

The other four table entries (#239 16640a38, #235 6132280b, #249 a463f24e, #230 b684e82b) are full reviews.

## Per PR

### #239 Invitation resend authorization (16640a38..84124d09)
Commits: 84124d09 (test only). No merges in range.
- **Medium, broken test on main.** `tests/security_fixes/invitation_resend_authorization.sh:187` applies
  date cosmetics' prerequisites without `zella_admin_access_safety` and `zella_live_switches`. Since #237 merged
  (08:02, after #239), `sql/zella_contact_window.sql` refuses without live switches. On main the test passes 3 checks
  and then fails (exit 3) with `VERSION_MISMATCH: zella_message_only is missing (apply sql/zella_live_switches.sql
  first)`. It is the only test that applies contact window without live switches (grep). This is an interaction
  between the two merges, not a defect in 84124d09 itself. **Fixed in #293** (10 passed, 0 failed after).
- 84124d09 itself: clean. The test claims its database by creating it before arming the drop, as intended.

### #235 One tool policy (6132280b..9288b99c)
Commits: 46e1d123; merge 9288b99c (DEPLOY_ORDER conflict: both sections kept, no lines lost).
- Clean. ROLLBACK_BLOCKED check, `zella_create_callback` emergency-keeping patch (production's and contact window's
  versions), and "never write attempted over connected/failed" are correct and tested.
- Low (not fixed): the ROLLBACK_BLOCKED count is a point-in-time check with no lock, so an emergency call that starts
  between the check and the commit is not seen. Acceptable for an owner-run rollback; noted only.
- md5 chain: zella_ai_voice d1b0fa83 is accepted by `sql/zella_emergency_alert_email.sql` on main; contact window's
  `zella_create_callback` d64861c5 is accepted, giving dc595ffe, and the rollback restores it (checked in the combined
  chain run below).

### #248 Emergency alert email (0fbd442c..7bb68efd)
Commits: 6de55a20, 6e00fe60, 24bf1c2d, 9251d5b8; merges 6dfa684e, 290e99b0, dfe691c8, 5168ac80, 7bb68efd.
- **Medium, wrong Verify query in the deploy steps.** `docs/admin/DEPLOY_ORDER.md:455` tells the person applying the
  file to run `select public.zella_emergency_email_facts(id, null, now()) from public.businesses limit 1;`. 6de55a20
  changed the function to 5 arguments, so this fails after a correct apply: `ERROR: function
  public.zella_emergency_email_facts(uuid, unknown, timestamp with time zone) does not exist` (reproduced on the
  isolated server). **Fixed in #294** (the test now runs the documented query as written; 9 passed).
- Code: clean. The N1/N2 cutover (claim names N1 when that person's N1 copy is already queued; worker writes N1 unless
  the claim names N2 with its time), the call view counting N1 and N2 copies, and "Waiting" winning over every other
  label are correct. `EmergencyEmail` now reloads on `[call, isEmergency]`; `call` is the `useLoad` state object, so it
  changes only on a real reload (no loop).
- Merges: the PRODUCT "Reports emergencies" row in 290e99b0 dropped "an emergency is always recorded, the owners alerted
  and an urgent callback created, whatever the business set". That sentence came back through main in 1de69d0f ("How the
  server enforces it"). Final text on main is complete. All other conflict resolutions kept both sides.

### #249 Phone call card (a463f24e..a1dab4cf)
Commits: 55a749f6, 3e362a9e, f43ff6a5, a1dab4cf; merge 1de69d0f (PRODUCT row: both sides kept).
- Clean. `dialogBoxFocus` focuses the dialog box (tabIndex -1 on both `.ba-modal` and the sheet), `trapTab` sends Tab
  from the box to the first control, and the `.ba-modal:focus` outline removal only affects the box. The 48px pinned
  Call back uses `--zella-tap-primary`.
- Not run: `tests/browser/phone-call-card.cjs` (needs the local app stand-in). Unit test `dialogInitialFocus` 3/3.

### #230 Onboarding pack 90 days (b684e82b..3bf982fd)
Commits: 4791696c, a9b14441, d563bb2a, b7999a0a, 4af31c04, 0b89838b; merges 41671baa, 1e65c9ac, 2449f6e7, 3bf982fd
(DEPLOY_ORDER and SCHEMA_STATUS: both sides kept, newer wording chosen where both edited the row).
- Low (not fixed, needs an owner decision): `sql/zella_onboarding_pack_90_days.sql` and its rollback take the billing
  chain lock but do not refuse non read committed transactions. Under repeatable read the snapshot is taken by the lock
  statement itself, before it waits, so the archive read after the lock could be stale. The same is true of every
  billing chain file from #233 (none checks isolation), so fixing one file alone would be inconsistent. psql defaults
  to read committed, so normal runs are not affected.
- Otherwise clean: carry-over required, saved original rebuilt exactly, md5s chain (37/37 and 3/3 on main).
- MEMORY.md claims checked: the 24-hour pack refund rule is in PAYMENTS_ARCHITECTURE.md and marked not built.

### #231 Erased notes clean up (6003c02b..f70bc998)
Commits: 8bba9bd9, bdf6d641; merges 84c5a378, a94e6068, 00257e55, 37b58149, f70bc998 (no lines lost; 84c5a378 also
rewords two DEPLOY_ORDER steps while resolving, accurately).
- Clean. The confirmation now hashes id, business and md5 of each note, recomputed from the locked rows; the dry run
  takes counts and confirmation from one snapshot; the documented backup query returns the same confirmation. 35/35.

### #246 Staff text dry run (c1a8916f..da8c5a30)
Commits: 519592c4; merges 4f79f6b9, da8c5a30 (MEMORY: clean).
- Clean. Old emergencies are skipped (`emergency_not_texted`), not dry runs; the dispatcher records waiting alerts while
  texting is off, in a sub-block that raises one grouped alert on failure. Read committed check and schema lock present.
  The order with `sql/zella_event_dispatch.sql` (that file first) holds: event_dispatch leaves the dispatcher unchanged,
  then this file applies (combined run below). 8/8.

### #240 Serialize live switch approvals (eb5e256d..22d94c9f)
Commits: fd1e5de4, f415d584; merges 6a769123, 22d94c9f (SCHEMA_STATUS live switches row: both sides merged into one).
- Clean. The decision takes a share lock on the actor's own admin row and re-checks them before the switch lock, so a
  switch off is not held up. Lock order (admin row, then switch) matches the deactivation path. 123/123 and 86/86.

### #247 Two equal owners (748737ab..73dedd4d)
Commits: 468d19fd, b873cfdf, 0fda7adb, e2c9178d, 432b0dd9; merges 03072191, e97b83b4, 9457bdb9, c2d6c0a5, a3301a64,
5451a5ba, 3a381b26, c7d2bbe3, 73dedd4d (no lines lost; c7d2bbe3 reorders the DEPLOY_ORDER and ARCHITECTURE sections,
nothing dropped).
- Clean on correctness: purge approval paths (fresh, confirmed own yes, second place afresh) all end approved and match
  the executor and the rollback's ROLLBACK_ONE_APPROVAL_RUN check; owner_change confirmation re-checked after the lock;
  rollback refuses with no owner role (seen in the combined run on an empty database, as designed). 100/100, 41/41.
- Nit (not fixed): `web/src/UsersAccess.css:53` uses `min-height: 44px` instead of `var(--zella-tap-min)` (UX-13). The
  same raw value is used in other admin CSS files.
- `accessDecideNotice`: "applied" with a sessions warning shows tone "warn"; unknown answers are not shown as rejected.

## md5 chain on current main (combined run, isolated database zpmr_chain)
Applied in DEPLOY_ORDER order, all succeeded: admin_access_safety, live_switches, platform_approvers,
partner_equal_owner, partner_equal_owner_pending, customer_timezone, reminder_times, usage_month, contact_window,
business_clock, ai_dates, transfer_numbers_us, tool_policy_shared, emergency_alert_email, event_dispatch,
staff_sms_dry_run, stripe_embedded_checkout, rollover_minutes_cap, erase_customer_resolution_note,
customer_erasure_hold, erased_notes_cleanup, date_cosmetics, invitation_resend_authorization. Then every one rolled back,
newest first, with no refusal (after adding an owner admin row, which a real database has).
Not in the combined run: the rest of the billing chain (needs the locations and Stripe chains first);
`tests/onboarding_pack_90_days/run.sh` covers that chain on main (37/37).

## Other observations (outside the unreviewed delta or process)
- REL-11: 23 of the 26 reviewed commits end with a trailer that names an AI model. History can't be changed without a
  force push (not allowed); noted for the owner.
- Pre-existing, not in the unreviewed delta: `sql/zella_tool_policy_shared.sql`, `sql/zella_emergency_alert_email.sql`,
  `sql/zella_platform_approvers.sql`, `sql/zella_erased_notes_cleanup.sql` and their rollbacks don't have the read
  committed check or the `zella_schema_change` lock that DEPLOY_ORDER's "One schema change at a time" convention asks
  for. They were like this at the reviewed commits too. Worth a follow-up PR if the owner wants the convention applied
  to them.
- `tests/tool_policy_shared/run.sh` and `tests/emergency_alert_email/run.sh` arm their drop trap after building a
  `$$`-named database rather than creating it first (the #239 pattern). Low risk with per-process names.

## Tests run (isolated server, socket /var/lib/postgresql/zella-sec, port 55433, own template zpmr_tpl)
tool_policy_shared 6/6; emergency_alert_email 8/8; onboarding_pack_90_days 37/37 + target guard 3/3;
erased_notes_cleanup 35/35; staff_sms_dry_run 8/8; platform_approvers 123/123; live_switches 86/86;
partner_equal_owner 100/100; partner pending 41/41; invitation_resend_authorization FAILED on main (3 then exit 3),
10/10 with #293; invitation target guard 3/3; messaging_safety_order 82/82.
Web unit: emergencyEmailState 9, secondPerson 1, dialogInitialFocus 3, purgeRuns 5, adminAccess 6, usersAccessTargets 1
(all pass). Deno: platform-emails 19/19, owner-provision-business 341/341.
Not run: browser tests (emergency-email, phone-call-card, partner-owner), full `tests/security/run.sh` (fixed database
names shared with other sessions), lint/build.
