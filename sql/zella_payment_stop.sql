-- Zella Voice: the failed payment stop, part R12a: the switch, the one check and the dry run (#169 rebuild,
-- docs/admin/PR169_REBUILD_PLAN.md section 5; owner decisions D-63, D-112, D-123 and D-125 of 4 and 5 Dec 2026; rules
-- BIL-6, ARC-7, ARC-8, NN-3, NN-6, AUT-4).
-- Purpose: when a business's plan payment fails, service stops at once (D-63, D-123), but only behind its own live
-- switch (D-125). This file adds the pieces the later parts use; on its own it stops nothing for anyone:
--   1. The live switch payment_stop_live, in the live switch list (sql/zella_live_switches.sql) and off
--      (platform_settings false). Turning it on and off goes through the existing live switch functions: on needs both
--      Zella Voice owners (sql/zella_platform_approvers.sql), off is one of them. This file never turns it on, and a
--      re-run never changes it.
--   2. zella_payment_stop(business): the one check (D-123, ARC-7) the call gate (R12c), the automation claims (R12d)
--      and the write guard (R12b) ask. A business is stopped while its plan subscription is past_due (at once, no 5 day
--      wait), paused_nonpayment, or grace_period (the old daily zella_apply_payment_policy job's step after 7 days past
--      due, still unpaid; reason past_due, CodeAnt on #671). Paying the current invoice makes the subscription active, which ends the stop at
--      once. Any other status, no subscription, an unknown business or null: not stopped. Answers
--      {stopped, enforced, reason, since}; enforced is stopped and the switch on. While the switch is off the callers
--      change nothing and only record what they would have stopped (D-125).
--   3. payment_stop_events: one row per business for its current stop, written by zella_payment_stop_note(business,
--      area): the stop's reason and start (the subscription's past_due_since), its mode (dry_run while the switch is
--      off, stopped while on), and counts per mode and area (calls, automations, writes). A new failed payment (a new
--      start) begins a new record. Nothing is written for a business that isn't stopped. It answers the same as
--      zella_payment_stop, so a caller asks once.
-- Who can do what after it: only the server (service_role and security definer functions) runs both functions and
-- reads the table; signed in people, business members included, and signed out callers can't (SEC-7). The table has
-- row security on and no policies (TEN-2).
-- Dependencies: sql/zella_live_switches.sql and sql/zella_platform_approvers.sql (built, not applied: apply those first),
-- and production's one subscription row per business (subscriptions_business_id_key, UNIQUE (business_id), valid), which
-- the check reads: the payment stop depends on that rule. The file refuses to install without it, but checks only then,
-- so never drop that key while any payment stop part is applied.
-- Version guard (DB-3): both functions absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/payment_stop/run.sh; select value from platform_settings where key = 'payment_stop_live'; (false).
-- Rollback: sql/rollback/zella_payment_stop_rollback.sql (refuses while the switch is on; keeps the records).
-- Needs the owner's approval before it is applied to production (NN-4), and the two owners' approval to switch it on.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_payment_stop(uuid)": "adab91fd1a350efda09b86933f21437d",
    "public.zella_payment_stop_note(uuid,text)": "72b0acfbc261b987e0bea44ff338b020"
  }';
begin
  if to_regclass('public.live_switch_catalog') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regclass('public.subscriptions') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql and sql/zella_platform_approvers.sql first';
  end if;
  -- the check reads the business's one subscription row: production keeps one per business
  -- (subscriptions_business_id_key, UNIQUE (business_id)). Without that unique key a business could hold several and
  -- the check would read one of them at random, so the file refuses to install (CodeAnt on #671)
  -- the index must be valid and ready: one left invalid by a failed concurrent build enforces nothing (tenant pass)
  if not exists (select 1 from pg_index i where i.indrelid = 'public.subscriptions'::regclass and i.indisunique
                   and i.indisvalid and i.indisready and i.indnkeyatts = 1 and i.indpred is null and i.indexprs is null
                   and i.indkey[0] = (select a.attnum from pg_attribute a where a.attrelid = 'public.subscriptions'::regclass
                                       and a.attname = 'business_id' and not a.attisdropped)) then
    raise exception 'VERSION_MISMATCH: public.subscriptions must keep one row per business (UNIQUE (business_id))';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1. the switch, off; an existing value (the owners' choice) is never changed. A first install is told from a re-run by
-- this file's own functions: absent means a first install, and then any catalog row or setting for payment_stop_live
-- already there, on or off, was not made by this file. The file stops, changing nothing, rather than adopt an
-- unapproved switch as on, or leave the rollback to delete a row or a setting this file didn't make (CodeAnt on
-- #671). On a re-run (this file's functions installed, checked against the md5s above) a setting without its catalog
-- row is refused too; otherwise the owners' value is kept.
do $$ begin
  if (to_regprocedure('public.zella_payment_stop(uuid)') is null
      and (exists (select 1 from public.live_switch_catalog where key = 'payment_stop_live')
           or exists (select 1 from public.platform_settings where key = 'payment_stop_live')))
     or (not exists (select 1 from public.live_switch_catalog where key = 'payment_stop_live')
         and exists (select 1 from public.platform_settings where key = 'payment_stop_live')) then
    raise exception 'SWITCH_PRESET: payment_stop_live is already listed or set before this file adds the switch; remove it first';
  end if;
end $$;
insert into public.live_switch_catalog (key, sort) values ('payment_stop_live', 190) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('payment_stop_live', 'false'::jsonb) on conflict (key) do nothing;

-- 3. the record (before the functions that write it). A payment_stop_events already there is this file's only when its
-- whole definition (columns with type, not null and default; constraints; indexes; triggers, as one md5) and its
-- security metadata (owner, grants, row security on and not forced, no policy, this file's comment; one md5) are this
-- file's; any other table of that name is refused, never adopted (CodeAnt on
-- #671), so its comment, row security and grants are never changed and the rollback never drops it.
do $$
declare t regclass := to_regclass('public.payment_stop_events'); v_shape text; v_sec text; v_path text := current_setting('search_path');
begin
  if t is not null then
    perform set_config('search_path', 'public', true);   -- the definitions below print names the same way wherever it runs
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
    if v_shape is distinct from '577b7cfcdcd19fecb560ff4e764e9bf5' or v_sec is distinct from '934792b99198f83e3ebd0f66d648d9c8' then
      raise exception 'VERSION_MISMATCH: a different payment_stop_events already exists';
    end if;
  end if;
end $$;
create table if not exists public.payment_stop_events (
  business_id uuid primary key references public.businesses (id) on delete cascade,
  reason text not null check (reason in ('past_due', 'paused_nonpayment')),
  stop_since timestamptz not null,
  mode text not null check (mode in ('dry_run', 'stopped')),
  counts jsonb not null default '{}'::jsonb,
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  ended_at timestamptz
);
comment on table public.payment_stop_events is
  'Zella Voice failed payment stop: one row per business for its latest stop; ended_at set by the first check after it ended (null while it lasts); dry_run while payment_stop_live is off (sql/zella_payment_stop.sql)';
alter table public.payment_stop_events enable row level security;
revoke all on table public.payment_stop_events from public, anon, authenticated, service_role;
grant select on table public.payment_stop_events to service_role;

-- 2. the one check (D-123)
create or replace function public.zella_payment_stop(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_status text; v_since timestamptz; v_stopped boolean;
begin
  select s.status, coalesce(s.past_due_since, s.status_changed_at) into v_status, v_since
    from public.subscriptions s where s.business_id = p_business;
  -- grace_period: the old daily zella_apply_payment_policy job's step after 7 days past due, still unpaid, so still the
  -- past_due stop (CodeAnt on #671)
  v_stopped := coalesce(v_status in ('past_due', 'paused_nonpayment', 'grace_period'), false);
  return jsonb_build_object(
    'stopped', v_stopped,
    -- the switch: on only when set to true; missing or anything else is off (a dry run, D-125)
    'enforced', v_stopped and coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'payment_stop_live'), false),
    'reason', case when v_stopped then case when v_status = 'grace_period' then 'past_due' else v_status end end,
    'since', case when v_stopped then v_since end);
end $$;
revoke all on function public.zella_payment_stop(uuid) from public, anon, authenticated;
grant execute on function public.zella_payment_stop(uuid) to service_role;

-- the check, recorded for one area; answers the same as zella_payment_stop
create or replace function public.zella_payment_stop_note(p_business uuid, p_area text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb; v_mode text; v_since timestamptz;
begin
  if p_area is null or p_area not in ('calls', 'automations', 'writes') then raise exception 'BAD_AREA'; end if;
  v := public.zella_payment_stop(p_business);
  if not (v ->> 'stopped')::boolean then
    -- the stop is over (paid): its record says so at the first check after it, counts kept as history (CodeAnt on #671)
    update public.payment_stop_events set ended_at = now() where business_id = p_business and ended_at is null;
    return v;
  end if;
  v_mode := case when (v ->> 'enforced')::boolean then 'stopped' else 'dry_run' end;
  v_since := (v ->> 'since')::timestamptz;
  insert into public.payment_stop_events as e (business_id, reason, stop_since, mode, counts)
  values (p_business, v ->> 'reason', v_since, v_mode, jsonb_build_object(v_mode, jsonb_build_object(p_area, 1)))
  on conflict (business_id) do update set
    reason = excluded.reason, mode = excluded.mode, last_at = now(), ended_at = null,
    -- a new failed payment (another start) begins a new record
    first_at = case when e.stop_since = excluded.stop_since then e.first_at else now() end,
    counts = case when e.stop_since = excluded.stop_since
                  then jsonb_set(e.counts, array[v_mode], coalesce(e.counts -> v_mode, '{}'::jsonb)
                         || jsonb_build_object(p_area, coalesce((e.counts #>> array[v_mode, p_area])::int, 0) + 1))
                  else excluded.counts end,
    stop_since = excluded.stop_since;
  return v;
end $$;
revoke all on function public.zella_payment_stop_note(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_payment_stop_note(uuid, text) to service_role;
commit;
