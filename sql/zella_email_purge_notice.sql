-- Zella Voice: the data deletion notice (M18, owner decision AA29). Just before a cancelled business is purged, in the
-- purge's own transaction and before the business row is deleted, the business's owners are queued one email saying
-- what is deleted and that it is final. The purge deletes the business and, with it, its own email queues, so this
-- notice waits in a small queue of its own that never points at the business (business_purge_notices): the address
-- and the notice's facts stay only until the notice is finished (sent, a dry run while email_live is off, or given up
-- after 5 tries), then both are erased. Nothing is kept afterwards except the purge's own audit record and this row's
-- id, run and status. If the notice can't be queued, the purge still runs on schedule and a platform alert is raised.
-- Purpose:
--   1. business_purge_notices: one row per purge run and owner address (unique), no business key, no client grants.
--   2. zella_purge_notice_trg on retention_purge_runs: when a business purge run starts (approved to running, which
--      zella_business_purge_execute does just before its delete), one notice per active owner with an email.
--   3. zella_purge_notice_claim (server only): while email_live is off every waiting notice becomes a dry run and is
--      erased at once (NN-3); otherwise up to p_limit notices are handed out with a claim token.
--      zella_purge_notice_finish (server only): sent or given up erases the address and the facts; a failure is tried
--      again after 1, 4, 9 and 16 minutes, then given up with a platform alert.
-- Rendering and sending: platform-emails (logic.ts, step 1c), with the shared catalogue's M18, strictly.
-- Who can do what after it: nothing for signed in users or anonymous; the two functions are for the server only.
-- Dependencies: sql/zella_business_purge.sql and sql/zella_retention_purge.sql (live).
-- Version guard (DB-3): each new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/email_system/purge.sh, platform-emails/logic_test.ts.
-- Rollback: sql/rollback/zella_email_purge_notice_rollback.sql (exact; refused while any notice row exists, finished ones included).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  known constant jsonb := '{

  }';
  owned constant jsonb := '{
    "public.zella_purge_notice_claim(integer)": "d178b0831afcff38dd3419ff9a74ce99",
    "public.zella_purge_notice_finish(uuid,uuid,boolean,text,text)": "1fb2b89571ace7ab8c5ea495102e4aa5",
    "public.zella_purge_notice_trg()": "15dd2703b553cc40189873fbad623af8"
  }';
begin
  if to_regprocedure('public.zella_business_purge_execute(uuid,uuid,text)') is null or to_regclass('public.retention_purge_runs') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_retention_purge.sql and sql/zella_business_purge.sql first';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

create table if not exists public.business_purge_notices (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null,
  to_email text check (to_email is null or to_email ~ '^[^@\s,;<>]+@[^@\s,;<>]+\.[^@\s,;<>]+$'),
  data jsonb not null default '{}'::jsonb,
  status text not null default 'pending' check (status in ('pending', 'claimed', 'sent', 'dry_run', 'failed')),
  attempts integer not null default 0,
  next_attempt_at timestamptz not null default now(),
  claim_token uuid,
  claimed_at timestamptz,
  provider_message_id text,
  last_error text check (last_error is null or length(last_error) <= 300),
  created_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz,
  -- finished: no address and no facts left (AA29)
  check (status in ('pending', 'claimed') or (to_email is null and data = '{}'::jsonb)),
  check (status not in ('pending', 'claimed') or to_email is not null)
);
create unique index if not exists business_purge_notices_once on public.business_purge_notices (run_id, to_email) where to_email is not null;
create index if not exists business_purge_notices_due on public.business_purge_notices (next_attempt_at) where status in ('pending', 'claimed');
comment on table public.business_purge_notices is 'Zella Voice data deletion notices (M18): the address only until the notice is finished, no business key (sql/zella_email_purge_notice.sql)';
alter table public.business_purge_notices enable row level security;
revoke all on table public.business_purge_notices from public, anon, authenticated;

-- queued just before the delete: the purge sets its run to running in the same transaction, then deletes the business
create or replace function public.zella_purge_notice_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare b public.businesses; v_tz text;
begin
  if new.data_class <> 'cancelled_business' or new.business_id is null or new.status <> 'running' or old.status is not distinct from 'running' then return null; end if;
  begin
    select * into b from public.businesses where id = new.business_id;
    if b.id is null then return null; end if;
    v_tz := (select z.name from pg_timezone_names z where z.name = b.timezone);
    insert into public.business_purge_notices (run_id, to_email, data)
    select new.id, x.email, jsonb_strip_nulls(jsonb_build_object('business', b.name,
             'date', case when v_tz is not null then to_char(now() at time zone v_tz, 'Mon FMDD, YYYY "at" FMHH12:MI AM') || ', ' || replace(regexp_replace(v_tz, '^.*/', ''), '_', ' ') || ' time' end))
      from (select distinct lower(btrim(u.email)) as email from public.business_members m join auth.users u on u.id = m.user_id
             where m.business_id = b.id and m.role = 'owner' and m.status = 'active' and coalesce(u.email, '') ~ '^[^@\s,;<>]+@[^@\s,;<>]+\.[^@\s,;<>]+$') x
    on conflict do nothing;
  exception when others then   -- the purge runs on schedule all the same (AA29)
    perform public.zella_platform_alert('business_email_failed', 'A data deletion notice could not be queued', 'M18: ' || left(sqlerrm, 180), 'warning', null, 'purge_notice');
  end;
  return null;
end $$;
drop trigger if exists zella_purge_notice on public.retention_purge_runs;
create trigger zella_purge_notice after update of status on public.retention_purge_runs for each row execute function public.zella_purge_notice_trg();

-- A claim whose worker never reported back (its lease of 10 minutes ran out) counts as a failed try: claimed again
-- while tries remain, given up (address erased, alerted) at the fifth, so a notice is never handed out without end.
create or replace function public.zella_purge_notice_claim(p_limit integer default 20)
returns table (id uuid, to_email text, data jsonb, claim_token uuid)
language plpgsql security definer set search_path = public as $$
declare v_gone integer;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'email_live'), false) then
    update public.business_purge_notices n set status = 'dry_run', to_email = null, data = '{}'::jsonb, claim_token = null, last_error = null, finished_at = now()
     where n.status in ('pending', 'claimed');
    return;
  end if;
  update public.business_purge_notices n set status = 'failed', to_email = null, data = '{}'::jsonb, claim_token = null, attempts = n.attempts + 1,
         last_error = 'LEASE_EXPIRED', finished_at = now()
   where n.status = 'claimed' and n.claimed_at < now() - interval '10 minutes' and n.attempts + 1 >= 5;
  get diagnostics v_gone = row_count;
  if v_gone > 0 then
    perform public.zella_platform_alert('business_email_failed', 'A data deletion notice was not delivered', 'M18 gave up after 5 tries; its address is erased', 'warning', null, 'purge_notice');
  end if;
  return query
  with due as (select n.id from public.business_purge_notices n
                where (n.status = 'pending' and n.next_attempt_at <= now()) or (n.status = 'claimed' and n.claimed_at < now() - interval '10 minutes')
                order by n.created_at limit greatest(1, least(coalesce(p_limit, 20), 50)) for update skip locked)
  update public.business_purge_notices n set status = 'claimed', claimed_at = now(), claim_token = gen_random_uuid(),
         attempts = n.attempts + (n.status = 'claimed')::int, last_error = case when n.status = 'claimed' then 'LEASE_EXPIRED' else n.last_error end
    from due where n.id = due.id
  returning n.id, n.to_email, n.data, n.claim_token;
end $$;

create or replace function public.zella_purge_notice_finish(p_id uuid, p_claim_token uuid, p_ok boolean, p_provider_id text, p_error text)
returns text language plpgsql security definer set search_path = public as $$
declare n public.business_purge_notices;
  -- a fixed code only (HTTP_500, SEND_FAILED, MISSING_FIELD:M18:date): provider text can carry the address this
  -- notice erases, so anything else is kept as SEND_FAILED
  v_code text := case when p_error is null then null
                      when length(p_error) <= 60 and p_error ~ '^[A-Z][A-Z0-9_]*(:[A-Za-z0-9_]+)*$' then p_error else 'SEND_FAILED' end;
begin
  select * into n from public.business_purge_notices where id = p_id for update;
  if n.id is null or n.status <> 'claimed' or n.claim_token is distinct from p_claim_token then return 'stale'; end if;
  if p_ok then
    update public.business_purge_notices set status = 'sent', to_email = null, data = '{}'::jsonb, claim_token = null, provider_message_id = left(p_provider_id, 200),
           last_error = null, finished_at = now() where id = n.id;
    return 'sent';
  elsif n.attempts + 1 >= 5 then
    update public.business_purge_notices set status = 'failed', to_email = null, data = '{}'::jsonb, claim_token = null, attempts = attempts + 1,
           last_error = v_code, finished_at = now() where id = n.id;
    perform public.zella_platform_alert('business_email_failed', 'A data deletion notice was not delivered', 'M18 gave up after 5 tries; its address is erased', 'warning', null, 'purge_notice');
    return 'failed';
  end if;
  update public.business_purge_notices set status = 'pending', claim_token = null, attempts = attempts + 1, last_error = v_code,
         next_attempt_at = now() + make_interval(mins => (n.attempts + 1) * (n.attempts + 1)) where id = n.id;
  return 'retry';
end $$;

revoke all on function public.zella_purge_notice_trg(), public.zella_purge_notice_claim(integer), public.zella_purge_notice_finish(uuid, uuid, boolean, text, text) from public, anon, authenticated;
grant execute on function public.zella_purge_notice_claim(integer), public.zella_purge_notice_finish(uuid, uuid, boolean, text, text) to service_role;

commit;
