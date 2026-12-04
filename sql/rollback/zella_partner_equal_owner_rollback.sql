-- Rollback of sql/zella_partner_equal_owner.sql: the 23 functions go back exactly as archived (the owner role alone is
-- "the owner" again), the triggers zella_owner_change_guard, zella_keep_an_owner_partner and
-- zella_keep_an_owner_partner_turn and their functions are dropped, and platform_access_requests gets its earlier
-- constraints back. Refuses, changing nothing:
--   ROLLBACK_DRIFT when a function is neither this file's version nor the original (a later migration changed it: roll
--   that back first), or an original is missing from the archive;
--   ROLLBACK_OPEN_OWNER_CHANGE while an owner_change request waits (decide or cancel it first: the earlier functions
--   don't know that kind);
--   ROLLBACK_NO_OWNER_ROLE when no active admin holds the owner role (review 6194759454). After this file the partner
--   may be the only owner (the owner role account stepped down through an owner_change); the earlier functions let in
--   only the owner role, so nobody could manage admins. Recovery, with the owner's written approval (NN-4): give an
--   active admin the owner role first, then roll back;
--   ROLLBACK_ONE_APPROVAL_RUN while a purge run approved by one owner (the rule of this file) waits to run (review
--   6194759454). The earlier executor runs any approved run, so it would delete data the earlier rule never approved.
--   Run it or cancel it first (zella_retention_run_cancel).
-- Runs only at read committed (ISOLATION_REQUIRED) and takes the schema change lock first.
-- Requests and audit rows are never deleted (DB-4). If an owner_change request was ever made, its row stays and so do
-- the widened constraints that allow it (a notice says so; a documented exception, sql/rollback/README.md); every other
-- constraint is exactly as before. Safe to run twice.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare k record; d text; m text; n integer := 0;
  known constant jsonb := '{
    "public.zella_is_zella_owner()": ["7f3545871d9436833f3dcccd72fad142", "df31734e7f0ee5c53879ddbb0a8fa713"],
    "public.zella_admin_can(text)": ["def995569553240e618936c0e2e753da", "4f83b60873253279ab837f925db615c9"],
    "public.zella_actor_can(uuid,text)": ["22a35fae85afbe6926c8bda79f4d0a80", "f36d2545a76d6acf65e9e9a9d63b26c3"],
    "public.is_platform_admin()": ["55b44dea8b9e2cb23a0fc1912ae614d2", "1f56a30714f62d36d1415620d10c5dae"],
    "public.zella_retention_policy_set(uuid,text,integer,text,text)": ["dd3f7ba07966beb77b57e0354a3ad345", "8113f3a44c4357b9bf8789127d18f9b8"],
    "public.zella_retention_switch_set(uuid,boolean,text)": ["fce745114b992f3977beae3a74876f46", "845155583060c067cb9db70a9e0d4c99"],
    "public.zella_legal_hold_release(uuid,uuid,text)": ["906697b3714e1fcebe61a7ae74cc49b0", "6fc3760dee1bb9ea16167c24d89924c8"],
    "public.zella_recording_legal_set(uuid,boolean,text,text)": ["83bfdee3e86d2829ba3f68de02a7e7f0", "675ef5b4b57a97652cdf55f2984fb2cb"],
    "public.zella_retention_run_approve(uuid,uuid,text)": ["eb2ce3685d80968db535e35930b93a93", "d6b4c3c66cd797a382c094ec1e687c43"],
    "public.zella_admin_refund_decide(uuid,boolean,text)": ["99ef0dbd48fd24a1b9ef2aaa553a322f", "acb1ca38aaabe00fc5a79da20fef93d0"],
    "public.zella_admin_refund_raise(uuid,bigint,text)": ["35634947680c18b9324a029c6490695e", "1664c09e4a02bc209b13a052accd1387"],
    "public.zella_export_decide(uuid,uuid,boolean,text)": ["d629f795bb5d2cdbfe5f35ae7d3cc153", "e013809207adebb82884b2632155f9dd"],
    "public.zella_delete_draft_business(uuid,uuid,text,text)": ["f41314ca882166483c8e1d8f8cbc6bae", "adf46ff14e17b8c53afd18f9985c4969"],
    "public.zella_setup_voice_apply(uuid,text,uuid)": ["b2b29c7f4aa337003b0854235e73ce6b", "3d617d472c5f867b8febd2b9c3bc2a77"],
    "public.zella_claim_admin_alert_email(integer)": ["b73e43f58bbaf3cc2a939b8e142d1fea", "60b4fb93165486abed9b1aca95356308"],
    "public.zella_keep_an_owner_trg()": ["70c818f1d3c5a06094800c067807d32b", "38d0efc82f27cb525c2dd4b9d51033c1"],
    "public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)": ["e89b14b3cc486389828446775f0a7d92", "126a589f0cecf4c799b51ef718125f9b"],
    "public.zella_platform_partner_set(uuid,uuid,text)": ["de56bfb81c7e6f539e3c28db8c2684fd", "7e280200a233711894167635282d05e6"],
    "public.zella_platform_approvers(uuid)": ["2ee94d48d54632aa6f7d64fef2c61c70", "a5f391ab2dd5134195eb767f2b67db1b"],
    "public.zella_access_request(uuid,text,uuid,text,text[],text)": ["0399c5934496373a09f3c3557582c077", "3cfd9cf130318b9606f761c2d57d0d38"],
    "public.zella_access_decide(uuid,uuid,boolean,text)": ["b3d7d677a5b5018dcf6e9399d29caade", "647a1a15d2b7421d94fa9c639e8ef8f5"],
    "public.zella_access_cancel(uuid,uuid)": ["0d9a183ff690938e2ef1fc8edc9208e5", "74ce107666ba34f46d59ddab9072bcb6"],
    "public.zella_access_requests(uuid)": ["0a96038ccb5755f10e31f805aa0a3adc", "c612a0edf415f9551cb1ef266913ae7f"]
  }';
begin
  -- the same turn every owner removal takes, so nothing removes an owner while the rules change back
  perform pg_advisory_xact_lock(hashtext('zella_keep_an_owner'));
  -- every function checked before any is changed
  for k in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(known) loop
    m := case when to_regprocedure(k.sig) is null then null else md5(pg_get_functiondef(k.sig::regprocedure)) end;
    if m is null or m not in (k.before, k.after) then raise exception 'ROLLBACK_DRIFT: % is not the version zella_partner_equal_owner.sql made', k.sig; end if;
    if m = k.after and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_partner_equal_owner' and a.signature = k.sig and a.definition_md5 = k.before) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', k.sig;
    end if;
  end loop;
  if to_regclass('public.platform_access_requests') is not null
     and exists (select 1 from public.platform_access_requests where kind = 'owner_change' and status = 'requested') then
    raise exception 'ROLLBACK_OPEN_OWNER_CHANGE: an owner_change request waits; decide or cancel it first';
  end if;
  -- under the turn above, so no owner removal can commit between this check and the functions going back
  if not exists (select 1 from public.platform_admins where role = 'zella_owner' and coalesce(is_active, false)) then
    raise exception 'ROLLBACK_NO_OWNER_ROLE: no active admin holds the owner role; with the owner''s written approval give one the owner role first';
  end if;
  if to_regclass('public.retention_purge_runs') is not null and exists (
       select 1 from public.retention_purge_runs where status = 'approved' and (owner_approved_by is null or second_approved_by is null)) then
    raise exception 'ROLLBACK_ONE_APPROVAL_RUN: a purge run approved by one owner waits to run; run it or cancel it first';
  end if;
  for k in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(known) loop
    if md5(pg_get_functiondef(k.sig::regprocedure)) = k.before then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_partner_equal_owner' and signature = k.sig and definition_md5 = k.before;
    execute d;
    n := n + 1;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_partner_equal_owner';
end $$;

drop trigger if exists zella_owner_change_guard on public.platform_admins;
drop trigger if exists zella_keep_an_owner_partner on public.platform_partner;
drop trigger if exists zella_keep_an_owner_partner_turn on public.platform_partner;
drop function if exists public.zella_owner_change_guard();
drop function if exists public.zella_keep_an_owner_partner_trg();

do $$
begin
  if exists (select 1 from public.platform_access_requests where kind = 'owner_change') then
    raise notice 'platform_access_requests keeps its owner_change rows, so its widened constraints stay (they allow the earlier kinds exactly as before)';
    return;
  end if;
  alter table public.platform_access_requests drop constraint if exists platform_access_requests_kind_check;
  alter table public.platform_access_requests add constraint platform_access_requests_kind_check check (kind in ('owner_role', 'role_permissions'));
  alter table public.platform_access_requests drop constraint if exists platform_access_requests_shape;
  alter table public.platform_access_requests add constraint platform_access_requests_shape check (
    (kind = 'owner_role' and target_user is not null and target_role is null and permissions is null)
    or (kind = 'role_permissions' and target_user is null and target_role is not null and permissions is not null));
end $$;

commit;
