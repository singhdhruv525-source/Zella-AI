### `admin_mfa_permits`

A short lived permit to verify an admin's additional authenticator, written after a fresh code from an existing one and used up on verification (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `factor_id` | uuid | yes |  |
| `expires_at` | timestamp with time zone | yes |  |

- Primary key: `factor_id`.
- `factor_id` → `auth.mfa_factors` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

