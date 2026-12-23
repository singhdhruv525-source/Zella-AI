| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_invitation_keeps_role.sql` | **Built, not applied.** An invitation never changes an owner's or Admin's role (audit F-23; TEN-9, D-115, D-173): `zella_invite_staff` refuses `MEMBER_ROLE_PROTECTED`, and `zella_accept_staff_invitations_v2` skips such an invitation and says why. A suspended Admin can still be invited as Admin by the owner. Version guarded, exact rollback, originals in `zella_function_archive` where a function changes. Tests `tests/tenant_isolation_fixes/run.sh` (isolated only). | No |
