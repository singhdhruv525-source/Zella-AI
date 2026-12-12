# Zella Voice: group 1 deploy (prepared 9 Dec 2026, deployed by the owner 10 Dec 2026)

All checks passed before this:
- the code on main equals the deployed snapshot b53172dc;
- 509 tests pass and 0 fail;
- every database function and table they call exists in production;
- all the secrets they read are ones production's functions already use;
- every live switch is off.

## Part A: the five server functions (on your computer, about 2 minutes)

From a fresh copy of main, in the `web` folder:

```
git checkout main && git pull
cd web
supabase functions deploy business-email document-link owner-provision-business platform-emails staff-invite --no-verify-jwt --project-ref pffqxlumqhjdbzvvoszm
```

`--no-verify-jwt` is the same setting the deployed ones have today. Each function checks the caller itself.
- business-email and document-link are new.
- The other three replace older versions.

platform-emails is called every minute by the database. It sends nothing while email_live is off.

## Part B: the n8n workflow "Zella Voice - Follow-up Emails"

1. In n8n, open the workflow, then Workflow menu > Import from File, and choose `n8n/workflows/zella-followup-emails.json` from main.
2. Check that every node shows its credential:
   - Zella Supabase service role;
   - Zella gateway secret;
   - Zella Google mail client;
   - Zella Microsoft mail client.
   All four already exist in n8n.
3. Save, and keep it Active.

The new version adds sending through a business's own Gmail or Outlook. It sends nothing while email_live is off, because the database answers "test mode".

Tell Claude "done" after each part. Claude then checks, read only, that the versions and the database are unchanged.
