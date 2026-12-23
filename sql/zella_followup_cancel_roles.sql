-- Zella Voice: who may cancel a waiting follow-up (ARCHITECTURE section 27, D-91, D-231, TEN-9; found 23 Dec 2026).
-- WHAT WAS WRONG: zella_cancel_followup_task let every active member, viewers included, cancel any follow-up of the business.
-- WHAT IT DOES: owners, Admins and managers may; staff only when the customer is assigned to them (NOT_YOURS otherwise, someone nobody
--   has included, as for callbacks); viewers and other businesses never (NOT_ALLOWED). No screen calls it today.
-- VERSION GUARD (DB-3): production's version or this file's; the original in zella_function_archive.
-- TESTS: tests/followup_cancel_roles/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_followup_cancel_roles_rollback.sql.
-- Read committed only, under the zella_schema_change lock, 2 second lock wait, safe to run twice (DB-2). Grants unchanged.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_cancel_followup_task(uuid)": [
        "b10d95d9c62a1e4e7228adb621ffe3c9",
        "dd345e12fe2554e01d73399134285be9"
    ]
  }';   -- production's version, this file's
  made constant jsonb := '{}';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_followup_cancel_roles', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_followup_cancel_roles' and z.signature = s
                    and z.definition_md5 = known -> s ->> 0 and md5(z.definition) = known -> s ->> 0) then
      raise exception 'VERSION_MISMATCH: the archived original of % is missing or different', s;
    end if;
  end loop;
end $$;

CREATE OR REPLACE FUNCTION public.zella_cancel_followup_task(p_task_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_business uuid; v_customer uuid;
begin
  select business_id, customer_id into v_business, v_customer from public.followup_tasks where id = p_task_id;
  /* zella_followup_cancel_roles (section 27, lead-call sequences and callbacks): owners, Admins and managers; staff only for a
     customer assigned to them (D-91, D-231); viewers never */
  if v_business is null or not public.zella_has_role(v_business, array['owner', 'admin', 'manager', 'staff']) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_has_role(v_business, array['owner', 'admin', 'manager'])
     and not exists (select 1 from public.customers c where c.id = v_customer and c.business_id = v_business and c.assigned_to = auth.uid()) then
    raise exception 'NOT_YOURS';
  end if;
  update public.followup_tasks
     set status = 'cancelled', outcome = 'cancelled_by_team', completed_at = now(), updated_at = now()
   where id = p_task_id and status = 'pending';
  return found;
end;
$function$;

-- each came out as this file's version, or nothing changes
do $$
declare s text;
  want constant jsonb := '{
    "public.zella_cancel_followup_task(uuid)": "dd345e12fe2554e01d73399134285be9"
  }';
begin
  for s in select jsonb_object_keys(want) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> want ->> s then raise exception 'VERSION_MISMATCH: % came out different', s; end if;
  end loop;
end $$;
commit;
