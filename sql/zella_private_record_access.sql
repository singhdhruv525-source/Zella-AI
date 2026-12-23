-- Zella Voice: only owners, admins and managers assign records (owner decision D-91, 4 Dec 2026), and staff can't give
-- anyone, themselves included, access to private record details (CodeRabbit Deep Scan, high, CWE-863, PR #229; TEN-9,
-- PRV-3, ARCHITECTURE §27 "Private record fields: staff A" and "Records: assign or claim").
-- Purpose:
--   Private details are a record's sensitive values (crm_record_secrets) and its private files. A staff member reads
--   them (zella_can_read_record_secrets, used by zella_record_secrets and zella_can_see_record_file) while the record
--   is assigned to them, or while an open record assigned to them links to it and is undated or due between yesterday
--   and two days from now. Before this file, zella_save_record and zella_set_record_status let any staff member set
--   those inputs: assign a record to themselves (or to another staff member), create or take a job that links to it,
--   make their job undated or move its date, or reopen a closed job. Each one unlocked the gate code or private file.
--   Now a BEFORE INSERT OR UPDATE trigger on crm_records refuses two kinds of write by a signed-in person below manager:
--   1. ASSIGN_NOT_ALLOWED (D-91): any record, ordinary or private, created with an assignee, or any change of a
--      record's assignee (assigning, claiming, reassigning, taking someone off). Staff still create unassigned records
--      and work on, update and close what is assigned to them.
--   2. PRIVATE_ACCESS_GRANT: a write that keeps the assignee but gives them access they did not already have:
--   - "access" is computed by zella_record_private_grants(row): the record itself when it is assigned and not
--     archived, and every record it links to while it is also open, each with its date (undated = always);
--   - every linked record counts, whatever it holds now: any record can be given a private file later, and the read
--     rule would then hand it to whoever's open job links to it, so a link to a record with nothing private yet is a
--     grant too (CodeAnt on #255, 9 Dec 2026; before, only records holding a sensitive value or private file, or of a
--     type with a sensitive field, counted);
--   - a write is allowed when every such grant it leaves was already there for the same assignee, with the same date
--     or an undated one. So staff still edit their own assigned jobs (same date and link), give a job a date, remove
--     a link and close.
--   Owners, admins, managers and server code with no signed-in person (the service key) assign and grant as before.
--   Unchanged: who reads private details (the read predicate), who writes sensitive values (managers and above), the
--   AI receptionist (it never assigns), and existing assignments (kept as they are; see "Owner" below).
-- Dependencies: production's zella_can_read_record_secrets(uuid) (definition md5 0dbfee636e333ffc00409e99bbd17038) and
--   zella_can_see_record_file(crm_record_files) (md5 6599c0f4e24fa8c5cc51c3722a34ab25): this file was written for that
--   read rule. Nothing is replaced, so nothing is archived.
-- Who can do what after it: owner, admin, manager: unchanged. Staff: no assigning or claiming of any record, and no
--   write that grants new access to private details. Viewers and other businesses: refused before this file,
--   unchanged. Server code: unchanged.
-- Version guard (DB-3): both read functions must be production's, and the three new functions and two triggers either
--   absent or exactly this file's, else VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Busy table: waits at most 2 seconds for crm_records and crm_record_types (AI-12), then stops and changes nothing; run it again.
-- Races: a record write takes its type's row FOR SHARE before checking, so it and a field's change to a link never
--   both pass on what the other hasn't committed; the second one waits, then checks (CodeAnt on #255, 9 Dec 2026).
-- Verify: tests/private_record_access/run.sh. Rollback: sql/rollback/zella_private_record_access_rollback.sql (exact).
-- Owner: needs the owner's approval before production (NN-4). Assignments staff made to themselves before it is
--   applied are kept; a manager should review records with private details that are assigned to staff.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_can_read_record_secrets(uuid)', '0dbfee636e333ffc00409e99bbd17038'),
      ('public.zella_can_see_record_file(public.crm_record_files)', '6599c0f4e24fa8c5cc51c3722a34ab25')) t(sig, prod) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.prod then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_record_private_grants(public.crm_records)', '5fcf06b075773331b29d5c173bf4ab78'),
      ('public.zella_private_record_access_trg()', '7101ceda0d1b6de482fba7f77bd0519d'),
      ('public.zella_record_type_link_check()', 'b79fd404283d8e90575673f06f4e7c34')) t(sig, mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if exists (select 1 from pg_trigger where tgrelid = 'public.crm_records'::regclass and tgname = 'zella_private_record_access'
             and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_private_record_access BEFORE INSERT OR UPDATE ON public.crm_records FOR EACH ROW EXECUTE FUNCTION zella_private_record_access_trg()') then
    raise exception 'VERSION_MISMATCH: trigger zella_private_record_access is not this file''s version';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.crm_record_types'::regclass and tgname = 'zella_record_type_link_check'
             and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_record_type_link_check BEFORE UPDATE OF fields ON public.crm_record_types FOR EACH ROW EXECUTE FUNCTION zella_record_type_link_check()') then
    raise exception 'VERSION_MISMATCH: trigger zella_record_type_link_check is not this file''s version';
  end if;
end $$;

-- crm_records is read and written while calls are handled (bookings link to records): the trigger below needs a lock
-- that waits for every write in progress on it. Wait at most 2 seconds for it, then stop, changing nothing (AI-12, REL-1);
-- run the file again at a quiet moment. Set after the schema change lock and the version check, which wait as before.
set local lock_timeout = '2s';

-- The private details a row gives its assignee access to, now or once a private file or value is added: (record,
-- always, due). Empty when nobody is assigned or the row is archived. The record itself counts while assigned; linked
-- records count only while the row is open, with the row's date (undated = always), matching
-- zella_can_read_record_secrets. Every linked record counts, whatever it holds now.
create or replace function public.zella_record_private_grants(r public.crm_records)
returns table (target uuid, always boolean, due timestamptz)
language sql stable security definer set search_path = public as $$
  with candidate as (
    select r.id as target, true as always, null::timestamptz as due
    union all
    select (r.data ->> (f ->> 'key'))::uuid, r.due_at is null, r.due_at
      from public.crm_record_types t cross join lateral jsonb_array_elements(coalesce(t.fields, '[]'::jsonb)) f
     where r.closed_at is null and t.business_id = r.business_id and t.key = r.type_key and f ->> 'type' = 'record'
       and (r.data ->> (f ->> 'key')) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  )
  select c.target, c.always, c.due from candidate c
   where r.assigned_to is not null and r.archived_at is null;
$$;

-- Refuses a write by a signed-in person below manager that assigns a record (D-91) or gives an assignee private access
-- they didn't have.
create or replace function public.zella_private_record_access_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and new.assigned_to is null then return new; end if;   -- unassigned: assigns and grants nothing
  if tg_op = 'UPDATE' and (new.business_id, new.type_key, new.assigned_to, new.closed_at, new.archived_at, new.due_at, new.data)
      is not distinct from (old.business_id, old.type_key, old.assigned_to, old.closed_at, old.archived_at, old.due_at, old.data) then
    return new;   -- neither the assignee nor the inputs of access changed (an un-archive is checked, reviewer on #255)
  end if;
  -- One of this type's fields becoming a link (zella_record_type_link_check) would otherwise race this write: each
  -- would check what the other hasn't committed. The type change holds its row's lock, which this conflicts with, so
  -- whichever comes second waits, then checks what the first committed (CodeAnt on #255, 9 Dec 2026). Taken for
  -- server writes too: the type check counts what they store.
  perform 1 from public.crm_record_types t where t.business_id = new.business_id and t.key = new.type_key for share;
  if auth.uid() is null then return new; end if;   -- server code (service key, jobs): trusted as for every server write
  if public.zella_has_role(new.business_id, array['owner', 'admin', 'manager']) then return new; end if;
  -- only owners, admins and managers assign records, ordinary or private (D-91)
  if tg_op = 'INSERT' or new.assigned_to is distinct from old.assigned_to then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
  if new.assigned_to is null or new.archived_at is not null then return new; end if;   -- grants nothing
  if exists (
    select 1 from public.zella_record_private_grants(new) g
     where not (tg_op = 'UPDATE' and old.assigned_to = new.assigned_to and old.business_id = new.business_id and old.archived_at is null
                and exists (select 1 from public.zella_record_private_grants(old) o
                             where o.target = g.target and (o.always or (not g.always and o.due = g.due))))) then
    raise exception 'PRIVATE_ACCESS_GRANT';
  end if;
  return new;
end $$;

revoke execute on function public.zella_record_private_grants(public.crm_records), public.zella_private_record_access_trg() from public, anon, authenticated;
drop trigger if exists zella_private_record_access on public.crm_records;
create trigger zella_private_record_access before insert or update on public.crm_records
  for each row execute function public.zella_private_record_access_trg();

-- A field that becomes a record link (a new one, or one retyped to a link) turns what its records already store under
-- that key into links. Refused (PRIVATE_ACCESS_GRANT) when an open, unarchived record of the type is assigned to anyone
-- who isn't an active owner, admin or manager of the business and stores a record id under that key: that would give
-- them access no one granted (reviewer P3 on #255, 9 Dec 2026). Production's zella_save_record_type already refuses a
-- retype (FIELD_LOCKED) and keeps only known keys when saving a record, so this stops server code or a later change.
create or replace function public.zella_record_type_link_check() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (
    select 1 from jsonb_array_elements(coalesce(new.fields, '[]'::jsonb)) f
      join public.crm_records r on r.business_id = new.business_id and r.type_key = new.key
     where f ->> 'type' = 'record'
       and not exists (select 1 from jsonb_array_elements(coalesce(old.fields, '[]'::jsonb)) o
                        where o ->> 'key' = f ->> 'key' and o ->> 'type' = 'record')
       and r.assigned_to is not null and r.closed_at is null and r.archived_at is null
       and (r.data ->> (f ->> 'key')) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       and not exists (select 1 from public.business_members m
                        where m.business_id = r.business_id and m.user_id = r.assigned_to and m.status = 'active'
                          and m.role in ('owner', 'admin', 'manager'))) then
    raise exception 'PRIVATE_ACCESS_GRANT';
  end if;
  return new;
end $$;
revoke execute on function public.zella_record_type_link_check() from public, anon, authenticated;
drop trigger if exists zella_record_type_link_check on public.crm_record_types;
create trigger zella_record_type_link_check before update of fields on public.crm_record_types
  for each row execute function public.zella_record_type_link_check();
commit;
