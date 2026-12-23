# 23 Dec 2026: #705 (staff invitations by a Zella Voice admin) brought up to today's production

- The daily limit of 60 invitations is shared with the business app only if both count the same key. `zella_date_cosmetics.sql` (applied)
  moved the business app to the business's own day; the admin functions now use the same counter.
- `zella_staff_joined_owners.sql` is exact edits now, so it keeps what `zella_invitation_keeps_role.sql` adds.
- A business has one active owner (`ONE_OWNER_ONLY`), so "each active owner is told" means that one person.
- **Lesson:** a "do this in the same release" note in deploy steps is missed when the other file goes first. Search the open pull requests
  for the function a migration replaces.
