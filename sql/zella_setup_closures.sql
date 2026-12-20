-- Zella Voice: closed days in Create Business (owner, 14 Dec 2026: step 5, "Closed days" in the approved mock-up).
--   A Zella Voice admin setting up a business isn't a member of it, so the members' own functions refuse them. Admins get
--   their own audited functions with a named permission (TEN-6), and both share one copy of the rules (ARC-7):
--   1. zella_closure_insert and zella_closure_remove (new, private, no one may call them directly): the checks a closed
--      day has always had (valid dates, not in the past, at most a year, special hours in order), the row, and its
--      audit record with whoever acted (DB-13).
--   2. zella_add_business_closure and zella_delete_business_closure (replaced): the same role check as before (owner,
--      admin or manager of that business), then the shared rules. Same answers, same audit rows.
--   3. zella_setup_closures (businesses.view), zella_setup_closure_add and zella_setup_closure_delete (businesses.manage)
--      (new, server only, called by owner-provision-business with the signed in admin as the actor): a closure is
--      removed only from the business it belongs to; another business's reads as not found (NN-1, TEN-3).
-- Every replaced function must be exactly the version this file was written against, or already this file's;
-- otherwise VERSION_MISMATCH. Both are archived first (zella_function_archive). Safe to run twice. Read committed,
-- under the zella_schema_change lock. No table or row changes. Needs the owner's approval (NN-4), with the
-- owner-provision-business deploy that calls the new functions. Verify: tests/setup_closures/run.sh. Rollback:
-- sql/rollback/zella_setup_closures_rollback.sql (exact; ROLLBACK_DRIFT if a function changed after this file).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.business_closures') is null or to_regclass('public.audit_logs') is null
     or to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regprocedure('public.zella_has_role(uuid,text[])') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- new functions: absent, or exactly this file's
  for f in select * from (values
      ('public.zella_closure_insert(uuid,uuid,date,date,text,time,time)', 'd7dbe2dfb1ff947f9286ec4b71d9dd5b'),
      ('public.zella_closure_remove(business_closures,uuid)', 'd252f3d8750119a2635214b3533fa599'),
      ('public.zella_setup_closures(uuid,uuid)', '2c674b2f106b906c356ddd0305a2e7f2'),
      ('public.zella_setup_closure_add(uuid,uuid,date,date,text,time,time)', '9caa512364bdf26a81b494b1f525c6ab'),
      ('public.zella_setup_closure_delete(uuid,uuid,uuid)', '5383bf086457797db0a7363c19e64d63')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  -- replaced functions: the version this file was written against, or already this file's
  for f in select * from (values
      ('public.zella_add_business_closure(uuid,date,date,text,time,time)', 'ed6cfe5082aa4d29542120f3b367eafa', '176b27dd818f638265fef6da9cbc1df2'),
      ('public.zella_delete_business_closure(uuid)', '95d41f0d14420b6890103e3d907d91ed', 'e89da8dc57bdc01ec8aa16d974da6dcf')) v(sig, was, want) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) not in (f.was, f.want) then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against', f.sig;
    end if;
  end loop;
end $$;

-- archive the replaced functions (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_setup_closures', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_add_business_closure(uuid,date,date,text,time,time)', 'public.zella_delete_business_closure(uuid)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) in ('ed6cfe5082aa4d29542120f3b367eafa', '95d41f0d14420b6890103e3d907d91ed')
on conflict (migration, signature) do nothing;

-- 1. the rules for a closed day, once (ARC-7): checks, the row and its audit record (DB-13), for whoever is acting
CREATE OR REPLACE FUNCTION public.zella_closure_insert(p_business_id uuid, p_user uuid, p_starts_on date, p_ends_on date, p_label text, p_opens time without time zone, p_closes time without time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_label text := coalesce(nullif(left(trim(coalesce(p_label, '')), 80), ''), 'Closed');
begin
  if p_starts_on is null or p_ends_on is null or p_ends_on < p_starts_on then raise exception 'BAD_DATES'; end if;
  -- the business's own today (zella_business_clock, applied before this file), never the server's date
  if p_ends_on < public.zella_business_today(p_business_id) then raise exception 'IN_THE_PAST'; end if;
  if p_ends_on - p_starts_on > 366 then raise exception 'BAD_DATES'; end if;
  if (p_opens is null) <> (p_closes is null) or (p_opens is not null and p_closes <= p_opens) then raise exception 'BAD_HOURS'; end if;
  insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes)
  values (p_business_id, p_starts_on, p_ends_on, v_label, p_opens, p_closes)
  returning id into v_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, p_user, 'business.closure_added', 'business_closure', v_id,
          jsonb_build_object('starts_on', p_starts_on, 'ends_on', p_ends_on, 'label', v_label));
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_closure_remove(p_closure public.business_closures, p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.business_closures where id = p_closure.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data)
  values (p_closure.business_id, p_user, 'business.closure_removed', 'business_closure', p_closure.id,
          jsonb_build_object('starts_on', p_closure.starts_on, 'ends_on', p_closure.ends_on, 'label', p_closure.label));
  return true;
end $function$;

-- 2. the business's own owner, admins and managers: the same checks as before, through the shared rules
CREATE OR REPLACE FUNCTION public.zella_add_business_closure(p_business_id uuid, p_starts_on date, p_ends_on date, p_label text DEFAULT 'Closed'::text, p_opens time without time zone DEFAULT NULL::time without time zone, p_closes time without time zone DEFAULT NULL::time without time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) or auth.uid() is null then raise exception 'NOT_ALLOWED'; end if;
  return public.zella_closure_insert(p_business_id, auth.uid(), p_starts_on, p_ends_on, p_label, p_opens, p_closes);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_delete_business_closure(p_closure_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.business_closures;
begin
  select * into c from public.business_closures where id = p_closure_id for update;
  if not found then return false; end if;
  if not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) or auth.uid() is null then raise exception 'NOT_ALLOWED'; end if;
  return public.zella_closure_remove(c, auth.uid());
end $function$;

-- 3. Zella Voice admins in Create Business (TEN-6): server only, the acting admin named and checked, the business the
--    closure belongs to taken from its row (TEN-3)
CREATE OR REPLACE FUNCTION public.zella_setup_closures(p_actor uuid, p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not coalesce(public.zella_actor_can(p_actor, 'businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'starts_on', c.starts_on, 'ends_on', c.ends_on, 'label', c.label,
                                                        'opens', c.opens, 'closes', c.closes) order by c.starts_on, c.id)
                     from (select * from public.business_closures where business_id = p_business_id and ends_on >= current_date - 1
                           order by starts_on, id limit 100) c), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_setup_closure_add(p_actor uuid, p_business_id uuid, p_starts_on date, p_ends_on date, p_label text, p_opens time without time zone, p_closes time without time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  perform 1 from public.businesses where id = p_business_id and cancelled_at is null for update;
  if not found then raise exception 'BUSINESS_NOT_FOUND'; end if;
  return public.zella_closure_insert(p_business_id, p_actor, p_starts_on, p_ends_on, p_label, p_opens, p_closes);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_setup_closure_delete(p_actor uuid, p_business_id uuid, p_closure_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.business_closures;
begin
  if not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.business_closures where id = p_closure_id for update;
  -- another business's closure reads as not found, never as someone else's (NN-1)
  if not found or c.business_id is distinct from p_business_id then raise exception 'NOT_FOUND'; end if;
  return public.zella_closure_remove(c, p_actor);
end $function$;

-- who may run what (SEC-6, SEC-7): the shared rules nobody directly; the admin functions the server only; the members'
-- functions keep their grants (CREATE OR REPLACE keeps them)
revoke all on function public.zella_closure_insert(uuid, uuid, date, date, text, time, time) from public, anon, authenticated, service_role;
revoke all on function public.zella_closure_remove(public.business_closures, uuid) from public, anon, authenticated, service_role;
revoke all on function public.zella_setup_closures(uuid, uuid) from public, anon, authenticated;
revoke all on function public.zella_setup_closure_add(uuid, uuid, date, date, text, time, time) from public, anon, authenticated;
revoke all on function public.zella_setup_closure_delete(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_setup_closures(uuid, uuid) to service_role;
grant execute on function public.zella_setup_closure_add(uuid, uuid, date, date, text, time, time) to service_role;
grant execute on function public.zella_setup_closure_delete(uuid, uuid, uuid) to service_role;

-- every function is now exactly this file's
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_closure_insert(uuid,uuid,date,date,text,time,time)', 'd7dbe2dfb1ff947f9286ec4b71d9dd5b'),
      ('public.zella_closure_remove(business_closures,uuid)', 'd252f3d8750119a2635214b3533fa599'),
      ('public.zella_setup_closures(uuid,uuid)', '2c674b2f106b906c356ddd0305a2e7f2'),
      ('public.zella_setup_closure_add(uuid,uuid,date,date,text,time,time)', '9caa512364bdf26a81b494b1f525c6ab'),
      ('public.zella_setup_closure_delete(uuid,uuid,uuid)', '5383bf086457797db0a7363c19e64d63'),
      ('public.zella_add_business_closure(uuid,date,date,text,time,time)', '176b27dd818f638265fef6da9cbc1df2'),
      ('public.zella_delete_business_closure(uuid)', 'e89da8dc57bdc01ec8aa16d974da6dcf')) v(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.sig;
    end if;
  end loop;
end $$;
commit;
