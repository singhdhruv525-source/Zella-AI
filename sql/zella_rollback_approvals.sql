-- Zella Voice: undoing a security rule needs a Zella Voice owner's approval (owner decision D-119, 5 Dec 2026; replaces
-- CodeRabbit PRs #245 and #242; NN-10, SEC-9, SEC-18, DB-4, DB-13, ARC-7).
--
-- WHY: some rollbacks put back a weaker security rule (sql/rollback/zella_admin_mfa_enrollment_rollback.sql lets an
-- admin add a second authenticator without a fresh code again; sql/rollback/zella_platform_approvers_rollback.sql
-- brings back the approval rules from before the owner and the partner). The owner decided: keep an undo (NN-10), but it
-- refuses unless a Zella Voice owner approved that specific rollback, and the undo is audited, so a security rule is
-- never reversed silently. Never a free-text bypass.
--
-- WHAT:
--   1. Table rollback_approvals (platform owned, no business_id, TEN-10; server only: row security on, no policies, no
--      grants, the service role included, which bypasses row security): one row per approval, for one guarded rollback (migration), by one owner (approved_by), with a reason,
--      valid 24 hours (expires_at), used once (used_at, used_by: the database role that ran the rollback). At most one
--      open approval per rollback.
--   2. zella_rollback_approve(actor, migration, reason), server only (owner-provision-business rollback_approve, with a
--      fresh two step code): only a Zella Voice owner (the owner or the partner, D-80: sql/zella_platform_approvers.sql's
--      zella_platform_is_approver once that file is applied, the zella_owner role before it; OWNER_REQUIRED otherwise),
--      only a guarded rollback (ROLLBACK_NOT_GUARDED), a reason of 3 to 300 characters (REASON_REQUIRED), one open
--      approval at a time (ROLLBACK_ALREADY_APPROVED; an expired one is closed first, used_by 'expired', and so is one whose
--      giver is no longer a Zella Voice owner, used_by 'approver_not_owner', since it can never be used). Audited:
--      platform.rollback_approved.
--   3. zella_rollback_approval_use(migration), for the rollback scripts only (no grants: they run as the database
--      owner): takes the open, unexpired approval whose giver is still a Zella Voice owner, marks it used and audits the
--      run (platform.rollback_run, with the approving owner). Otherwise ROLLBACK_NOT_APPROVED and the rollback changes
--      nothing. Expiry is checked at the moment of use (clock_timestamp), so an approval that expires while a rollback
--      waits for its locks doesn't count. A guarded rollback calls it only when it has something to undo, so running it
--      again is still safe, and first checks that this function and zella_rollback_owner are this file's versions (md5),
--      so a replaced check can never let it run.
--   Guarded rollbacks: zella_admin_mfa_enrollment, zella_platform_approvers.
--
-- ISOLATION AND LOCKS: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Approving and using
-- take their own lock (zella_rollback_approvals), so two never cross.
-- VERSION GUARD (DB-3): each function absent or this file's (md5), the table absent or this file's shape; otherwise
-- VERSION_MISMATCH and nothing changes. Needs production's zella_actor_role and zella_actor_audit.
-- SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: only the Zella Voice owners approve a guarded rollback; nobody else, and nothing in the app,
-- can read or change the table.
-- VERIFY: tests/rollback_approvals/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_rollback_approvals_rollback.sql. It refuses while a guarded file, or any part
-- of one, is still installed (its undo would be lost); it drops the functions, and the table while it has no rows (a used approval is
-- part of the record and is kept, like platform_partner in sql/zella_platform_approvers.sql).
-- DEPLOY: database only, with the owner's approval (NN-4), and owner-provision-business with rollback_approve. Before the
-- guarded files (docs/admin/DEPLOY_ORDER.md).
-- Rules: NN-10, NN-4, SEC-5, SEC-7, SEC-9, SEC-18, DB-1 to DB-4, DB-13, TEN-10, ARC-7.
begin;

do $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed (it is %)', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  mine constant jsonb := '{
    "public.zella_rollback_approve(uuid,text,text)": "4772fd23298a0083112cbf8ecff1853f",
    "public.zella_rollback_approval_use(text)": "b28d1dba915e99f66593172dee551935",
    "public.zella_rollback_owner(uuid)": "1f8da0f78f63a610dfcf2f8bf419c681"
  }';
  s text;
begin
  if to_regprocedure('public.zella_actor_role(uuid)') is null or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for s in select jsonb_object_keys(mine) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
  if to_regclass('public.rollback_approvals') is not null and (select string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod), ',' order by a.attnum)
       from pg_attribute a where a.attrelid = to_regclass('public.rollback_approvals') and a.attnum > 0 and not a.attisdropped)
     <> 'id:uuid,migration:text,approved_by:uuid,reason:text,approved_at:timestamp with time zone,expires_at:timestamp with time zone,used_at:timestamp with time zone,used_by:text' then
    raise exception 'VERSION_MISMATCH: rollback_approvals is not this file''s table';
  end if;
end $$;

create table if not exists public.rollback_approvals (
  id uuid primary key default gen_random_uuid(),
  migration text not null check (migration in ('zella_admin_mfa_enrollment', 'zella_platform_approvers')),
  approved_by uuid not null,
  reason text not null check (length(btrim(reason)) between 3 and 300),
  approved_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at timestamptz,
  used_by text,
  check (expires_at > approved_at),
  check ((used_at is null) = (used_by is null))
);
create unique index if not exists rollback_approvals_one_open on public.rollback_approvals (migration) where used_at is null;
alter table public.rollback_approvals enable row level security;
revoke all on public.rollback_approvals from public, anon, authenticated, service_role;   -- service_role bypasses row security: no direct access at all

-- the one owner rule (ARC-7): the D-80 rule where it exists (called by name only then), the owner role before it
create or replace function public.zella_rollback_owner(p_actor uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare v boolean;
begin
  if p_actor is null then return false; end if;
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is not null then
    execute 'select public.zella_platform_is_approver($1)' into v using p_actor;
  else
    v := public.zella_actor_role(p_actor) is not distinct from 'zella_owner';
  end if;
  return coalesce(v, false);
end $$;
revoke all on function public.zella_rollback_owner(uuid) from public, anon, authenticated, service_role;

create or replace function public.zella_rollback_approve(p_actor uuid, p_migration text, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_reason text := left(btrim(coalesce(p_reason, '')), 300); r public.rollback_approvals;
begin
  if not public.zella_rollback_owner(p_actor) then raise exception 'OWNER_REQUIRED'; end if;
  if p_migration is null or p_migration not in ('zella_admin_mfa_enrollment', 'zella_platform_approvers') then
    raise exception 'ROLLBACK_NOT_GUARDED';
  end if;
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_rollback_approvals', 0));
  update public.rollback_approvals set used_at = clock_timestamp(), used_by = 'expired'
   where migration = p_migration and used_at is null and expires_at <= clock_timestamp();
  -- an approval whose giver is no longer a Zella Voice owner can never be used: close it so it never blocks a new one
  update public.rollback_approvals set used_at = clock_timestamp(), used_by = 'approver_not_owner'
   where migration = p_migration and used_at is null and not public.zella_rollback_owner(approved_by);
  if exists (select 1 from public.rollback_approvals where migration = p_migration and used_at is null) then
    raise exception 'ROLLBACK_ALREADY_APPROVED';
  end if;
  insert into public.rollback_approvals (migration, approved_by, reason, expires_at)
  values (p_migration, p_actor, v_reason, now() + interval '24 hours') returning * into r;
  perform public.zella_actor_audit(p_actor, 'platform.rollback_approved', 'rollback_approval', r.id, null, null,
    jsonb_build_object('migration', p_migration, 'reason', v_reason, 'expires_at', r.expires_at));
  return jsonb_build_object('id', r.id, 'migration', p_migration, 'expires_at', r.expires_at);
end $$;
revoke all on function public.zella_rollback_approve(uuid, text, text) from public, anon, authenticated;
grant execute on function public.zella_rollback_approve(uuid, text, text) to service_role;

create or replace function public.zella_rollback_approval_use(p_migration text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.rollback_approvals;
begin
  perform pg_advisory_xact_lock(hashtextextended('zella_rollback_approvals', 0));
  select * into r from public.rollback_approvals
   where migration = p_migration and used_at is null and expires_at > clock_timestamp()   -- now, not when a waiting rollback began
     for update;
  if not found or not public.zella_rollback_owner(r.approved_by) then
    raise exception 'ROLLBACK_NOT_APPROVED: a Zella Voice owner approves this rollback first (owner-provision-business rollback_approve, valid 24 hours, used once; owner decision D-119). Nothing was changed.';
  end if;
  update public.rollback_approvals set used_at = clock_timestamp(), used_by = session_user where id = r.id;
  perform public.zella_actor_audit(r.approved_by, 'platform.rollback_run', 'rollback_approval', r.id, null, null,
    jsonb_build_object('migration', p_migration, 'run_by', session_user, 'approved_at', r.approved_at));
  return r.id;
end $$;
revoke all on function public.zella_rollback_approval_use(text) from public, anon, authenticated, service_role;

do $$
declare
  mine constant jsonb := '{
    "public.zella_rollback_approve(uuid,text,text)": "4772fd23298a0083112cbf8ecff1853f",
    "public.zella_rollback_approval_use(text)": "b28d1dba915e99f66593172dee551935",
    "public.zella_rollback_owner(uuid)": "1f8da0f78f63a610dfcf2f8bf419c681"
  }';
  s text;
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: % is not this file''s version', s; end if;
  end loop;
end $$;

commit;
