-- Zella Voice: closed days from the admin's business page (owner controls review R1; "pause for a holiday").
-- Purpose: an admin lists, adds and removes a business's closed days (business_closures) on the business's request,
-- under the same rule as the business app, so there is one rule in one function (ARC-7).
--   zella_closure_check(business, starts_on, ends_on, opens, closes) (internal, no EXECUTE for anyone): the rule.
--     Dates in the business's own time zone (businesses.timezone, America/New_York when unset, as everywhere else;
--     DB-10). BAD_DATES (missing, last before first, more than 366 days apart), IN_THE_PAST (the first day is before the
--     business's today), BAD_HOURS (special hours need both times, closing after opening), OVERLAPS (any day already
--     covered by another closure of the same business; other businesses never conflict), BAD_TIMEZONE. It takes a
--     per-business transaction lock first, so two adds at once can't both pass the overlap check.
--   zella_add_business_closure (business app, owner/admin/manager; replaced): same signature, answer and audit row as
--     before; its checks are now zella_closure_check. What changes for the business app: an overlapping closure is
--     refused (OVERLAPS), and "past" is the business's today, not the server's yesterday.
--   zella_admin_closures(business, page) (businesses.view): { business_id, timezone, today, total, page, size: 50,
--     rows: [{ id, starts_on, ends_on, label, opens, closes, created_at }] } of closures not yet over, earliest first.
--   zella_admin_closure_add(business, starts_on, ends_on, label, opens, closes, reason) (businesses.manage): the
--     business's request is the reason (5 to 300 characters, REASON_REQUIRED); NOT_FOUND, BUSINESS_CLOSED (cancelled);
--     then the rule. Audit business.closure_added (days, label, hours, reason, by platform_admin) in the same transaction.
--     Answer { id, business_id, starts_on, ends_on, label, opens, closes }.
--   zella_admin_closure_remove(business, closure, reason) (businesses.manage): NOT_FOUND when the closure is gone or
--     belongs to another business; REASON_REQUIRED. Audit business.closure_removed (what was removed, the reason).
--     Answer { id, business_id, removed: true }.
-- Who: the admin functions need a signed in platform admin with the permission (zella_admin_require) and a two step
-- sign in (MFA_REQUIRED); business members never pass. Not callable signed out (SEC-6, SEC-9). Codes: NOT_ALLOWED,
-- MFA_REQUIRED, NOT_FOUND, BUSINESS_CLOSED, REASON_REQUIRED, BAD_DATES, IN_THE_PAST, BAD_HOURS, OVERLAPS, BAD_TIMEZONE.
-- Version guard (DB-3): zella_add_business_closure must be production's version (md5 f11db821…) or this file's;
-- every new function absent or this file's version; otherwise VERSION_MISMATCH and nothing changes. Production's add is
-- kept in zella_function_archive for the rollback. Safe to run twice.
-- Verify: tests/admin_closures/run.sh. Rollback: sql/rollback/zella_admin_closures_rollback.sql (restores the add
-- exactly, drops the four new functions, keeps every closure and audit row).
-- Needs the owner's approval before it is applied to production.
begin;

do $$
declare s text; d text;
  owned constant jsonb := '{
    "public.zella_closure_check(uuid,date,date,time without time zone,time without time zone)": "9ff3fef738f6f700c316040ebf1d1a4d",
    "public.zella_admin_closures(uuid,integer)": "ff620001c1ca84c06292be9fbd97918c",
    "public.zella_admin_closure_add(uuid,date,date,text,time without time zone,time without time zone,text)": "d73256d3137af259a995f9306a4ea2c7",
    "public.zella_admin_closure_remove(uuid,uuid,text)": "a862aa193aee7b406bb2d72e2c2706e6"
  }';
  add_sig constant text := 'public.zella_add_business_closure(uuid,date,date,text,time without time zone,time without time zone)';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regclass('public.business_closures') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure(add_sig) is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
  d := pg_get_functiondef(add_sig::regprocedure);
  if md5(d) not in ('f11db8217743a29ff1892c6dbf9ea6b9', '9c5dc21127829d2d1cd8fd5a6c4b9b7b') then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', add_sig;
  end if;
  if md5(d) = 'f11db8217743a29ff1892c6dbf9ea6b9' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_admin_closures', add_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  end if;
end $$;

-- The one rule for a closed day. Raises a stable code; answers the business's today.
create or replace function public.zella_closure_check(p_business_id uuid, p_starts_on date, p_ends_on date, p_opens time, p_closes time)
returns date language plpgsql security definer set search_path = public as $$
declare v_tz text; v_today date;
begin
  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = p_business_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  begin
    v_today := (now() at time zone v_tz)::date;
  exception when invalid_parameter_value then raise exception 'BAD_TIMEZONE';
  end;
  if p_starts_on is null or p_ends_on is null or p_ends_on < p_starts_on or p_ends_on - p_starts_on > 366 then raise exception 'BAD_DATES'; end if;
  if p_starts_on < v_today then raise exception 'IN_THE_PAST'; end if;
  if (p_opens is null) <> (p_closes is null) or (p_opens is not null and p_closes <= p_opens) then raise exception 'BAD_HOURS'; end if;
  -- one add at a time per business, until the caller's transaction ends, so the overlap check below holds
  perform pg_advisory_xact_lock(hashtextextended('zella_closures:' || p_business_id::text, 0));
  if exists (select 1 from public.business_closures c
              where c.business_id = p_business_id and c.starts_on <= p_ends_on and c.ends_on >= p_starts_on) then
    raise exception 'OVERLAPS';
  end if;
  return v_today;
end $$;
revoke all on function public.zella_closure_check(uuid, date, date, time, time) from public, anon, authenticated, service_role;

-- The business app's add (owner, admin or manager of the business): unchanged answer and audit row; the rule above.
create or replace function public.zella_add_business_closure(p_business_id uuid, p_starts_on date, p_ends_on date, p_label text DEFAULT 'Closed'::text, p_opens time without time zone DEFAULT NULL::time without time zone, p_closes time without time zone DEFAULT NULL::time without time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid;
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) or auth.uid() is null then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_closure_check(p_business_id, p_starts_on, p_ends_on, p_opens, p_closes);   /* zella_admin_closures */
  insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes)
  values (p_business_id, p_starts_on, p_ends_on, coalesce(nullif(left(trim(coalesce(p_label, '')), 80), ''), 'Closed'), p_opens, p_closes)
  returning id into v_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'business.closure_added', 'business_closure', v_id,
          jsonb_build_object('starts_on', p_starts_on, 'ends_on', p_ends_on, 'label', coalesce(nullif(left(trim(coalesce(p_label, '')), 80), ''), 'Closed')));
  return v_id;
end $function$;

create or replace function public.zella_admin_closures(p_business_id uuid, p_page integer default 0)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_tz text; v_today date; v_total int; v_page int := greatest(0, least(coalesce(p_page, 0), 10000)); v_rows jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = p_business_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  begin
    v_today := (now() at time zone v_tz)::date;
  exception when invalid_parameter_value then raise exception 'BAD_TIMEZONE';
  end;
  select count(*) into v_total from public.business_closures c where c.business_id = p_business_id and c.ends_on >= v_today;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'starts_on', x.starts_on, 'ends_on', x.ends_on, 'label', x.label,
           'opens', x.opens, 'closes', x.closes, 'created_at', x.created_at) order by x.starts_on, x.id), '[]'::jsonb)
    into v_rows
    from (select c.* from public.business_closures c where c.business_id = p_business_id and c.ends_on >= v_today
           order by c.starts_on, c.id offset v_page * 50 limit 50) x;
  return jsonb_build_object('business_id', p_business_id, 'timezone', v_tz, 'today', v_today, 'total', v_total,
                            'page', v_page, 'size', 50, 'rows', v_rows);
end $$;

create or replace function public.zella_admin_closure_add(p_business_id uuid, p_starts_on date, p_ends_on date, p_label text,
                                                          p_opens time, p_closes time, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := btrim(coalesce(p_reason, '')); v_label text; c public.business_closures; b public.businesses;
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'REASON_REQUIRED'; end if;
  select * into b from public.businesses where id = p_business_id;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if b.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  perform public.zella_closure_check(p_business_id, p_starts_on, p_ends_on, p_opens, p_closes);
  v_label := coalesce(nullif(left(btrim(coalesce(p_label, '')), 80), ''), 'Closed');
  insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes)
  values (p_business_id, p_starts_on, p_ends_on, v_label, p_opens, p_closes) returning * into c;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, v_actor, 'business.closure_added', 'business_closure', c.id,
          jsonb_build_object('starts_on', c.starts_on, 'ends_on', c.ends_on, 'label', c.label, 'opens', c.opens, 'closes', c.closes,
                             'reason', v_reason, 'by', 'platform_admin'));
  return jsonb_build_object('id', c.id, 'business_id', c.business_id, 'starts_on', c.starts_on, 'ends_on', c.ends_on,
                            'label', c.label, 'opens', c.opens, 'closes', c.closes);
end $$;

create or replace function public.zella_admin_closure_remove(p_business_id uuid, p_closure_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := btrim(coalesce(p_reason, '')); c public.business_closures;
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'REASON_REQUIRED'; end if;
  -- the row's own business decides: a closure of another business is not found here (TEN-3)
  select * into c from public.business_closures where id = p_closure_id and business_id = p_business_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  delete from public.business_closures where id = c.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (c.business_id, v_actor, 'business.closure_removed', 'business_closure', c.id,
          jsonb_build_object('starts_on', c.starts_on, 'ends_on', c.ends_on, 'label', c.label, 'opens', c.opens, 'closes', c.closes),
          jsonb_build_object('reason', v_reason, 'by', 'platform_admin'));
  return jsonb_build_object('id', c.id, 'business_id', c.business_id, 'removed', true);
end $$;

revoke all on function public.zella_admin_closures(uuid, integer), public.zella_admin_closure_add(uuid, date, date, text, time, time, text),
  public.zella_admin_closure_remove(uuid, uuid, text) from public, anon;
grant execute on function public.zella_admin_closures(uuid, integer), public.zella_admin_closure_add(uuid, date, date, text, time, time, text),
  public.zella_admin_closure_remove(uuid, uuid, text) to authenticated, service_role;

commit;
