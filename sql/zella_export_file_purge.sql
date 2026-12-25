-- Zella Voice: the stored files of ended business exports are deleted (PRV-4; owner decision D-139 and the owner's
-- instruction of 5 Dec 2026). Stacked on sql/zella_erase_customer_other_refs.sql (PR #698).
--
-- PURPOSE: a whole business export (sql/zella_business_export.sql) writes its files into the private business-exports
-- bucket under <job id>/. When the export expires (7 days), fails, or is ended by a customer erasure
-- (sql/zella_erase_customer_export_copies.sql), its download links stop, but nothing deleted the files: they stayed
-- forever, with every customer's data in them.
-- WHAT (the worker pattern of ARC-4 and provider_deletions: the database decides, the worker deletes and reports):
--   1. export_file_purges: one queue row per export whose files are to go (business_id, status queued, sending, done
--      or failed, attempts, failures, next_attempt_at, claim token, dispatched_at, last_error). business_id becomes null
--      when the business is deleted (on delete set null): the row stays and the files are still deleted; an export
--      whose business was deleted before it was queued is queued too (found by review). This null business_id, here
--      and on business_export_jobs, is a written exception to TEN-10 (owner decision D-229, 6 Dec 2026; PRV-4): both
--      tables are server only. Server only: row security on, no policies, no
--      grants to anon or authenticated (and the restrictive zella_mfa_required every table has).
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
--      growing delay (5 minutes doubling, at most a day). Failures are counted apart from claims (failures, not
--      attempts): a large export's partial batches never use them up, and a claim the worker never reported on
--      (10 minutes) counts as a failure. The tenth failure stops it and raises a platform alert (found by review).
--   5. zella_export_files_purge_dispatch(job, token) (server only): the worker calls it right before deleting an
--      export's files and deletes only on 'go'. It takes the legal hold lock that zella_legal_hold_place takes: with the
--      business on hold it answers 'held' and puts the item back unclaimed; a stale claim gets 'not_this_claim'.
--   6. Trigger zella_export_files_purge_hold_alert (after insert on legal_holds): a hold placed while a purge of that
--      business was let go and not reported yet raises one urgent alert (its files may have been deleted after the
--      hold; never a path). The hold itself is never refused (the D-111 rule for provider deletions; found by review).
--      Only a claim still 'sending' can have a delete in flight. A claim is timed out (failed, dispatched_at cleared)
--      only 10 minutes after it was made, and by then the worker that got 'go' has stopped: each storage call has a
--      20 second timeout and an edge function run ends well within 10 minutes. So a delete from an abandoned claim
--      ended before the claim was timed out, and a hold placed after that can't be overtaken by it (CodeAnt on #700).
--   7. Owner decision D-264 (8 Dec 2026): the files of an export that includes an erased customer go first. They are
--      deleted on the worker's next timed run, not at the moment of the erasure: nothing in this repository sets how
--      often that job runs (every 5 minutes is recommended). zella_erase_customer_records (D-139 follow up 4's version)
--      now, after ending the exports (follow up 2), records every export of the business that held the customer and
--      still has files (those it ended, and those already expired by time or failed, made after the customer existed:
--      audit export.erasure_files_due, found by review), and queues them all at the front of this queue (erased = true,
--      due now) while the switch is on; an item already queued, or failed and waiting for a retry, is moved to the front
--      with its wait reset (found by review). The claim hands out erased items before routine ones, and its sweep marks
--      as erased any such export that was not queued yet (recorded while the switch was off, or ended when it
--      finished), and any already in the queue and not done (queued, failed, or being purged: the erasure leaves an
--      item in flight as it is), so a claim that fails or times out is retried ahead of routine items (CodeAnt on #700).
--      The worker is not woken by the erasure itself: that needs a database call to the worker (its address
--      and a key the database holds), an owner decision.
--   The worker is the business-export edge function (purge.ts), on its existing timed job, which is off.
--   CLAIM TOKENS (TEN-13; answered on review): the queue stores each claim token as a plain uuid, as
--      business_export_jobs (sql/zella_business_export.sql, applied) and provider_deletions do. The token is a fencing
--      token, not a credential: only service_role can call the claim, result and dispatch functions (no grants to anon
--      or authenticated), the table has row security on and no policies, and a stale or wrong token only gets
--      'not_this_claim'. Anyone who could read the stored token could already call those functions. Hashing it would
--      add nothing the grants don't already give; it can be done for every queue together if the owner wants it.
-- VERSION GUARD (DB-3): each new function and the table must be absent or exactly this file's version; the functions it
-- uses (zella_setting, zella_retention_on_hold, zella_platform_alert) and the business_export_jobs table must exist;
-- zella_erase_customer_records must be D-139 follow up 4's version dd1e8ac8dd66ead9df96ee3a9ac960e8
-- (-> 4a55fad628e24aad1ead306114751c44) or this file's (ORDER: right after sql/zella_erase_customer_other_refs.sql).
-- Otherwise VERSION_MISMATCH and nothing changes. Runs at read committed only, after the schema change lock.
-- Also zella_export_left_out (sql/zella_export_list.sql, which goes first): the queue is named there, so no export holds it.
-- sql/zella_google_profile_sign_in.sql (#267) and sql/zella_export_owner_delivery.sql (#269) add their own entries to the same
-- list: all three go in any order, each keeps the others' entries and rolls back to the list it met.
-- SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: only the server (service_role) claims, dispatches and reports; nobody else can read the queue.
-- VERIFY: select public.zella_export_files_purge_claim(1);   -- {"live": false, ...} until the owner turns it on
-- TESTS: tests/export_file_purge/run.sh (isolated database only); web/supabase/functions/business-export/purge_test.ts.
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_export_file_purge_rollback.sql restores zella_erase_customer_records
-- exactly (ROLLBACK_DRIFT otherwise), then drops the functions, the trigger, the setting and the queue (queue rows only;
-- files already deleted stay deleted). It refuses (ROLLBACK_BLOCKED) while the switch is on, or while an export that held
-- an erased customer is still owed the deletion of its files (a queued erased item not done, or one recorded while the
-- switch was off whose files are still stored: CodeAnt on #700). DEPLOY: database, then the edge function; each with the
-- owner's approval (NN-4); the switch stays off until the owner turns it on.
-- Rules: PRV-4, PRV-5, ARC-4, ARC-8, SCL-2, AUT-2, AUT-5, TEN-1, TEN-2, SEC-7, DB-1 to DB-4, DB-12, DB-13, QA-3.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- every lock waits at most 2 seconds (AI-12): the table's foreign key to businesses and the trigger on legal_holds lock
-- those tables; on a timeout nothing changes, run it again
set local lock_timeout = '2s';

do $$
declare f record;
begin
  if to_regclass('public.business_export_jobs') is null or to_regprocedure('public.zella_setting(text,jsonb)') is null
     or to_regprocedure('public.zella_retention_on_hold(uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_export_files_purge_claim(integer)', 'd982c04ffb9871bcf33f56aa5596ef98'),
      ('public.zella_export_files_purge_result(uuid,uuid,boolean,text)', '8cdd814285fa1a4884375a68292c4a79'),
      ('public.zella_export_files_purge_dispatch(uuid,uuid)', 'df174344c35a0ec7209cec56cfe29de7'),
      ('public.zella_export_files_purge_hold_alert()', '143f23365396b5f13a74d8e702e280be')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists with another definition', f.sig;
    end if;
  end loop;
end $$;

-- a table of this name that this file did not make is refused, never reused (CodeAnt on #700): its columns and its key on
-- job_id, which the claim's ON CONFLICT needs, must be exactly these
do $$ begin
  if to_regclass('public.export_file_purges') is not null and (
       (select string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod), ', ' order by a.attnum) from pg_attribute a
         where a.attrelid = to_regclass('public.export_file_purges') and a.attnum > 0 and not a.attisdropped)
         is distinct from 'job_id uuid, business_id uuid, status text, attempts integer, failures integer, dispatched_at timestamp with time zone, next_attempt_at timestamp with time zone, claim_token uuid, last_error text, files_deleted integer, erased boolean, created_at timestamp with time zone, done_at timestamp with time zone'
       or not exists (select 1 from pg_constraint c where c.conrelid = to_regclass('public.export_file_purges') and c.contype = 'p' and pg_get_constraintdef(c.oid) = 'PRIMARY KEY (job_id)')) then
    raise exception 'VERSION_MISMATCH: public.export_file_purges exists and is not the table this file makes';
  end if;
end $$;

set local client_min_messages = warning;
create table if not exists public.export_file_purges (
  job_id uuid primary key references public.business_export_jobs (id) on delete cascade,
  -- null once the business is deleted: the row stays, so the files are still deleted (no hold can exist then:
  -- legal_holds.business_id is on delete restrict)
  business_id uuid references public.businesses (id) on delete set null,
  status text not null default 'queued' check (status in ('queued', 'sending', 'done', 'failed')),
  attempts integer not null default 0,     -- claims, partial batches included
  failures integer not null default 0,     -- failed results and abandoned claims only; 10 stops it with an alert
  dispatched_at timestamptz,               -- when the dispatch step last said 'go' for the current claim
  next_attempt_at timestamptz not null default now(),
  claim_token uuid,
  last_error text,
  files_deleted integer not null default 0,
  -- the export held a customer who was erased (D-264): its files are deleted first, on the worker's next run
  erased boolean not null default false,
  created_at timestamptz not null default now(),
  done_at timestamptz
);
comment on table public.export_file_purges is 'Business exports whose stored files are to be deleted (business-export worker, while export_file_purge_live is on)';
create index if not exists export_file_purges_due_idx on public.export_file_purges (next_attempt_at) where status in ('queued', 'sending', 'failed');
create index if not exists export_file_purges_business_idx on public.export_file_purges (business_id);
alter table public.export_file_purges enable row level security;
revoke all on public.export_file_purges from public, anon, authenticated;
grant all on public.export_file_purges to service_role;
do $$ begin   -- every table carries the two step rule, server only ones too
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'export_file_purges' and policyname = 'zella_mfa_required') then
    create policy zella_mfa_required on public.export_file_purges as restrictive for all to authenticated
      using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
  end if;
end $$;
insert into public.platform_settings (key, value) values ('export_file_purge_live', 'false'::jsonb) on conflict (key) do nothing;

create or replace function public.zella_export_files_purge_claim(p_limit integer default 20)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_items jsonb; v_due integer; v_lost record;
begin
  if not coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    select count(*) into v_due from public.business_export_jobs j
     where (j.status in ('expired', 'failed') or (j.status = 'ready' and j.expires_at < now()))
       and (j.business_id is null or not public.zella_retention_on_hold(j.business_id))
       and not exists (select 1 from public.export_file_purges q where q.job_id = j.id and q.status = 'done');
    return jsonb_build_object('live', false, 'due', v_due, 'items', '[]'::jsonb);
  end if;
  update public.business_export_jobs set status = 'expired' where status = 'ready' and expires_at < now();
  -- an export ended by a customer erasure (D-264) goes ahead of routine items, also one the erasure could not queue
  -- itself (ended while this switch was off, or ended later when it finished: zella_export_erasure_end), and one
  -- already in the queue, not done, when its customer was erased: queued, failed, or being purged (sending), which the
  -- erasure leaves as it is; so a claim that fails or times out is retried ahead of routine items (CodeAnt on #700)
  insert into public.export_file_purges as q (job_id, business_id, erased)
  select j.id, j.business_id, exists (select 1 from public.audit_logs a where a.entity_type = 'business_export' and a.entity_id = j.id
                                        and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'))
    from public.business_export_jobs j where j.status in ('expired', 'failed')
  on conflict (job_id) do update set erased = true,
    -- one waiting for its next try is due now; one in flight keeps its claim time, which its time out is counted from
    next_attempt_at = case when q.status = 'sending' then q.next_attempt_at else now() end
   where excluded.erased and not q.erased and q.status <> 'done';
  -- a claim the worker never reported on (it stopped or lost its answer) counts as a failure, with the same growing
  -- delay; the tenth stops the purge with an alert (AUT-5)
  for v_lost in
    update public.export_file_purges set status = 'failed', failures = failures + 1, claim_token = null, dispatched_at = null,
           last_error = 'the worker did not report', next_attempt_at = now() + least(interval '1 day', interval '5 minutes' * power(2, least(failures, 8)))
     where status = 'sending' and next_attempt_at <= now() - interval '10 minutes'
    returning job_id, business_id, failures
  loop
    if v_lost.failures >= 10 then
      perform public.zella_platform_alert('export_file_purge_failed', 'The files of a business export could not be deleted',
        'the worker did not report', 'warning', v_lost.business_id, v_lost.job_id::text, '{}'::jsonb);
    end if;
  end loop;
  with c as (
    select q.job_id from public.export_file_purges q
     where q.status in ('queued', 'failed') and q.next_attempt_at <= now() and q.failures < 10
       and (q.business_id is null or not public.zella_retention_on_hold(q.business_id))
     order by q.erased desc, q.next_attempt_at limit greatest(1, least(coalesce(p_limit, 20), 50)) for update skip locked),
  u as (
    update public.export_file_purges q set status = 'sending', attempts = q.attempts + 1, next_attempt_at = now(), claim_token = gen_random_uuid(),
           dispatched_at = null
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
    update public.export_file_purges set status = 'failed', failures = failures + 1, claim_token = null, dispatched_at = null,
           last_error = left(coalesce(p_error, 'unknown error'), 300),
           next_attempt_at = now() + least(interval '1 day', interval '5 minutes' * power(2, least(failures, 8)))
     where job_id = p_job;
    if q.failures + 1 >= 10 then
      perform public.zella_platform_alert('export_file_purge_failed', 'The files of a business export could not be deleted',
        left(coalesce(p_error, 'unknown error'), 300), 'warning', q.business_id, p_job::text, '{}'::jsonb);
    end if;
    return 'failed';
  end if;
  -- the database checks storage itself: done only when no file of this export is left
  select count(*) into v_left from storage.objects where bucket_id = 'business-exports' and name like p_job::text || '/%';
  if v_left > 0 then
    update public.export_file_purges set status = 'queued', claim_token = null, dispatched_at = null, last_error = null, next_attempt_at = now() where job_id = p_job;
    return 'more';
  end if;
  update public.export_file_purges set status = 'done', claim_token = null, dispatched_at = null, last_error = null, done_at = now() where job_id = p_job;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (q.business_id, 'export.files_deleted', 'business_export', p_job, jsonb_build_object('attempts', q.attempts));
  return 'done';
end
$function$;

-- The dispatch step (legal hold, PRV-4): the worker calls it right before it deletes an item's files, and deletes only
-- on 'go'. It takes the legal hold lock (the one zella_legal_hold_place takes), so a hold being placed is waited for:
-- with the business on hold it answers 'held' and puts the item back in the queue unclaimed (claims skip it while the
-- hold lasts); with the claim no longer current it answers 'not_this_claim'. A hold placed after 'go' can't stop a
-- delete already sent: zella_export_files_purge_hold_alert then tells a person (the D-111 rule for provider deletions).
create or replace function public.zella_export_files_purge_dispatch(p_job uuid, p_token uuid)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare q public.export_file_purges;
begin
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  select * into q from public.export_file_purges where job_id = p_job and status = 'sending' and claim_token = p_token for update;
  if q.job_id is null then return 'not_this_claim'; end if;
  if q.business_id is not null and public.zella_retention_on_hold(q.business_id) then
    update public.export_file_purges set status = 'queued', claim_token = null, dispatched_at = null, next_attempt_at = now() where job_id = p_job;
    return 'held';
  end if;
  update public.export_file_purges set dispatched_at = now() where job_id = p_job;
  return 'go';
end
$function$;

-- A hold placed while a purge of that business was let go and not reported yet: its files may have been deleted after
-- the hold; one alert for a person, with the count only (never a path). The hold itself is never refused.
create or replace function public.zella_export_files_purge_hold_alert()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare n integer;
begin
  select count(*) into n from public.export_file_purges
   where business_id = new.business_id and status = 'sending' and dispatched_at is not null;
  if n > 0 then
    perform public.zella_platform_alert('export_file_purge_during_hold',
      'Business export files may have been deleted after a legal hold was placed',
      n || ' export purge(s) were already under way when the hold was placed; check which files are left', 'urgent',
      new.business_id, new.id::text, jsonb_build_object('purges', n));
  end if;
  return null;
end
$function$;
drop trigger if exists zella_export_files_purge_hold_alert on public.legal_holds;
create trigger zella_export_files_purge_hold_alert after insert on public.legal_holds
  for each row execute function public.zella_export_files_purge_hold_alert();

revoke all on function public.zella_export_files_purge_claim(integer), public.zella_export_files_purge_result(uuid, uuid, boolean, text),
  public.zella_export_files_purge_dispatch(uuid, uuid), public.zella_export_files_purge_hold_alert()
  from public, anon, authenticated;
grant execute on function public.zella_export_files_purge_claim(integer), public.zella_export_files_purge_result(uuid, uuid, boolean, text),
  public.zella_export_files_purge_dispatch(uuid, uuid) to service_role;

-- D-264 (owner, 8 Dec 2026): the customer erasure queues the exports that held the customer at the front of this queue
-- (zella_erase_customer_records, D-139 follow up 4's version dd1e8ac8dd66ead9df96ee3a9ac960e8 -> 4a55fad628e24aad1ead306114751c44, or this file's).
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer_records(uuid,uuid)');
  known constant jsonb := jsonb_build_object('dd1e8ac8dd66ead9df96ee3a9ac960e8', '4a55fad628e24aad1ead306114751c44');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) x where x.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$
end
$function$$o$, ''))) / length($o$
end
$function$$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$
end
$function$$o$, $n$
  -- the files of the exports that held this customer go to the front of the export file purge queue (owner decision
  -- D-264, 8 Dec 2026), and are deleted on the worker's next timed run, first in its batch. Those this erasure ended
  -- (follow up 2), and those already ended before it (expired by time, or failed) that were made after the customer
  -- existed and whose files are not deleted yet (found by review): each of those is recorded
  -- (export.erasure_files_due, no personal data), so the claim's sweep puts it ahead too while the switch is off.
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  select p_business_id, 'export.erasure_files_due', 'business_export', j.id, jsonb_build_object('reason', 'customer_erased')
    from public.business_export_jobs j
   where j.business_id = p_business_id and j.status in ('expired', 'failed')
     and exists (select 1 from public.customers c where c.id = p_customer_id and c.created_at <= coalesce(j.finished_at, now()))
     and not exists (select 1 from public.export_file_purges q where q.job_id = j.id and q.status = 'done')
     and not exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                      and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'));
  -- queued now, only while export_file_purge_live is on (ARC-8). An item already queued, or failed and waiting for its
  -- retry, is moved to the front, its wait reset (found by review)
  if coalesce(public.zella_setting('export_file_purge_live', 'false'::jsonb) = 'true'::jsonb, false) then
    insert into public.export_file_purges as q (job_id, business_id, erased, next_attempt_at)
    select j.id, j.business_id, true, now() from public.business_export_jobs j
     where j.business_id = p_business_id and j.status in ('expired', 'failed')
       and exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'business_export'
                     and a.entity_id = j.id and a.action in ('export.ended_for_erasure', 'export.erasure_files_due'))
    on conflict (job_id) do update set erased = true, next_attempt_at = now()
     where q.status in ('queued', 'failed');
  end if;
end
$function$$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
end $zdo$;

-- the queue is Zella Voice's own record of an export, so a business's export leaves it out: named in sql/zella_export_list.sql's
-- list of tables left out (D-185, F-18: every table with a business_id is in one of its two lists)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_left_out()');
  known constant jsonb := jsonb_build_object('5ccd91c7ae5c29c98d1f3147a3a3729c', '54d8b9985e8ab4a8df3bd9e401f1c05b',
    '99e1f67b5e74632b79600f036950ddb3', '1f396ffce4e6d2db9559f41c7259276c',
    'd9da95162b4eaafc473479e67ea216a1', '2eafec2a063e8797985d36dfe751f32b', '4e1474fad633b1a90b2790a0fc48496f', '6f736a8eca7d1ac2428de9605f6f6222');   -- as it is, after #269, after #267, after both
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_export_left_out() is missing (sql/zella_export_list.sql goes first)'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) x where x.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_export_left_out() is not a version this file was written for'; end if;
  d := replace(d, $o$'discount_approvals',$o$, $n$'discount_approvals', 'export_file_purges',$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_export_left_out() definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_export_left_out() differs'; end if;
end $zdo$;

commit;
