-- Zella Voice: release requests expire on their own while number ordering isn't live (owner decisions of 3 Dec 2026;
-- PR #169 review, architecture findings; ARC-5, SCL-2, DB-13).
-- Purpose: a release request that no one decides holds its number, because zella_number_assign_guard refuses any
-- assignment of a number with an open release. While ordering isn't live nobody can approve it (number_order_decide and
-- the claim refuse), so the hold could last for ever. Ordering is live only when the switch number_orders_enabled is on
-- AND both provider keys (Telnyx, Vapi) are set. The keys are edge secrets the database can't read, so:
--   zella_number_orders_report_connection(p_connected) (server only): owner-provision-business reports whether both keys
--     are set whenever it reads its configuration (the providers overview and every number request, including the one
--     that creates a hold). It keeps it in the platform setting number_orders_connected with the time of the report;
--     every report refreshes the time and answers whether the value changed. The setting starts false: not reported
--     is not live, and a report older than 24 hours is not believed (owner decision 4 Dec 2026): a key removed while
--     nobody uses the page can't keep a hold for ever.
--   zella_number_release_expire_due(p_limit): while ordering isn't live (the switch off, or the keys not reported set),
--     closes release requests still
--     'requested' 7 days after they were made (the same 7 days as location_requests and platform_access_requests,
--     which also wait for a second person) as 'cancelled', with no person as decider, the decision reason
--     "Expired: not decided within 7 days while number ordering wasn't live." and one telephony.number_order_expired audit
--     row each (on the order's business, or the platform when it has none). At most p_limit (1 to 1,000; under 1 or null
--     does nothing), oldest first, each locked (FOR UPDATE SKIP LOCKED), so overlapping runs never close or audit one
--     twice. Purchases, newer requests and decided orders are never touched; while ordering is live nothing expires
--     (an owner decides). Returns how many it closed. The number is free again at once.
--   the pg_cron job zella_number_release_expiry, hourly at minute 41, one batch of 100. It is created switched OFF:
--     nothing runs in production until the owner switches it on (cron.alter_job(job_id, active := true)). Re-running
--     this file never switches it off again.
-- Who: only the server (service_role) runs the function; signed in people (platform admins and business members) and
-- signed out callers can't (SEC-7).
-- Version guard (DB-3): each function absent or exactly this file's version, and number_orders as
-- sql/zella_number_orders.sql made it; otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Verify: tests/number_release_expiry/run.sh; select jobname, schedule, active from cron.job where jobname =
-- 'zella_number_release_expiry'; (active false). Rollback: sql/rollback/zella_number_release_expiry_rollback.sql (drops
-- both functions, the job and the number_orders_connected setting this file added; keeps every order and audit row). Needs the owner's approval before it is applied to
-- production, and again to switch the job on.
begin;

do $$
declare f constant text := 'public.zella_number_release_expire_due(integer)'; r constant text := 'public.zella_number_orders_report_connection(boolean)';
begin
  if to_regclass('public.number_orders') is null or to_regclass('public.audit_logs') is null or to_regclass('public.platform_settings') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'number_orders' and column_name = 'idempotency_key') then
    raise exception 'VERSION_MISMATCH: number_orders (sql/zella_number_orders.sql) is missing';
  end if;
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> '17b04ef53bbcef25911485d08d46665a' then
    raise exception 'VERSION_MISMATCH: a different % already exists', f;
  end if;
  if to_regprocedure(r) is not null and md5(pg_get_functiondef(to_regprocedure(r))) <> 'e0cc5e565a15925d4953f74c01acf899' then
    raise exception 'VERSION_MISMATCH: a different % already exists', r;
  end if;
end $$;

-- not reported is not live; a value the server already reported is kept
insert into public.platform_settings (key, value) values ('number_orders_connected', 'false'::jsonb) on conflict (key) do nothing;

create or replace function public.zella_number_orders_report_connection(p_connected boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare v jsonb := to_jsonb(coalesce(p_connected, false)); v_changed boolean;
begin
  -- every report refreshes its time (a report is only believed for 24 hours); the answer says whether the value changed
  select value is distinct from v into v_changed from public.platform_settings where key = 'number_orders_connected';
  insert into public.platform_settings (key, value, updated_at) values ('number_orders_connected', v, now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return coalesce(v_changed, true);
end $$;
revoke all on function public.zella_number_orders_report_connection(boolean) from public, anon, authenticated;
grant execute on function public.zella_number_orders_report_connection(boolean) to service_role;

create or replace function public.zella_number_release_expire_due(p_limit integer) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_reason constant text := 'Expired: not decided within 7 days while number ordering wasn''t live.';
  v_ids uuid[];
begin
  if p_limit is null or p_limit < 1 then return 0; end if;
  -- while ordering is live (the switch on and both provider keys reported set), an owner decides; nothing expires
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false)
     and coalesce((select value = 'true'::jsonb and updated_at > now() - interval '24 hours'
                    from public.platform_settings where key = 'number_orders_connected'), false) then
    return 0;
  end if;
  select coalesce(array_agg(id), '{}') into v_ids
    from (select id from public.number_orders
           where kind = 'release' and status = 'requested' and created_at <= now() - interval '7 days'
           order by created_at, id
           limit least(p_limit, 1000)
           for update skip locked) due;
  if cardinality(v_ids) = 0 then return 0; end if;
  update public.number_orders set status = 'cancelled', decided_by = null, decided_at = now(), decision_reason = v_reason, updated_at = now()
   where id = any(v_ids);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  select o.business_id, null, 'telephony.number_order_expired', 'number_order', o.id, jsonb_build_object('status', 'requested'),
         jsonb_build_object('status', 'cancelled', 'kind', o.kind, 'e164', o.e164, 'reason', v_reason, 'after_days', 7)
    from public.number_orders o where o.id = any(v_ids);
  return cardinality(v_ids);
end $$;

revoke all on function public.zella_number_release_expire_due(integer) from public, anon, authenticated;
grant execute on function public.zella_number_release_expire_due(integer) to service_role;

-- the timed job, created switched OFF (the owner's switch). An existing job is left as it is, so a re-run never undoes
-- the owner's switch.
-- (cron.job is only named inside the inner block, which runs only when pg_cron is there: Postgres resolves a relation
-- when it prepares the statement, so it can't share an IF with the namespace check)
do $$ declare v_id bigint; begin
  if to_regnamespace('cron') is not null then
    if not exists (select 1 from cron.job where jobname = 'zella_number_release_expiry') then
      v_id := cron.schedule('zella_number_release_expiry', '41 * * * *', 'select public.zella_number_release_expire_due(100)');
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        update cron.job set active = false where jobid = v_id;
      end if;
    end if;
  end if;
end $$;

commit;
