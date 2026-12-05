-- Zella Voice: the stored files of ended business exports are deleted (PRV-4; owner decision D-139 and the owner's
-- instruction of 5 Dec 2026). Stacked on sql/zella_erase_customer_other_refs.sql (PR #698).
--
-- PURPOSE: a whole business export (sql/zella_business_export.sql) writes its files into the private business-exports
-- bucket under <job id>/. When the export expires (7 days), fails, or is ended by a customer erasure
-- (sql/zella_erase_customer_export_copies.sql), its download links stop, but nothing deleted the files: they stayed
-- forever, with every customer's data in them.
-- WHAT (the worker pattern of ARC-4 and provider_deletions: the database decides, the worker deletes and reports):
--   1. export_file_purges: one queue row per export whose files are to go (business_id, status queued, sending, done
--      or failed, attempts, next_attempt_at, claim token, last_error). Server only: row security on, no policies, no
--      grants to anon or authenticated.
--   2. platform setting export_file_purge_live, added false (the owner's switch, ARC-8). While it is off nothing is
--      queued or handed out; the claim only says how many exports are due.
--   3. zella_export_files_purge_claim(limit) (server only): marks ready exports past their end expired, queues every
--      expired or failed export not queued yet, then hands out at most limit (1 to 50) due items, oldest first
--      (FOR UPDATE SKIP LOCKED), each with a claim token and the exact paths to delete: the names of that export's
--      objects in the business-exports bucket (at most 1000 per item). Never an export that is ready, being made, or of
--      a business on a legal hold (PRV-4). The worker gets paths only from the database, so it can't reach another
--      export's or another business's files.
--   4. zella_export_files_purge_result(job, token, ok, error) (server only): with the right claim token only. The
--      database then checks storage itself: no file left under the export means done (audited export.files_deleted,
--      with the count only, no paths), files left means queued again for the next batch. A failure is retried with a
--      growing delay (5 minutes doubling, at most a day); after 10 tries it stops and raises a platform alert.
--   The worker is the business-export edge function (purge.ts), on its existing timed job, which is off.
-- VERSION GUARD (DB-3): each new function and the table must be absent or exactly this file's version; the functions it
-- uses (zella_setting, zella_retention_on_hold, zella_platform_alert) and the business_export_jobs table must exist.
-- Otherwise VERSION_MISMATCH and nothing changes. Runs at read committed only, after the schema change lock.
-- SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: only the server (service_role) claims and reports; nobody else can read the queue.
-- VERIFY: select public.zella_export_files_purge_claim(1);   -- {"live": false, ...} until the owner turns it on
-- TESTS: tests/export_file_purge/run.sh (isolated database only); web/supabase/functions/business-export/purge_test.ts.
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_export_file_purge_rollback.sql drops the functions, the setting and the
-- queue (queue rows only; files already deleted stay deleted). DEPLOY: database, then the edge function; each with the
-- owner's approval (NN-4); the switch stays off until the owner turns it on.
-- Rules: PRV-4, PRV-5, ARC-4, ARC-8, SCL-2, AUT-2, AUT-5, TEN-1, TEN-2, SEC-7, DB-1 to DB-4, DB-12, DB-13, QA-3.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
begin
  if to_regclass('public.business_export_jobs') is null or to_regprocedure('public.zella_setting(text,jsonb)') is null
     or to_regprocedure('public.zella_retention_on_hold(uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_export_files_purge_claim(integer)', '3ca766e9226dcfa6d84f31e97dfe54bd'),
      ('public.zella_export_files_purge_result(uuid,uuid,boolean,text)', '2965ac804bac0b183be709180d6ef3fa')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists with another definition', f.sig;
    end if;
  end loop;
end $$;

set local client_min_messages = warning;
create table if not exists public.export_file_purges (
  job_id uuid primary key references public.business_export_jobs (id) on delete cascade,
  business_id uuid not null references public.businesses (id) on delete cascade,
  status text not null default 'queued' check (status in ('queued', 'sending', 'done', 'failed')),
  attempts integer not null default 0,
  next_attempt_at timestamptz not null default now(),
  claim_token uuid,
  last_error text,
  files_deleted integer not null default 0,
  created_at timestamptz not null default now(),
  done_at timestamptz
);
comment on table public.export_file_purges is 'Business exports whose stored files are to be deleted (business-export worker, while export_file_purge_live is on)';
create index if not exists export_file_purges_due_idx on public.export_file_purges (next_attempt_at) where status in ('queued', 'sending', 'failed');
create index if not exists export_file_purges_business_idx on public.export_file_purges (business_id);
alter table public.export_file_purges enable row level security;
revoke all on public.export_file_purges from public, anon, authenticated;
grant all on public.export_file_purges to service_role;
insert into public.platform_settings (key, value) values ('export_file_purge_live', 'false'::jsonb) on conflict (key) do nothing;

create or replace function public.zella_export_files_purge_claim(p_limit integer default 20)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_items jsonb; v_due integer;
begin
  if not coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    select count(*) into v_due from public.business_export_jobs j
     where (j.status in ('expired', 'failed') or (j.status = 'ready' and j.expires_at < now()))
       and not public.zella_retention_on_hold(j.business_id)
       and not exists (select 1 from public.export_file_purges q where q.job_id = j.id and q.status = 'done');
    return jsonb_build_object('live', false, 'due', v_due, 'items', '[]'::jsonb);
  end if;
  update public.business_export_jobs set status = 'expired' where status = 'ready' and expires_at < now();
  insert into public.export_file_purges (job_id, business_id)
  select j.id, j.business_id from public.business_export_jobs j where j.status in ('expired', 'failed') and j.business_id is not null
  on conflict (job_id) do nothing;
  with c as (
    select q.job_id from public.export_file_purges q
     where ((q.status in ('queued', 'failed') and q.next_attempt_at <= now() and q.attempts < 10)
         or (q.status = 'sending' and q.next_attempt_at <= now() - interval '10 minutes' and q.attempts < 10))
       and not public.zella_retention_on_hold(q.business_id)
     order by q.next_attempt_at limit greatest(1, least(coalesce(p_limit, 20), 50)) for update skip locked),
  u as (
    update public.export_file_purges q set status = 'sending', attempts = q.attempts + 1, next_attempt_at = now(), claim_token = gen_random_uuid()
      from c where q.job_id = c.job_id returning q.job_id, q.claim_token)
  select coalesce(jsonb_agg(jsonb_build_object('job', u.job_id, 'token', u.claim_token,
           'paths', coalesce((select jsonb_agg(o.name order by o.name) from (
               select o.name from storage.objects o where o.bucket_id = 'business-exports' and o.name like u.job_id::text || '/%'
                order by o.name limit 1000) o), '[]'::jsonb))), '[]'::jsonb)
    into v_items from u;
  return jsonb_build_object('live', true, 'items', v_items);
end
$function$;

create or replace function public.zella_export_files_purge_result(p_job uuid, p_token uuid, p_ok boolean, p_error text default null)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare q public.export_file_purges; v_left integer; v_gone integer;
begin
  select * into q from public.export_file_purges where job_id = p_job and status = 'sending' and claim_token = p_token for update;
  if q.job_id is null then return 'not_this_claim'; end if;
  if not coalesce(p_ok, false) then
    update public.export_file_purges set status = 'failed', claim_token = null, last_error = left(coalesce(p_error, 'unknown error'), 300),
           next_attempt_at = now() + least(interval '1 day', interval '5 minutes' * power(2, least(attempts, 8)))
     where job_id = p_job;
    if q.attempts >= 10 then
      perform public.zella_platform_alert('export_file_purge_failed', 'The files of a business export could not be deleted',
        left(coalesce(p_error, 'unknown error'), 300), 'warning', q.business_id, p_job::text, '{}'::jsonb);
    end if;
    return 'failed';
  end if;
  -- the database checks storage itself: done only when no file of this export is left
  select count(*) into v_left from storage.objects where bucket_id = 'business-exports' and name like p_job::text || '/%';
  if v_left > 0 then
    update public.export_file_purges set status = 'queued', claim_token = null, last_error = null, next_attempt_at = now() where job_id = p_job;
    return 'more';
  end if;
  update public.export_file_purges set status = 'done', claim_token = null, last_error = null, done_at = now() where job_id = p_job;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (q.business_id, 'export.files_deleted', 'business_export', p_job, jsonb_build_object('attempts', q.attempts));
  return 'done';
end
$function$;

revoke all on function public.zella_export_files_purge_claim(integer), public.zella_export_files_purge_result(uuid, uuid, boolean, text)
  from public, anon, authenticated;
grant execute on function public.zella_export_files_purge_claim(integer), public.zella_export_files_purge_result(uuid, uuid, boolean, text) to service_role;
commit;
