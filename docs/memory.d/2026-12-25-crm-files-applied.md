# 25 Dec 2026: fifteen CRM database files, owner-provision-business v48 and billing-api v19 (owner approved)

The owner said "lets start deploying the pending things". Fifteen database files went into production, rehearsed on main `e913090a2`. Nine were applied
through the migration tool, and six, too big for it, were pasted by the owner (each row in `docs/SCHEMA_STATUS.md` says which):
1. `zella_support_identity_hidden`
2. `zella_google_lead_key_replace`
3. `zella_task_title_number`
4. `zella_unsubscribe_link_expiry`
5. `zella_crm_messages`
6. `zella_payment_stop_call_attempts`
7. `zella_task_board`
8. `zella_clients`
9. `zella_typed_sends`
10. `zella_client_files`
11. `zella_calendar_page`
12. `zella_contact_choices`
13. `zella_siva_page`
14. `zella_staff_page`
15. `zella_billing_page`

**Web first:** four of the files ask for the web app first: support identity, the Google leads key, unsubscribe links, and Messages. The web app is not hosted:
it runs from the owner's codespace on main, which already has those pages. The owner was told to update the codespace to main before using it. No customer
sees a web page yet, and there are 0 live businesses.

**Not in this batch:**
- `zella_billing_stop_words`: with `payment_stop_live`.
- The Google sign-in chain: `zella_google_profile_sign_in`, `zella_google_profile_token_kept`, then `zella_message_suggestions`,
  `zella_shared_opt_outs` and `zella_export_admin_reasons`. Its own steps include owner alerts, an edge function and a workflow.
- `zella_receptionist_name`: the voice previews come first.
- `zella_website_form_sites`: after the web app of #1013 is hosted.
- `zella_fk_delete_order`: last.

**Rehearsed first:**
- `tests/release_rehearsal/run.sh --keep-going`: 223 checks passed, 0 failed.
- The fifteen alone on the isolated copy of production: each applied twice with the same result, and the rollbacks in reverse brought back production exactly.
- Every later pending file still applies after them.
- owner-provision-business tests: 631 passed, 0 failed. billing-api tests: 80 passed, 0 failed.

**Read only before:**
- Public functions 2349 `ab498736`.
- 0 unsubscribe links, and `zella_contact_hash_key` in Vault (checked by name).
- 0 conflict notes and 0 blocked times.
- 1 task and 0 conversations.
- `zella_google_lead_key_create` at `4a00fb22`.
- `sms_live`, `email_live`, `calls_live` and `ai_texting_live` off.

**After each file:** each equalled the isolated build, and the checks in the deploy steps held. At the end:
- Public functions 2448 `81df1743`.
- Fingerprint 256 groups and 8,888 items (`4444b797`).
- `tests/lib/live_check.sh` passes.

**Edge functions,** deployed by the owner from `e913090a2`:
- owner-provision-business v48.
- billing-api v19 (the card's end date).

All 63 deployed files equal that commit, compared by md5 (read only).

**Still to do, each with its own approval:**
- The n8n workflows. Message Sender must be imported and published before `sms_live` or `email_live`; AI Text Replies after the task board file.
- The Google sign-in chain.
- The receptionist name.
- The web build.
- `zella_website_form_sites` after the web build.
- `zella_billing_stop_words`.
- `zella_fk_delete_order` last.

No switch changed.
