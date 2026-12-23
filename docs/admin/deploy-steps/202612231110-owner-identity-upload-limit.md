# A daily limit on an owner's identity uploads (`sql/zella_owner_identity_upload_limit.sql`)

Needs the owner's approval (`NN-4`). **The database first, then the edge function**: the new `owner-onboarding` calls the new function, and
without it an owner can't upload.

1. Check, read only: `select md5(pg_get_functiondef('public.zella_owner_identity_upload_check(uuid,text)'::regprocedure))` is
   `4af667482ca7da26167ef54a0dac973a`. The file checks this itself (`VERSION_MISMATCH`).
2. Apply `sql/zella_owner_identity_upload_limit.sql` at read committed. Nothing changes yet.
3. Deploy the edge function `owner-onboarding` (its `verify_jwt` setting stays as it is), then the web app.

Rollback: put back the earlier `owner-onboarding` first, then `sql/rollback/zella_owner_identity_upload_limit_rollback.sql`.
