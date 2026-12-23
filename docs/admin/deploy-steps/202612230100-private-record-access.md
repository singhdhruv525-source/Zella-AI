# Who assigns work, and private record access (D-91, D-231, D-270; #255): deploy steps

Two files, each with its own approval, in either order; together they close the finding.

## Private record access (CodeRabbit Deep Scan, high; branch `claude/private-record-assignment`, replaces #229)

One migration, its own approval (`NN-4`): `sql/zella_private_record_access.sql`. It needs nothing else. From the moment
it is applied, staff can't assign, claim, reassign or unassign any record (owner decision D-91), or re-date, re-link or
reopen work that gives access to private details; owners, admins and managers do. Deploy the web app with it or right
after: until then a staff member who opens a record still sees the Assigned to picker, and a save that changes it is
refused with a general error (nothing is saved). The new web app shows staff the assignee as text and says why.

1. Read only, before applying: how many staff assignments reach private details now (each may be an assignment a
   staff member gave themselves). It counts records assigned to staff that hold private details, and open records
   assigned to staff that link to one (the read rule lets the assignee of an open job read what it links to), the way
   the read rules see them: an active staff member, a target that isn't archived, and a private file that is ready or
   that staff member's own upload. Jobs due later count too, since they give access once their day comes. It returns
   one count and changes nothing:
   `select count(*) from public.crm_records r join public.business_members m on m.business_id = r.business_id and m.user_id = r.assigned_to and m.role = 'staff' and m.status = 'active' where r.archived_at is null and exists (select 1 from public.crm_records p where p.business_id = r.business_id and p.archived_at is null and (p.id = r.id or (r.closed_at is null and p.id::text in (select r.data ->> (f ->> 'key') from public.crm_record_types t cross join lateral jsonb_array_elements(coalesce(t.fields, '[]'::jsonb)) f where t.business_id = r.business_id and t.key = r.type_key and f ->> 'type' = 'record'))) and (exists (select 1 from public.crm_record_secrets s where s.record_id = p.id) or exists (select 1 from public.crm_record_files x where x.record_id = p.id and x.private and (x.status = 'ready' or (x.status not in ('removed', 'rejected') and x.uploaded_by = r.assigned_to)))));`
   Above zero, a manager of each business reviews those assignments; the count alone is not proof of misuse.
2. Apply. It waits at most 2 seconds for its lock on `crm_records` (`lock_timeout`, `AI-12`; records are written while
   calls are handled): when the table is busy it stops with "lock timeout" and changes nothing, so run it again at a
   quiet moment; the rollback does the same. Verify: `select tgname from pg_trigger where tgname in ('zella_private_record_access', 'zella_record_type_link_check');`
   (two rows)
3. Rollback if needed: `sql/rollback/zella_private_record_access_rollback.sql` (refuses if a trigger or a function
   changed since; reopens the gap).

## Staff work only on their own items (security finding R1-1, 23 Dec 2026)

`sql/zella_staff_own_work.sql` (rollback `sql/rollback/zella_staff_own_work_rollback.sql`). It needs nothing else and changes no row.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**. It waits at most 2 seconds for its lock on
   `customers` (AI-12); on "lock timeout" nothing has changed, so run it again at a quiet moment.
2. **Check after applying** (read only): `select tgname from pg_trigger where tgname = 'aa_zella_direct_lead_guard';` (one row) and
   `select count(*) from public.zella_function_archive where migration = 'zella_staff_own_work';` (eleven).
3. Ship the web app with it or after it. Until then staff still see the buttons, and the server refuses with a general message.
4. Tell the businesses that already have staff: from this moment a callback nobody is assigned to can only be worked by an owner, Admin or manager.
5. **Rollback** (only if needed), with `sql/rollback/run.sh`: exact; it reopens the finding.
