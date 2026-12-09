-- Zella Voice: undo sql/zella_admin_staff_invite.sql exactly (#169 rebuild R8): drops zella_admin_staff_invite,
-- zella_admin_staff_invite_finalize and the index business_invitations_one_open_staff (and the reasons table's row in
-- payment_stop_tables with the table; the list itself only when this file made it), and puts production's
-- zella_team_capacity_trg back exactly. Every invitation and audit row
-- is kept (DB-4): an invitation made while it was applied stays as it is and can still be accepted, cancelled or sent
-- again from the business app. Roll back sql/zella_admin_staff_invite_manage.sql first (its functions use the index's
-- rule), and deploy the previous owner-provision-business, staff-invite and web build first. A function that isn't
-- this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under the
-- zella_schema_change lock. Verify: tests/admin_staff_invite/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_staff_invite(uuid,uuid,text,text,text,text)": "6cbd53fd5d77d21b982266147d787fd3",
    "public.zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)": "0d0b2b5af3646226d4370cca57a8878f",
    "public.zella_admin_staff_invitation_reasons(uuid,uuid,uuid)": "da7e5d40f11c8ef2a3769a3230162dbc",
    "public.zella_admin_staff_invite_send_step(uuid,uuid,jsonb)": "30f46106b6dcc02ceba142bb7c451863",
    "public.zella_admin_staff_invite_hold_subscription(uuid)": "56956df01a69234849f973172b7e65bb"
  }';
begin
  -- sql/zella_admin_staff_invite_manage.sql's Send again uses this file's functions: roll it back first
  if to_regprocedure('public.zella_admin_staff_invite_resend(uuid,uuid,uuid,text,jsonb)') is not null then
    raise exception 'ROLLBACK_IN_USE: roll back sql/zella_admin_staff_invite_manage.sql first (zella_admin_staff_invite_resend uses this file''s functions)';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_admin_staff_invite.sql installed', s;
    end if;
  end loop;
  if md5(pg_get_functiondef('public.zella_team_capacity_trg()'::regprocedure)) not in ('d093705380a780b0ff2ffece37b18ac5', '3cfa845dc9e75f1bc7ad6dd6b30dfe03') then
    raise exception 'ROLLBACK_DRIFT: zella_team_capacity_trg is not the version sql/zella_admin_staff_invite.sql installed';
  end if;
  -- the index is dropped only when it is the one this file made (its exact definition); anything else of that name stops
  -- the rollback (CodeAnt on #705)
  if to_regclass('public.business_invitations_one_open_staff') is not null
     and pg_get_indexdef(to_regclass('public.business_invitations_one_open_staff')) is distinct from
         'CREATE UNIQUE INDEX business_invitations_one_open_staff ON public.business_invitations USING btree (business_id, lower(email)) WHERE ((status = ANY (ARRAY[''pending''::text, ''sent''::text])) AND (role <> ''owner''::text))' then
    raise exception 'ROLLBACK_DRIFT: business_invitations_one_open_staff is not the index sql/zella_admin_staff_invite.sql made';
  end if;
end $$;
drop function if exists public.zella_admin_staff_invite(uuid, uuid, text, text, text, text);
drop function if exists public.zella_admin_staff_invite_finalize(uuid, uuid, uuid, boolean);
drop function if exists public.zella_admin_staff_invitation_reasons(uuid, uuid, uuid);
drop function if exists public.zella_admin_staff_invite_send_step(uuid, uuid, jsonb);
drop function if exists public.zella_admin_staff_invite_hold_subscription(uuid);
-- the reasons table only while it is empty: a reason already given is never lost (DB-4); a later run drops it once
-- a person has kept them elsewhere and emptied it
do $$ begin
  if to_regclass('public.staff_invitation_admin_reasons') is not null then
    if exists (select 1 from public.staff_invitation_admin_reasons) then
      raise notice 'staff_invitation_admin_reasons kept: it holds reasons (DB-4)';
    else
      drop table public.staff_invitation_admin_reasons;
    end if;
  end if;
  -- the failed payment stop's list: the reasons table's row goes with the table (kept while the table is), and the list
  -- itself only when this file made it: empty and #676's guard not there (#676 keeps it otherwise)
  if to_regclass('public.payment_stop_tables') is not null then
    if to_regclass('public.staff_invitation_admin_reasons') is null then
      delete from public.payment_stop_tables where table_name = 'staff_invitation_admin_reasons';
    end if;
    if to_regprocedure('public.zella_payment_stop_guard()') is null and not exists (select 1 from public.payment_stop_tables) then
      drop table public.payment_stop_tables;
    end if;
  end if;
end $$;
drop index if exists public.business_invitations_one_open_staff;
-- production's seat check, exactly (sql/baseline)
create or replace function public.zella_team_capacity_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.role <> 'owner' and not public.zella_entitlement_allows(new.business_id, 'team_members', 1) then
    raise exception 'TEAM_LIMIT_REACHED';
  end if;
  return new;
end $function$;
do $$ begin
  if md5(pg_get_functiondef('public.zella_team_capacity_trg()'::regprocedure)) <> '3cfa845dc9e75f1bc7ad6dd6b30dfe03' then
    raise exception 'ROLLBACK_FAILED: zella_team_capacity_trg is not production''s version after the rollback';
  end if;
end $$;
commit;
