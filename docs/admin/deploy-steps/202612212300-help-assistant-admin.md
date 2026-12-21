# The admin dashboard's Help assistant page (D-346; ARCHITECTURE §10.22.12; 21 Dec 2026): deploy steps

Built, not applied: `sql/zella_help_assistant_admin.sql` (rollback `sql/rollback/zella_help_assistant_admin_rollback.sql`;
order `docs/admin/deploy-order.d/202612212300-zella_help_assistant_admin.txt`, after `zella_support_chat`). Each step
needs the owner's approval of that step (NN-4, NN-3):

1. **Apply the file**, after the Help chat file. It replaces the two settings functions of the Behavior tab (the model
   picker lists only the approved models of the text workers' AI settings) and adds the Test tab's server step. Nothing
   changes for a business: `support_chat_live` stays as it is.
2. **Deploy** the `support-assistant` function again (its Test mode, for the Help assistant page; the same function as
   the chat, `verify_jwt` off).
3. **The page** ships with the web app: Operations, Help assistant, for admins with `support.manage`. Publishing an
   article, archiving one and picking the model need a Zella Voice owner.
4. **A test** on the Test tab makes one real AI call with the provider key (`ANTHROPIC_API_KEY`); without the key or the
   model it answers "not set up yet" and calls nothing. Every test is in the audit log, without the question's words.
