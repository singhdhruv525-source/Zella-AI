-- Zella Voice: undo sql/zella_payment_stop.sql exactly (#169 rebuild R12a): drops zella_payment_stop and
-- zella_payment_stop_note, and removes the live switch payment_stop_live (its catalog row and its setting, both made by
-- that file: on a first install it refuses a catalog row or a setting that was already there, SWITCH_PRESET). The
-- record payment_stop_events is locked, then dropped only when it is empty and still exactly the table that file makes; a record
-- with rows, or a table changed since, is kept, with a notice (DB-4: nothing recorded is deleted, nothing it didn't
-- make). Refuses while the switch is on (ROLLBACK_SWITCH_ON: an owner turns it off first), while a request to turn it
-- on waits (ROLLBACK_REQUEST_WAITING) and when a function isn't this file's version (ROLLBACK_DRIFT), and while another
-- function still asks the check (ROLLBACK_IN_USE: roll back the later R12 parts first); nothing changes then. Safe to
-- run twice. Read committed only, under the zella_schema_change lock and then the payment_stop_live switch lock (the
-- one the live switch functions take). Verify: tests/payment_stop/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the switch's own lock, as zella_live_switch_lock('payment_stop_live', null) takes it, held to the commit: a request,
-- approval or switch off in flight finishes first and is seen by the checks below, or runs after and finds the switch
-- gone (CodeAnt on #671). Taken directly, since that function may already be gone on a second run.
select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0));
do $$
declare f record; v_users text;
  owned constant jsonb := '{
    "public.zella_payment_stop(uuid)": "adab91fd1a350efda09b86933f21437d",
    "public.zella_payment_stop_note(uuid,text)": "72b0acfbc261b987e0bea44ff338b020"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop.sql installed', f.sig;
    end if;
  end loop;
  if to_regclass('public.platform_settings') is not null
     and exists (select 1 from public.platform_settings where key = 'payment_stop_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_SWITCH_ON: payment_stop_live is on; an owner turns it off first';
  end if;
  -- a later part (R12b to R12e) that still asks the check is rolled back first: without it, its writes would fail
  select string_agg(p.oid::regprocedure::text, ', ') into v_users from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname not in ('zella_payment_stop', 'zella_payment_stop_note')
     and p.prosrc ~ 'zella_payment_stop(_note)?\s*\(';
  if v_users is not null then
    raise exception 'ROLLBACK_IN_USE: roll back what uses the check first: %', v_users;
  end if;
  -- a request to turn it on that is still waiting can't outlive its switch
  if to_regclass('public.live_switch_requests') is not null and exists (select 1 from public.live_switch_requests
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > now()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
drop function if exists public.zella_payment_stop_note(uuid, text);
drop function if exists public.zella_payment_stop(uuid);
do $$
declare t regclass := to_regclass('public.payment_stop_events'); v_shape text; v_sec text; v_path text := current_setting('search_path');
begin
  if to_regclass('public.live_switch_catalog') is not null then
    delete from public.live_switch_catalog where key = 'payment_stop_live';
  end if;
  delete from public.platform_settings where key = 'payment_stop_live';
  if t is not null then
    -- the table's own lock first, held to the commit: a record being written finishes before the check below and is
    -- seen by it, and none can be written after it, so a record is never dropped with the table (CodeAnt on #671)
    lock table public.payment_stop_events in access exclusive mode;
    -- dropped only while empty and still exactly the table sql/zella_payment_stop.sql makes (the same md5s over its
    -- columns, constraints, indexes and triggers, and over its owner, grants, row security, policies and comment); otherwise kept, with a notice: never dropped when it is not this
    -- file's (CodeAnt on #671)
    perform set_config('search_path', 'public', true);
    select md5(string_agg(x, ',' order by x)) into v_shape from (
      select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
        from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = t and a.attnum > 0 and not a.attisdropped
      union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
      union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
      union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) s;
    -- and its security metadata as one md5 too: owned by the role running this file, its grants to anyone but the owner
    -- (read through aclexplode, so the owner's own privilege letters, which differ between Postgres 16 and 17, don't
    -- count), row security and its force flag, policies and comment (CodeAnt on #671)
    select md5((c.relowner = (select oid from pg_roles where rolname = current_user))::text || '|'
               || coalesce((select string_agg(case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end || ':'
                                              || a.privilege_type || ':' || a.is_grantable, ','
                                              order by case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end, a.privilege_type)
                              from aclexplode(c.relacl) a where a.grantee <> c.relowner), '') || '|' || c.relrowsecurity || '|' || c.relforcerowsecurity || '|'
               || coalesce(obj_description(c.oid, 'pg_class'), '') || '|'
               || coalesce((select string_agg(p.polname || p.polpermissive::text || p.polcmd::text || coalesce(pg_get_expr(p.polqual, p.polrelid), '')
                                              || coalesce(pg_get_expr(p.polwithcheck, p.polrelid), ''), ',' order by p.polname)
                              from pg_policy p where p.polrelid = c.oid), ''))
      into v_sec from pg_class c where c.oid = t;
    perform set_config('search_path', v_path, true);
    if exists (select 1 from public.payment_stop_events) then
      raise notice 'payment_stop_events has rows and is kept';
    elsif v_shape is distinct from '577b7cfcdcd19fecb560ff4e764e9bf5' or v_sec is distinct from '934792b99198f83e3ebd0f66d648d9c8' then
      raise notice 'payment_stop_events is not the table sql/zella_payment_stop.sql makes and is kept';
    else
      drop table public.payment_stop_events;
    end if;
  end if;
end $$;
commit;
