-- Protect the assignments and linked work that grant access to private fields and files.
-- Needs zella_record_links_secrets.sql. Owners, admins, managers and trusted server calls
-- can grant access; staff can still edit records, close work, and remove assignments or links.
-- Verify with tests/security/run.sh on isolated Postgres.
-- Roll back with sql/rollback/zella_record_private_access_guard_rollback.sql.

begin;

-- The guard below relies on the current private-read predicate, including undated linked work.
do $$
begin
  if (select md5(prosrc) from pg_proc where oid = to_regprocedure('public.zella_can_read_record_secrets(uuid)'))
      is distinct from 'cfeace7ba7882c31ebb3f3eb92563d9c' then
    raise exception 'VERSION_MISMATCH: unexpected record private-read predicate';
  end if;
end $$;

create or replace function public.zella_guard_record_private_access() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.assigned_to is null or new.archived_at is not null then return new; end if;

  if tg_op = 'UPDATE' and
      row(new.business_id, new.type_key, new.assigned_to, new.archived_at, new.closed_at, new.due_at, new.data)
      is not distinct from
      row(old.business_id, old.type_key, old.assigned_to, old.archived_at, old.closed_at, old.due_at, old.data) then
    return new;
  end if;

  -- This checks the request identity even when a SECURITY DEFINER RPC is doing the write.
  if public.zella_has_role(new.business_id, array['owner', 'admin', 'manager']) then return new; end if;

  -- Direct access applies even to closed records and records with no links.
  if tg_op = 'INSERT' or old.assigned_to is distinct from new.assigned_to
      or old.business_id is distinct from new.business_id or old.archived_at is not null then
    raise exception 'NOT_ALLOWED:RECORD_PRIVATE_ACCESS';
  end if;

  -- Linked work can grant access later as time passes, so protect the inputs even
  -- outside today's window. A close or link removal can only take access away.
  if new.closed_at is null and exists (
    select 1 from public.crm_record_types t
    cross join lateral jsonb_array_elements(t.fields) f
    where t.business_id = new.business_id and t.key = new.type_key
      and f ->> 'type' = 'record' and new.data ->> (f ->> 'key') is not null
      and (old.closed_at is not null or old.due_at is distinct from new.due_at
           or old.type_key is distinct from new.type_key
           or (old.data ->> (f ->> 'key')) is distinct from (new.data ->> (f ->> 'key')))
  ) then
    raise exception 'NOT_ALLOWED:RECORD_PRIVATE_ACCESS';
  end if;

  return new;
end $$;

revoke execute on function public.zella_guard_record_private_access() from public, anon, authenticated;
drop trigger if exists zella_guard_record_private_access on public.crm_records;
create trigger zella_guard_record_private_access before insert or update on public.crm_records
for each row execute function public.zella_guard_record_private_access();

commit;
