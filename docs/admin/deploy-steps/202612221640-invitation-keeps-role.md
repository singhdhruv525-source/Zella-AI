# An invitation never changes an owner's or Admin's role (audit F-23; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_invitation_keeps_role.sql` (rollback `sql/rollback/zella_invitation_keeps_role_rollback.sql`). It needs the owner's approval of that exact step
(NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**.
2. **Check after applying** (read only): `select prosrc like '%MEMBER_ROLE_PROTECTED%' from pg_proc where proname = 'zella_invite_staff'` (true).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: exact.
