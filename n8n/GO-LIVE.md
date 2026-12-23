<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:81594dd31177445e08eb9279d32bc80245f0f61a938fc6d7bee7c7040d8dc86a -->

<!-- coderabbit-ai-generated-section:v1:9f75135fbbc01ef71db7dc8b3e5120925396219c87468e46f1e629fc761a8358 -->

# Zella Voice go-live checklist (kept up to date as automations are built)

Nothing below has been done yet on purpose: all n8n workflows are unpublished and the timers are paused until testing.

## Database (Supabase)
1. Run `sql/zella_engine_health.sql` and `sql/zella_calendar_sync.sql`, `sql/zella_phone_numbers.sql` and `sql/zella_assignment.sql` and `sql/zella_customer_requests.sql` (already applied), then re-run `sql/zella_dispatcher.sql` once (adds the outbound-calls and knowledge lanes, the stuck-call sweep and the engine health check, and restarts the timers).
2. Store the n8n secret in Vault (`zella_n8n_secret`), as described at the end of the dispatcher file.
3. Store the Resend webhook key: `select vault.create_secret('<long random value>', 'zella_resend_webhook_key');`
4. Set `app_base_url` (your web address) so reschedule, waitlist and marketing email unsubscribe links appear in messages. Marketing email also requires the person to have opted in.
5. Switch live flags only when each provider is ready: `sms_live`, `email_live`, `calls_live`, `knowledge_ai_live`, `calendar_sync_live`.
6. Run `sql/zella_security_hardening.sql` if not done; turn on leaked-password protection.

## Web app and functions
7. Deploy the edge function `reschedule-appointment` and the web app (pages `/r/<code>` and `/w/<code>`); redeploy `owner-provision-business`.

## Providers (keys go on the n8n boxes by hand, never in chat)
8. Telnyx: account, number, 10DLC registration (can take days), key on the "Send via Telnyx" box.
9. Resend: verify the sending domain, key on the "Send via Resend" boxes, add the webhook `https://<n8n>/webhook/zella/resend?key=<value>` (delivered, bounced, complained).
10. Vapi: account, assistant, phone number; ids into `vapi_assistant_id` and `vapi_phone_number_id`; key on the "Start Vapi call" box.
    - Server URLs (with header `X-Zella-Secret`): end-of-call reports to `/webhook/zella/vapi` (end-of-call-report only); tools to `/webhook/zella/vapi-tools` (`report_unanswered_question` with `question`; `log_customer_request` with `kind` = complaint, correction, data_access or data_deletion, and `summary`) and `/webhook/zella/vapi-booking` (`check_availability`, `book_appointment`, `find_my_appointments`, `reschedule_appointment`, `cancel_appointment`; add the boolean `confirmed` to book, reschedule and cancel, which are refused until the caller has said yes).
    - Register each business's number so tools find the business: `select zella_register_phone_number('<business id>', '+1XXXXXXXXXX', '<Vapi phone number id>', 'Main line');` (service role; the number must belong to only one business). Without a registered number, an existing trusted call must establish the business; a business ID in call settings alone is refused.
11. Anthropic key on the "Ask AI" box in the Knowledge workflow. Done 26 Nov 2026: the "Anthropic" credential is on "Ask AI" in Knowledge, Spam Response, Review Replies and Call Intelligence (all still unpublished; the AI switches stay off).
12. Google Calendar: create a Google Cloud project, turn on the Calendar API, set up the consent screen (calendar scope), create an OAuth client. Create an n8n **Custom Auth** credential named `Zella Google calendar client` with JSON `{"body":{"client_id":"<Google client ID>","client_secret":"<Google client secret>"}}`; select it on both "Get Google token" and "Get pull token" in Calendar Sync. Create `Zella Microsoft calendar client` with the same body fields using the Microsoft Entra app registration client ID and secret, and select it on both "Get Microsoft token" and "Get Microsoft pull token". Never paste client credentials into node parameters or exported JSON. Each business is then connected with `zella_calendar_connect(...)` (a "Connect Google Calendar" button in the app is not built yet).

12a. The business's own mailbox (architecture §14.4): in Google Cloud, turn on the Gmail API and add the `gmail.send` scope to the consent screen (Google's app verification is needed for that scope before outside businesses can use it); in Microsoft Entra, an app registration with the delegated `Mail.Send` permission. Redirect address for both: the business-email function's own address (`.../functions/v1/business-email`, or `MAILBOX_REDIRECT_URL`). Edge function secrets: `GOOGLE_MAIL_CLIENT_ID`, `GOOGLE_MAIL_CLIENT_SECRET`, `MICROSOFT_MAIL_CLIENT_ID`, `MICROSOFT_MAIL_CLIENT_SECRET`. In n8n, Custom Auth credentials `Zella Google mail client` and `Zella Microsoft mail client` with JSON `{"body":{"client_id":"...","client_secret":"..."}}`, selected on "Get Google mail token" and "Get Microsoft mail token" in both the Email Sender and Follow-up Emails. The same Google or Microsoft app as the calendar can be used if it has both scopes; never paste client credentials into node parameters. For business domains: a Resend API key with domain permission (full access), in the same Resend account as the sending key, as the edge function secret `RESEND_DOMAINS_API_KEY`. Both routes stay off until `business_email_routes` is switched on, each with the owner's approval. Mailbox pacing (owner, 27 Nov 2026): the Email Sender's and Follow-up Emails' Decide step calls `zella_business_email_paced` when the database answers `pace_until`, so import these two workflows only after `sql/zella_business_email_caps.sql` is applied. Pending domains: the daily job `zella_business_email_pending_domains` is created off; to switch it on (owner's approval), set the platform setting `business_email_url` to the business-email function's address and run `select cron.alter_job(job_id := (select jobid from cron.job where jobname = 'zella_business_email_pending_domains'), active := true);`.

## n8n
13. Publish the workflows (gateway, router, the sender and worker workflows, Call Results, Knowledge, Assistant Tools, Appointment Booking, Email Events, Calendar Sync), then test everything together.

## Not built yet
- "Connect Google Calendar" button and Google sign-in function in the app; Google change notifications (hourly refresh covers it)
- Invitation reminder email delivery (needs the sign-up link, domain and sender; `zella_check_invitations` only lists due reminders)
- Verify marketing email unsubscribe links and page with `app_base_url` set and an opted-in person before enabling marketing sends
- Choosing a specific staff member and per-service lengths in phone booking
- 5-minute batching setting, document or website upload into knowledge

## Connection tests
- Run `sql/zella_connection_health.sql` before `sql/zella_dispatcher.sql`.
- Add the Telnyx, Vapi and Resend keys on the three "Check ..." boxes in the Connection Tests workflow.
- Turn on `provider_checks_live`, then publish the workflow.

## Voice rules
- Run `sql/zella_voice_rules.sql` (already applied to the live database).
- In Vapi add the tool `call_rules` (arguments: action, message, name, phone, summary, reason) pointing at `https://dhruvsingh.app.n8n.cloud/webhook/zella/vapi-voice` with the header `X-Zella-Secret`.
- Add a transfer tool in Vapi that uses the `transfer_number` the tool returns, and tell the assistant to call `call_rules` with action `rules` at the start of every call.
- Each business sets its opening hours, holidays and transfer number (front-end screen still to build).
- Publish the workflow.

## Inbound email and receipts
- Run `sql/zella_email_inbound.sql` (already applied to the live database).
- Choose a receiving domain, set the platform setting `inbound_email_domain` (for example `"mail.yourdomain.com"`), and add Resend inbound for it.
- In Resend add a webhook for `email.received` pointing at `https://dhruvsingh.app.n8n.cloud/webhook/zella/inbound-email?key=<the zella_resend_webhook_key value>`.
- Put the Resend key on the "Fetch email" box of the Inbound Email workflow, then publish it.
- Telnyx delivery receipts: send them to the gateway as `message.delivered` / `message.delivery_failed` with `external_id`.

## Facebook, Instagram and WhatsApp
- Run `sql/zella_meta.sql` (already applied to the live database), then re-run `sql/zella_dispatcher.sql` (adds the meta lanes and triggers).
- Create a Meta app (Business type). Request App Review for: `pages_messaging`, `pages_show_list`, `leads_retrieval`, `pages_manage_metadata`, `pages_read_engagement` (plus Instagram and WhatsApp permissions if used). Without review only app admins/testers work.
- Vault secrets: `zella_meta_app_secret` (the app secret) and `zella_meta_verify_token` (any long random word).
- In the Meta app, webhook callback URL `https://dhruvsingh.app.n8n.cloud/webhook/zella/meta` with that verify token; subscribe per product: Facebook Page `leadgen`, `feed` (comments on posts arrive here; a Page has no `comments` field) and `messages`; Instagram `comments` and `messages`; WhatsApp `messages`. Check Meta's webhook test succeeds, since the signature depends on n8n handing over the raw bytes.
- Connect flow (front-end screen still to build) must call `zella_meta_store_connection` with the page id and long-lived page token. Owner confirms lead-form consent through `zella_meta_settings` (`call_consent_confirmed`) before leads are auto-called.
- Meta's API version: the workflows call v25.0 (one constant, `META_GRAPH` in `n8n/src/load.mjs`; Meta ends it on 29 July 2028). In the Meta app, set the same version by hand: Settings, Advanced, Upgrade API version, v25.0 for all calls; then in Webhooks (and in the WhatsApp and Instagram products' own webhook settings) set v25.0 on every field we subscribe to (Page: `leadgen`, `feed`, `messages`; Instagram: `comments`, `messages`; WhatsApp: `messages`), since each field has its own version and decides the shape of what Meta posts to us.
- WhatsApp: create and get approved message templates; WhatsApp may need a system-user token.
- In n8n set the four Meta workflows to not save successful executions, put the Supabase credential on their boxes, then publish them.

## Website knowledge crawler
- Run `sql/zella_website_crawler.sql` (already applied to the live database) before re-running `sql/zella_dispatcher.sql`.
- Turn on `website_crawl_live`, then publish the "Zella Voice - Website Crawler" workflow. No keys are needed.
- Front-end still to build: add website, approve it, page approval list, review of drafts (with "website changed" / "conflict" badges), version history.

## Spam protection and the Spam Response workflow
- Back up, then run `sql/zella_spam_protection.sql` (not applied yet; safe to re-run), then re-run `sql/zella_dispatcher.sql` (adds the `spam-response` lane).
- Deploy the edge functions `owner-provision-business` and `reschedule-appointment`. Deploy `voice-rules` only as part of the voice reliability steps below (it now needs `sql/zella_vapi_auth.sql` and a Vapi credential; it no longer uses `ZELLA_VAPI_SECRET`).
- "Zella Voice - Spam Response" (workflow `a7Nfsi9mkQbBmc0L`, unpublished) already has the Supabase and gateway credentials. Publish it, then turn it on in Admin > Security & Abuse > Automation (or set `spam_workflow_live` to `true`).
- Optional AI second opinion: put the Anthropic key on its "Ask AI" box, then switch on AI in the same Automation tab (`spam_ai_live`). Each business must also opt in under Spam protection > Settings.
- Turn on the `zella_spam_hourly` job (fallback alerts, reminders, retention): `update cron.job set active = true where jobname = 'zella_spam_hourly';`
- Re-import "Zella Voice - Voice Rules" from the repo if it stays in use (its reply now passes the screening instruction on).

## Voice reliability and calling usage. In this order, each step needs approval
Applied to production on 2026-10-28 (after a backup of every function and setting they touch): steps 1, 3 and 6, plus
`sql/zella_call_usage.sql`. `zella_dispatcher.sql` was NOT re-run as a whole (its `cron.schedule` lines would switch the
disabled timers back on): only its three functions were updated. Status: reliability 12/12, assistant 7/7, usage 6/6;
every function body matches the repo. `voice-rules` answers 401 to unsigned requests. Next: steps 4, 5, 8 (needs a
voice id), 9 and 10.
1. Back up the database (Supabase dashboard > Database > Backups, or `pg_dump`). Check there are no duplicate call ids: `select external_call_id from calls where external_call_id is not null group by 1 having count(*) > 1;` (must be empty).
2. Spam protection first if it is going live too (section above). Both orders were tested; this one is the one documented.
3. Run `sql/zella_voice_reliability.sql` (after the files it patches), then `sql/zella_vapi_auth.sql`, then `sql/zella_voice_assistant.sql`, then re-run `sql/zella_dispatcher.sql`. Check `select zella_voice_reliability_status();` (12 true) and `select zella_voice_assistant_status();` (7 true).
4. Create the secret (a random 32+ character value, never in git or chat): `select vault.create_secret('<value>', 'zella_vapi_hmac_secret');`. Until it exists every Vapi request is refused.
5. In Vapi, create a credential of type **HMAC** with the same value: algorithm `sha256`, signature header `x-signature`, timestamp header `x-timestamp`, include timestamp on, payload format `{timestamp}.{body}`, encoding `hex`, no prefix, secret not base64. Note its credential id.
6. Deploy `voice-rules` with `--no-verify-jwt` (secrets `SUPABASE_URL`, `ZELLA_SERVER_SECRET_KEY` already exist). Remove the unused `ZELLA_VAPI_SECRET` function secret if it was ever set.
7. Done 2026-10-28: Receptionist Brain Tools, Call Results, Voice Rules, Assistant Tools and Appointment Booking were brought in line with the repo in place (same workflow and webhook ids; each checks the signature first and answers every tool call under its own id), and Call Reconciliation was created (unpublished). Each was tested in n8n with pinned data, including an unsigned request being refused. Still by hand: put the Vapi API key on Call Reconciliation's "Fetch Vapi call" box (Bearer header).
8. Set `vapi_server_url`, `vapi_credential_id` and a `voice_llm_model` Vapi lists (on `voice_llm_vapi_models` once `sql/zella_voice_model_list.sql` is applied). `select zella_assistant_config('<business id>')` must say `ready_to_send: true`; its `assistant` object is the whole Vapi assistant (server, credential, server messages, tools, transfer tool). Otherwise, by hand on a TEST assistant first (not the live one): server URL `https://pffqxlumqhjdbzvvoszm.supabase.co/functions/v1/voice-rules` with the credential from step 5; server messages `tool-calls`, `transfer-destination-request`, `status-update`, `end-of-call-report`; tool `call_rules` and the 14 brain tools with no own server (they use the assistant's, i.e. `voice-rules`) or, per tool, server URL `.../functions/v1/voice-rules` with the credential from step 5 (phase 3; switch read-only tools first, see `docs/VOICE_RELIABILITY.md`). Rollback for a tool: its server URL back to `<n8n>/webhook/zella/vapi-brain` (credential plus `X-Zella-Secret` header); `zella_assistant_config` does not add the credential yet (phase 4), so don't send its output to Vapi unchanged; every tool synchronous (`async` off); a transfer tool with no destinations; book, reschedule and cancel with the boolean `confirmed`. Leave retries off (`backoffPlan` unset).
9. Test calls on the test assistant (section "What still needs a real call" in `docs/VOICE_RELIABILITY.md`), checking `calls`, `ai_tool_calls` and the edge function logs. Only then point the live assistant and phone numbers at the same settings.
10. Set `call_reconcile_live` to `true` once real calls are coming in.

## Features added 2026-10-28 (built and tested on staging; not applied to production yet)
Apply after a backup, each file twice is safe, in this order (with the files still missing from production: onboarding,
calendar, messaging status, navigation, no-show rebook, spam protection):
1. `sql/zella_on_call.sql` - on-call rota. Patches `zella_ai_voice` and replaces `zella_transfer_destination`; check
   `select zella_on_call_status();` (3 true). Also stops refusing an emergency transfer the assistant already promised.
2. `sql/zella_languages.sql` - languages per business. Patches `zella_assistant_config`; check `select zella_languages_status();`.
   Before a business uses a non-English language: set `voice_stt_model_multilingual` to a Deepgram model that supports it
   (no default, nothing is guessed), then test-call each language on the TEST assistant.
3. `sql/zella_reviews.sql` - review replies. Switches `reviews_live` and `review_ai_live` stay false until approved.
4. `sql/zella_cross_sell.sql` - "You might also need". Marketing: also needs `sms_marketing_allowed` for texts.
5. `sql/zella_scorecards.sql` - read-only.
6. `sql/zella_status.sql` - public status page `/status` and the uptime check.
6b. `sql/zella_notification_extras.sql` - celebrations (milestones, record week), on-call reminders, the Monday team check-in and
   acknowledging alerts from the admin bell. Patches `zella_mark_staff_sms` (one line: the on-call person's own reminder can be texted).
   Also switches urgent text alerts ON for every team member (once, flag `sms_alerts_default_on`; new members default on) and stops
   `zella_save_my_profile` from switching them off when a number is removed. Texts still only go out once `sms_live` is on.
7. Re-run ONLY the function sections of `sql/zella_dispatcher.sql` (review-replies lane, cross_sell kind, zella_check_uptime,
   zella_check_milestones, zella_on_call_reminders, zella_team_scorecard_nudge),
   not its `cron.schedule` lines, then confirm every job except zella_usage_thresholds is still inactive.
n8n (done 2026-10-28, all unpublished): Follow-up Texts and Follow-up Emails send `cross_sell`; "Zella Voice - Review Replies"
(`CrWVtn3AHmVYtPox`) created and tested with pinned data. **Replaced (D-87, D-90, 4 Dec 2026):** no shared Google login.
Each business's own sign-in (`sql/zella_google_profile_sign_in.sql`): the worker gets that business's token for its claim
only and exchanges it with the Custom Auth credential "Zella Voice Google profile client" (client id and secret of the Google
Cloud client the owner creates; select it on "Get fetch token" and "Get post token"). "Get Google reviews" and "Post
reply on Google" carry no credential. A refused sign-in (`invalid_grant` at the token exchange, or a 401 from the
Business Profile API itself, also when the review is read again just before posting, where the reply's claim is given back) is
reported with the sign-in the token is from, and the owner is asked to connect again. A sign-in Google renews is kept before
the run goes on (`sql/zella_google_profile_token_kept.sql`), and a refusal of one replaced meanwhile asks nobody to connect
again. Remove the old Google OAuth2 credential from the live workflow when the source
change is written back (`AUT-7`), and Zella Voice's Google account as manager from businesses' profiles once none need
it. The Anthropic key stays on "Ask AI". Reviews are checked every hour: the owner decided new reviews are picked up when
they arrive, through Google's Business Profile notifications (NEW_REVIEW, UPDATED_REVIEW pushed to Zella Voice); that is
decided, not built (it needs Google Cloud set up, its own build; the handler calls `zella_review_fetch_now` and must find
the business from the verified link's unique `(provider, location_id)`, never from anything in the payload), and the
hourly check stays as the safety net. Each fetch starts from the newest reviews and pages back ("Reviews page" to "More
reviews") only until it meets reviews already read, at most 4 pages of 50 (the backfill when a profile is first linked: the 200 most recently updated reviews, D-267; a
regular fetch that stops early carries on at once; a review Google lists late with an older update time can be missed);
2 locations a run, so the worst fetch branch is 190 s of the run's 300 s, or 252 s when renewed sign-ins can't be saved either (the fetch branch only; a post cut off by the
cap is never posted twice). Just before the final check the review is read again on Google ("Get review on Google"):
one that already has a reply is not posted; a reply the owner makes in the few seconds before our post can still be
posted over (Google has no conditional post). With Google's offset-style page tokens, a review deleted in the part already
read during a sweep can shift one unread review past the token (read when next updated). A page is kept only for its own claim and only reviews that name its location. A key or token that
can't be had is recorded for the reply as a failed attempt ("Record no key", "Record not sent"; failed after 5); a refused
sign-in gives the claim back ("Release reply"). Google's v4 review endpoints, paging included, are untested against the
real API.
Tests: `tests/features/run.sh` (staging only, 69 checks).

## Event based dispatch (`sql/zella_event_dispatch.sql`). Built 26 Nov 2026, not applied; each step needs approval
Saving work wakes n8n at once instead of waiting for the once a minute `zella_dispatch` job (architecture §8.3,
REQ-AUT-10). Production does not have it (read only check, 26 Nov 2026). Never re-run `sql/zella_dispatcher.sql` for it:
that would also put an old dispatcher back and switch the timers on.
1. Check production still matches, read only: `select md5(pg_get_functiondef('public.zella_dispatch_n8n()'::regprocedure));`
   must be `48ebbf41429852c7f5a04a35bd09ff4f` (otherwise the file stops with VERSION_MISMATCH and changes nothing).
2. Apply `sql/zella_event_dispatch.sql`. It adds `zella_kick_dispatch()` and the eight triggers **switched off**; nothing
   is called yet. Check: `select tgrelid::regclass, tgenabled from pg_trigger where tgname = 'zella_kick_dispatch';`
   gives 8 rows, all `D`.
3. Live switch, separately approved: switch the triggers on. From then on the next save calls n8n for real, because
   `n8n_dispatch_enabled` is true and the base address and `zella_n8n_secret` are set. Publish the workflows first: an
   unpublished workflow answers 404 and raises a warning alert per workflow.
   ```sql
   do $$ declare t text; begin
     foreach t in array array['automation_events', 'followup_tasks', 'staff_notifications', 'appointment_reminders',
                              'meta_events', 'meta_outbox', 'website_pages', 'website_sources'] loop
       execute format('alter table public.%I enable trigger zella_kick_dispatch', t);
     end loop;
   end $$;
   ```
   To switch them off again, the same with `disable trigger`. The master switch `n8n_dispatch_enabled` also stops every call.
4. The kick is not the whole wake up: a save within 2 seconds of the last kick, and work that falls due later (a
   reminder at 3 pm), wait for the next kick or for the `zella_dispatch` job, which is still off.
5. Rollback: `sql/rollback/run.sh sql/rollback/zella_event_dispatch_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file), drops the triggers and the
   function and deletes the `_kick` row from `n8n_dispatch_state`.
Tests: `tests/event_dispatch/run.sh` (isolated test database only).

## Required Resend authentication and proxy limits

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:ce0a9e213a150a93bed0d2d2ed9607292c15789d1f09a52716ab5c0d7ae53bd2 -->

Apply `sql/zella_n8n_webhook_auth.sql` after `sql/zella_resend_signature.sql`, before importing the workflows. This intentionally removes the previous unsigned mode: missing signing secrets, invalid signatures and invalid URL keys are refused before fetching email or recording events. Keep the URL `?key=` and `zella_resend_webhook_key`; the existing database key checks still require them.

For rollback, first unpublish or revert both the Inbound Email and Email Events workflows, then run `sql/rollback/zella_n8n_webhook_auth_rollback.sql`. The rollback removes the authentication function used by both workflows.

<!-- /coderabbit-ai-generated:v1 -->

Store each endpoint's Resend signing secret in Vault: `zella_resend_signing_secret` for delivery events and `zella_resend_inbound_signing_secret` for inbound email. These are the `whsec_` values from the respective Resend webhook settings; do not assume the two endpoints share a secret.

At the public reverse proxy, rate-limit POSTs to `/webhook/zella/inbound-email` and `/webhook/zella/resend` before forwarding to n8n: for example, 5 requests/second per source IP with burst 20, excess requests returning 429, and a 500 KB request body limit. Preserve raw request bytes and Svix headers. Apply equivalent limits at the provider edge when using n8n Cloud, and restrict direct access so the proxy cannot be bypassed. Verify an excess-request test returns 429 before publishing; this repository cannot configure the hosted proxy.


<!-- /coderabbit-ai-generated:v1 -->