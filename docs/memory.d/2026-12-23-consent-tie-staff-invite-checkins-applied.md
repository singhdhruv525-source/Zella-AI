# 23 Dec 2026: opt-outs win ties and survive merges, admin staff invites, one check-in per visit (owner approved, #728, #705, #285)

Eight database files went into production, rehearsed on main `854b818b7` merged with the #968 record. They were applied in this order:
1. `zella_consent_tie_opt_out` (#728), migration log 20261223174458.
2. `zella_consent_tie_callbacks` (#728), migration log 20261223174919.
3. `zella_merge_keeps_opt_out` (#728), pasted by the owner with no migration log row.
4. `zella_admin_staff_invite` (#705), pasted by the owner with no migration log row.
5. `zella_form_lead_merged_into` (#728), migration log 20261223175612.
6. `zella_admin_staff_invite_manage` (#705), migration log 20261223175712.
7. `zella_staff_joined_owners` (#705), migration log 20261223175735.
8. `zella_checkins_one_per_visit` (#285), migration log 20261223175859.

Files 4 and 5 went in the other way round from the deploy order. They are independent, and every check below was made against an isolated build that applied the files in this same order.

**Read only before:**
- 0 businesses with after-visit check-ins set to `all`.
- 0 pending check-ins.
- 0 duplicate open staff invitations.
- `calls_live`, `sms_live`, `email_live` and `auth_invite_emails_live` off.

**Read only after each file (public functions):**
1. 2276 `ca8e35aa`.
2. 2276 `ca8e35aa`.
3. and 4. Checked together, after both were pasted: 2287 `05bade25`.
5. 2287 `0cf340a9`.
6. 2289 `f22dbb15`.
7. 2289 `7dceec6d`.
8. 2292 `1fdfabd8`.

Each equalled the isolated build. At the end, the fingerprint is 256 groups and 8,647 items (`d0853816`), equal to the isolated build, and `tests/lib/live_check.sh` passes.

**Edge functions,** deployed by the owner from main `08628740a`:
- owner-provision-business v45.
- staff-invite v22.

All 58 deployed files equal main, compared by md5 (read only).

No switch changed. Admin invitation emails stay off with `auth_invite_emails_live`.

**Still to do:**
- `zella_merge_opt_out_backfill`: its own approval, after a backup of the consent rows.
- `zella_billing_stop_words` with `payment_stop_live`.
- The payment stack (#954 to #956), the Google stack, business-export (#258) and the #958 purge.
- The n8n content updates, kept unpublished.
- `zella_fk_delete_order` last.
