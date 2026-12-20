-- Zella Voice: a business has one active owner (owner decision, 20 Dec 2026, on the one-business page mock-up: "Only
-- one owner"; rules BIZ-5, NN-6, DB-5, DB-12; ARCHITECTURE REQ-LC-06).
-- Before: nothing stopped a second active owner. A business could get one by an owner invitation accepted while it
-- already had an owner, a member's role or status written directly, or a member row moved to another business.
-- Production has one such business today (a test business with two active owners, read 20 Dec 2026).
-- Now: a membership that BECOMES an active owner (inserted as one, or its role, status or business changed so that it
-- is one) is checked when the transaction commits (a deferred constraint trigger). If its business then has more than
-- one active owner, the transaction is refused with ONE_OWNER_ONLY and nothing it did is kept. Ownership moves only by
-- an ownership transfer (zella_ownership_transfer_*), which makes the new owner and then the old owner an admin in one
-- transaction, so the check at commit sees one owner and lets it through.
-- The check runs on every path at once (the edge functions, invitation acceptance, the app's own functions and any
-- direct write), because it is on the table. A per business advisory lock makes two transactions adding an owner to
-- the same business at the same moment wait for each other, so the second one sees the first and is refused.
-- Existing rows are never rewritten (DB-5): the business that has two active owners today keeps them, and the file
-- applies over it. Only a change that makes another active owner is refused there (so a transfer on that business is
-- refused too until it has one owner). Fixing it is a separate change with the owner's approval, through the deploy
-- session. The file says how many businesses have more than one active owner when it runs (a WARNING).
-- Nothing is replaced: one new function and two new triggers, so there is nothing to archive.
-- Version guard: the function must be absent or exactly this file's (VERSION_MISMATCH otherwise); a trigger of these
-- names that is disabled or not this file's is refused (VERSION_MISMATCH). Safe to run twice. Read committed, under
-- the zella_schema_change lock.
-- Grants: the function is a trigger function only; execute is revoked from public, anon and authenticated.
-- Verify: select md5(pg_get_functiondef('public.zella_one_active_owner_check()'::regprocedure));
--   -> b20908a9bc955664a8776f4c8cd3fdc1
-- Tests: tests/one_active_owner/run.sh. Rollback: sql/rollback/zella_one_active_owner_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regclass('public.business_members') is null then raise exception 'VERSION_MISMATCH: business_members is missing'; end if;
  if (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'business_members'
       and column_name in ('business_id', 'role', 'status')) <> 3 then
    raise exception 'VERSION_MISMATCH: business_members has no business_id, role or status';
  end if;
  if to_regprocedure('public.zella_one_active_owner_check()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_one_active_owner_check()'))) <> 'b20908a9bc955664a8776f4c8cd3fdc1' then
    raise exception 'VERSION_MISMATCH: zella_one_active_owner_check is not this file''s version';
  end if;
  if exists (select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid
              where t.tgrelid = 'public.business_members'::regclass
                and t.tgname in ('zella_one_active_owner_ins', 'zella_one_active_owner_upd')
                and (p.proname <> 'zella_one_active_owner_check' or t.tgenabled <> 'O')) then
    raise exception 'VERSION_MISMATCH: a one active owner trigger is disabled or not this file''s';
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_one_active_owner_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n integer;
begin
  -- owner, 20 Dec 2026: one active owner per business; ownership moves only by a transfer. Checked at commit (the
  -- trigger is deferred), so a transfer's two updates in one transaction pass. The lock makes two transactions adding
  -- an owner to the same business wait for each other; the count runs after it, so the second sees the first.
  perform pg_advisory_xact_lock(hashtextextended('zella_one_active_owner:' || new.business_id::text, 0));
  select count(*) into n from public.business_members m
   where m.business_id = new.business_id and m.role = 'owner' and m.status = 'active';
  if n > 1 then
    raise exception 'ONE_OWNER_ONLY: a business has one active owner; ownership moves only by an ownership transfer'
      using errcode = 'P0001';
  end if;
  return null;
end $function$
;
revoke all on function public.zella_one_active_owner_check() from public, anon, authenticated;

drop trigger if exists zella_one_active_owner_ins on public.business_members;
drop trigger if exists zella_one_active_owner_upd on public.business_members;
create constraint trigger zella_one_active_owner_ins
  after insert on public.business_members
  deferrable initially deferred
  for each row when (new.role = 'owner' and new.status = 'active')
  execute function public.zella_one_active_owner_check();
create constraint trigger zella_one_active_owner_upd
  after update of role, status, business_id on public.business_members
  deferrable initially deferred
  for each row when (new.role = 'owner' and new.status = 'active'
    and (old.role is distinct from new.role or old.status is distinct from new.status or old.business_id is distinct from new.business_id))
  execute function public.zella_one_active_owner_check();

do $$
declare n integer;
begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_one_active_owner_check()'))) <> 'b20908a9bc955664a8776f4c8cd3fdc1' then
    raise exception 'VERSION_MISMATCH: zella_one_active_owner_check did not apply as written';
  end if;
  select count(*) into n from (select business_id from public.business_members
     where role = 'owner' and status = 'active' group by business_id having count(*) > 1) x;
  raise warning 'zella_one_active_owner: % business(es) already have more than one active owner; kept as they are (DB-5), fixing them needs the owner''s approval', n;
end $$;
commit;
