-- Rollback of sql/zella_admin_access_safety.sql: removes the guards and the functions, and puts the role default back
-- to super_admin (the state before the file). platform_access_requests and every request in it are kept (a rollback
-- never deletes data); it stays server only and applying the file again uses it. The can_approve column is dropped only
-- while no admin has it; otherwise ROLLBACK_DRIFT (an owner's choice would be lost), as when an open request is
-- waiting or a function differs from that file's version. The audit trail stays in audit_logs. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_actor_is_approver(uuid)": "f255e089602bf18745a4d0a2a5deae90",
    "public.zella_admin_access_guard()": "a65b10b660c494d59ee9fc6ffc834ecb",
    "public.zella_role_permissions_guard()": "1b6cfbc127b29fea1f732e3d8a64ece6",
    "public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)": "97ecd4a86bba3e36992d08098f7d8e04",
    "public.zella_access_request(uuid,text,uuid,text,text[],text)": "0399c5934496373a09f3c3557582c077",
    "public.zella_access_decide(uuid,uuid,boolean,text)": "b3d7d677a5b5018dcf6e9399d29caade",
    "public.zella_access_cancel(uuid,uuid)": "0d9a183ff690938e2ef1fc8edc9208e5",
    "public.zella_access_requests(uuid)": "0a96038ccb5755f10e31f805aa0a3adc"
  }';
begin
  lock table public.platform_admins in share row exclusive mode;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_admin_access_safety.sql', f.sig;
    end if;
  end loop;
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
              and p.prosrc like '%zella_actor_is_approver%'
              and not (p.oid = any (array(select to_regprocedure(k)::oid from jsonb_object_keys(mine) k where to_regprocedure(k) is not null)))) then
    raise exception 'ROLLBACK_DRIFT: other functions use zella_actor_is_approver; roll back the later migrations first';
  end if;
end $$;

do $$
declare v_any boolean := false;
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'platform_admins' and column_name = 'can_approve') then
    execute 'select exists (select 1 from public.platform_admins where can_approve)' into v_any;
  end if;
  if v_any then raise exception 'ROLLBACK_DRIFT: an approving admin exists (can_approve); a Zella Voice owner removes it first'; end if;
  if to_regclass('public.platform_access_requests') is not null then
    execute 'select exists (select 1 from public.platform_access_requests where status = ''requested'' and expires_at >= now())' into v_any;
    if v_any then raise exception 'ROLLBACK_DRIFT: a request is waiting for a second person; decide or cancel it first'; end if;
  end if;
end $$;

drop trigger if exists zella_admin_access_guard on public.platform_admins;
drop trigger if exists zella_role_permissions_guard on public.platform_role_permissions;
drop function if exists public.zella_access_requests(uuid);
drop function if exists public.zella_access_cancel(uuid, uuid);
drop function if exists public.zella_access_decide(uuid, uuid, boolean, text);
drop function if exists public.zella_access_request(uuid, text, uuid, text, text[], text);
drop function if exists public.zella_admin_access_set(uuid, uuid, text, boolean, text, boolean, text, boolean);
drop function if exists public.zella_role_permissions_guard();
drop function if exists public.zella_admin_access_guard();
drop function if exists public.zella_actor_is_approver(uuid);
alter table public.platform_admins drop column if exists can_approve;
alter table public.platform_admins alter column role set default 'super_admin';

commit;
