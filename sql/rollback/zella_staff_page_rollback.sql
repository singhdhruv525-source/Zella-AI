-- Exact rollback of sql/zella_staff_page.sql: the two time off functions as they were; the page's functions, the links between a person and their sign in, and the
-- person an invitation was for go, and every member reads the time off requests again. What it does to data: hours, time off, roles and access stay as they are; only the links are lost. The reasons this file took off old calendar blocks are not put back there: each is still on its request.
-- Safe to run twice.
-- The web app before this file goes first.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

create or replace function pg_temp.olds() returns table (sig text, want text, mine text) language sql as $$ values
  ('public.zella_request_time_off(uuid,uuid,timestamp with time zone,timestamp with time zone,text)', '00cedf824420289f0b0f30bf4de6323c', '19803d8f2c48cc358e75e931906ab841'),
  ('public.zella_decide_time_off(uuid,boolean)', '08598ad6b90bf4eb23f8c7d036979901', 'ea60c060fe06b630f68f0fa38ed2b428')
$$;
create or replace function pg_temp.news() returns text[] language sql as $$ select array['zella_staff_link_guard', 'zella_staff_whose', 'zella_staff_leave_guard', 'zella_staff_joined_link', 'zella_staff_gate', 'zella_staff_mine', 'zella_staff_name', 'zella_staff_page', 'zella_staff_schedule', 'zella_staff_person', 'zella_time_off_affects', 'zella_time_off_reason', 'zella_time_off_list', 'zella_time_off_remove', 'zella_staff_link', 'zella_staff_invite_person', 'zella_staff_role_set', 'zella_staff_deactivate'] $$;
create or replace function pg_temp.newsum() returns text language sql as $$ select count(*) || ' ' || md5(coalesce(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C"), ''))
  from pg_proc where pronamespace = 'public'::regnamespace and proname = any (pg_temp.news()) $$;
do $$
declare r record; v_old integer; v_mine integer; v_new text := pg_temp.newsum();
begin
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want), count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = mine) into v_old, v_mine from pg_temp.olds();
  if v_old = 2 and v_new like '0 %' then return; end if;   -- rolled back already
  if v_mine <> 2 or v_new <> '18 d73c8a072267676101b39f30ce2b4b80' then raise exception 'ROLLBACK_DRIFT: a function is not this file''s; nothing was changed'; end if;
  for r in select o.*, z.definition from pg_temp.olds() o left join public.zella_function_archive z on z.migration = 'zella_staff_page' and z.signature = o.sig and z.definition_md5 = o.want and md5(z.definition) = o.want loop
    if r.definition is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', r.sig; end if;
    execute r.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % did not come back as it was', r.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_staff_page';
  drop policy time_off_requests_read on public.time_off_requests;
  create policy time_off_requests_read on public.time_off_requests for select to authenticated using (public.zella_is_member(business_id));
  drop trigger zella_staff_joined_link on public.business_invitations;
  drop trigger zella_staff_leave_guard on public.staff_members;
  drop trigger zella_staff_link_guard on public.staff_members;
  drop function public.zella_staff_deactivate(uuid,uuid,boolean,uuid), public.zella_staff_gate(uuid,text), public.zella_staff_invite_person(uuid,uuid,text), public.zella_staff_joined_link(), public.zella_staff_leave_guard(), public.zella_staff_link(uuid,uuid,uuid), public.zella_staff_link_guard(), public.zella_staff_mine(uuid), public.zella_staff_name(uuid), public.zella_staff_page(uuid), public.zella_staff_person(uuid,uuid), public.zella_staff_role_set(uuid,uuid,text,text), public.zella_staff_schedule(uuid,timestamptz,timestamptz), public.zella_staff_whose(uuid,uuid,text), public.zella_time_off_affects(uuid,uuid,timestamptz,timestamptz), public.zella_time_off_list(uuid,boolean), public.zella_time_off_reason(uuid,uuid,text), public.zella_time_off_remove(uuid,uuid);
  alter table public.business_invitations drop constraint business_invitations_staff_same_biz, drop column staff_id;
  alter table public.staff_members drop constraint staff_members_user_same_biz, drop column user_id;
end $$;
commit;
