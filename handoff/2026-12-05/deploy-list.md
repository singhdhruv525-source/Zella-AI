# Zella Voice: things to deploy (after PRs merge; each needs the owner's own approval, NN-4)

Order follows docs/admin/DEPLOY_ORDER.md. Nothing here is done until the owner approves that exact step.

## Live switches / deploys already built
1. Website reader: deploy the new `website-fetch` edge function, then turn on `website_crawl_live` for one business first.

## Migrations built, not applied (apply after their PR merges, in DEPLOY_ORDER order)
- #238 callback scheduling edit: MERGED 4 Dec 2026, ready to apply (`sql/zella_callback_scheduling_edit.sql`)
- #239 invite resend: MERGED 5 Dec 2026 (main c46518f1), ready to apply (`sql/zella_invitation_resend_authorization.sql`; `sql/zella_date_cosmetics.sql` first if it goes out). Never in the same window as the invitation-limits files (`sql/zella_invitation_limits.sql` and its rollback)
- #235 one tool policy: MERGED 5 Dec 2026 (9288b99c), ready to apply. Needs `zella_transfer_numbers_us.sql` AND `zella_contact_window.sql` applied first (its callback patch refuses after); AI eval set must pass first (AI-15). Rollback waits while an emergency call is in progress. → #248 emergency email MERGED 5 Dec 2026, apply after #235
- #240 live switch approvals MERGED 5 Dec → #247 two equal owners MERGED 5 Dec
- #246 MERGED 5 Dec: staff SMS dry run (after `zella_event_dispatch.sql`; stop Staff Texts first if texting is on)
- #230 90-day pack (MERGED 5 Dec; apply only after zella_pack_90_days.sql), #231 erased notes cleanup (MERGED 5 Dec), #237 messaging safety (MERGED 5 Dec)
- #278 one callback per refused transfer (after #235; rollback newest first)
- #277 texting registration emails M9/M10: apply `zella_texting_registration.sql` first, then `zella_email_texting_registration.sql`
- #227 plan step guard (billing chain step 9a)
- Security drafts: #252, #253, #255, #256, #257, #258, #260, #261, #262 (after #235), #263 → #266, #264 (migration, then owner-provision-business, then web)
- Google sign-in (#265 plan, 4 build PRs), keep `reviews_live` off until done. PR 1 database = #267. PR 2 edge function = #268; owner-only steps: Google Cloud OAuth client + redirect URI, Business Profile API access, Google verification, secrets GOOGLE_PROFILE_CLIENT_ID / _SECRET, deploy only `google-profile` after #267 applied; first real call checks Google's response format. PR 3 worker = #270: update live Review Replies workflow with only these changes, pick credential "Zella Google profile client" on Get fetch token / Get post token, remove old shared Google OAuth2 credential, apply `zella_review_post_result_brand.sql` (n8n/GO-LIVE.md). Ship PR 4 (Reviews page) with or right after #267's migration (old form errors in between). Mailbox migration order noted in DEPLOY_ORDER. Approved replies on old typed-in links expire 7 days after apply (pre-apply check counts them).

## Before applying (read-only checks in DEPLOY_ORDER)
- #255 self-assigned private records count; #264 presets that lost private flags; #260 invited owner seats with no invitation
