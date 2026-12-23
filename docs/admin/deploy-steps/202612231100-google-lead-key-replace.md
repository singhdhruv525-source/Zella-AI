# A Google leads key is replaced only on purpose (23 Dec 2026)

Needs the owner's approval (NN-4). Independent of the other pending files.

1. Deploy the web app first. Its Integrations page names the key it replaces, and falls back to today's function while the
   database doesn't have the new one, so everything works as today in between.
2. Apply `sql/zella_google_lead_key_replace.sql` at read committed. It replaces one function and adds one; no row is
   changed, and keys in use keep working.
3. Check: `select proname, md5(pg_get_functiondef(oid)) from pg_proc where proname in ('zella_google_lead_key_create',
   'zella_google_lead_key_replace');` gives `23ea085684b860e2c147de0beb61eb2e` (before:
   `4a00fb22feb103ac21a171069940118c`) and `67451425a6223fc19a203ab54e9a9ae3`.

If the database goes first, nothing breaks a key: Set up, Stop and incoming leads work as today, but Make a new key on the
old page is refused without clear words until the web app is deployed. A tab left open on the old page is the same.

Rollback: `sql/rollback/zella_google_lead_key_replace_rollback.sql` (exact; the page falls back by itself). Keys made
meanwhile keep working.
