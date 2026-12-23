# Google profile sign-in, part 2: the google-profile edge function (D-87, D-90; #268)

After `202612231000-google-profile-sign-in.md` step 3. Each step needs the owner's approval (`NN-4`).

1. **Owner only, never done by an agent (`NN-3`):** the Google Cloud OAuth client for this feature (its own client), with the exact
   redirect address `<project>/functions/v1/google-profile` for each environment; the Business Profile APIs enabled and Google's API
   access approved; Google's verification for the Business Profile permission.
2. **Owner only:** the edge function secrets `GOOGLE_PROFILE_CLIENT_ID` and `GOOGLE_PROFILE_CLIENT_SECRET` (optional
   `GOOGLE_PROFILE_REDIRECT_URL`). It also uses the existing `ZELLA_LINK_SECRET` and `ZELLA_APP_URL`.
3. **Deploy** only `google-profile` (gateway sign-in check off, as `web/supabase/config.toml` says: Google's redirect carries none).
   Without the client it answers `provider_not_configured` and starts nothing. It signs in and lists the owner's own profiles; it never
   reads reviews or posts replies.

**Rollback:** remove the function. Connections already saved stay in the database; the owner can still be disconnected by
`zella_admin_google_profile_unlink`.
