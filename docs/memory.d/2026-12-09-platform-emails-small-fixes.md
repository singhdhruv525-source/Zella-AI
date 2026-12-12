# Platform emails, two small fixes (9 Dec 2026, built, not applied)

`web/supabase/config.toml` now lists `platform-emails` with `verify_jwt = false` (the database wakes it with the Vault
secret, not a sign in; without the line a plain `supabase functions deploy` would turn the gateway's sign-in check on
and every wake-up would be refused; `business-email` and `document-link` were already listed).
`sql/zella_platform_emails_sending_index.sql` adds the partial index `staff_notifications_sending_idx` (claimed_at,
where sending), so the wake-up's stuck-send count stays indexed as the table grows; pending in
`docs/admin/deploy-order.d/`, needs the owner's approval to apply.
