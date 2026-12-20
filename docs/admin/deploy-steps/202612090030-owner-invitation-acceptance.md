## Owner invitation acceptance (CodeRabbit finding, PR #218; 4 Dec 2026)

**Held, not applied (card 04c, 8 Dec 2026).** Production's `zella_accept_my_invitations` is md5 `13e7b4a7`, not the `d7649fe0` this file accepts, so it would refuse (`VERSION_MISMATCH`). It needs a reviewed pull request that rebuilds its guard on production's version, then the owner's approval. Evidence: `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`.

`sql/zella_owner_invitation_acceptance.sql` replaces one function, `zella_accept_my_invitations()`. It needs nothing
else deployed first and nothing waits for it. Needs the owner's approval (`NN-4`).

1. Apply it at read committed. It stops with VERSION_MISMATCH unless production still runs the
   `zella_invitation_hardening.sql` version (md5 `d7649fe0f057b69d8643c4f84ff8dbef`).
2. Verify: `select md5(pg_get_functiondef('public.zella_accept_my_invitations()'::regprocedure));` returns
   `c1b954726db8f5d894b93a8901b59f0c`.
3. Rollback if needed: `sql/rollback/zella_owner_invitation_acceptance_rollback.sql` through `sql/rollback/run.sh`.

Before applying, the owner may want this read-only count on production: invited owner seats with no open owner
invitation that would activate it (bound to that person, sent to their current address and not expired). Each one stays
invited after the apply, and an admin resends the invitation to let that person in.

```sql
select count(*) from public.business_members m
 where m.role = 'owner' and m.status = 'invited'
   and not exists (select 1 from public.business_invitations i where i.business_id = m.business_id
                    and i.auth_user_id = m.user_id and i.role = 'owner' and i.status in ('pending', 'sent')
                    and lower(i.email) = (select lower(u.email) from auth.users u where u.id = m.user_id)
                    and (i.expires_at is null or i.expires_at > now()));
```
