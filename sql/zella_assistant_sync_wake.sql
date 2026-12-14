-- Zella Voice: a dedicated receptionist for every business, step 3 part 5: the assistant-sync worker is woken by events,
-- not by polling (owner direction, 9 Dec 2026; D-276 spec §3.3, §3.6; ARC-5, ARC-9, REQ-AUT-10). The pattern of
-- sql/zella_email_delivery.sql (zella_kick_platform_emails, zella_dispatch_platform_emails): a database event ->
-- net.http_post, the secret kept in Vault, a timer only as a safety net that calls nothing when nothing is due.
-- Needs sql/zella_assistant_sync_queue.sql. Nothing here talks to Vapi.
--   assistant_sync_wakes            server only: each wake sent (its time), so a burst of edits makes one call.
--   zella_assistant_sync_wake(at, reason)   server only. Calls the assistant-sync edge function once, with body
--       { task: 'sync', not_before: at }: the function answers at once and runs the queue at that time (the debounce
--       stays in the database: 60 s after an edit, 10 s after a publish). Not called when a wake is already sent for
--       that moment (a wake due between at and 15 s after it, sent in the last 5 minutes); when assistant_sync_url isn't
--       an https address ('not_set_up', the state this file leaves it in); without the Vault secret ('no_secret'); or
--       while another transaction is waking it ('busy': that wake, or the safety net, picks the work up).
--   zella_assistant_sync_kick(at)   the same, but never fails the save that called it (a warning with the SQLSTATE).
--   zella_assistant_mark_wanted and zella_assistant_mark_dirty (part 2's 1e0d7b7d and 0e63d89c, exact text changes,
--       archived): after marking, they kick for the row's debounced time. Ten quick saves keep one time, so one call.
--   zella_assistant_sync_check(secret)      server only: the edge function's check of the X-Zella-Secret header.
--   zella_dispatch_assistant_sync(task)     the safety net. 'sync': counts due rows through the queue's indexes (due
--       retries and back-offs, verifies due, a send stuck 10 minutes, a claim never let go) and calls only when there
--       are any ('nothing_due' otherwise: no HTTP call). 'orphans': the daily orphan sweep, only while
--       dedicated_receptionist_live is on. pg_cron jobs, created SWITCHED OFF (turning them on is the owner's step):
--         zella_assistant_sync_safety   every 15 minutes: zella_assistant_sync_sweep(100), then the 'sync' dispatch
--         zella_assistant_sync_orphans  daily at 03:17: the 'orphans' dispatch
-- Settings: assistant_sync_url ('""', recorded in zella_migration_settings); Vault secret zella_assistant_sync_secret
-- (made here, never printed). Read committed only, under the zella_schema_change lock; 3 second lock wait. Version guard:
-- the new functions absent or exactly this file's; the two mark functions part 2's or this file's, otherwise
-- VERSION_MISMATCH. Safe to run twice. Needs the owner's approval (NN-4). Verify: tests/assistant_sync_wake/run.sh.
-- Rollback: sql/rollback/zella_assistant_sync_wake_rollback.sql.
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
declare f record; d text;
begin
  for f in select * from (values
      ('public.zella_assistant_sync_wake(timestamp with time zone,text)', 'a3be735e5921218ff73eb713f08e81bb'),
      ('public.zella_assistant_sync_kick(timestamp with time zone)', 'ca9870af1ca2c069b08e8a53a5abe50c'),
      ('public.zella_assistant_sync_check(text)', '9933448bdacb3fcdf9f14484bcf1e698'),
      ('public.zella_dispatch_assistant_sync(text)', '5c15454e06914e8b2447d54795962358')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % already exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.zella_migration_settings') is null
     or to_regprocedure('public.zella_assistant_sync_sweep(integer)') is null or to_regprocedure('public.zella_dedicated_receptionist_live()') is null
     or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null or to_regclass('vault.decrypted_secrets') is null
     or not exists (select 1 from pg_proc p where p.pronamespace = to_regnamespace('vault') and p.proname = 'create_secret'
                      and p.pronargs - p.pronargdefaults <= 3 and p.pronargs >= 3) then
    raise exception 'VERSION_MISMATCH: apply sql/zella_assistant_sync_queue.sql first (or pg_net or Vault is missing)';
  end if;
  for f in select * from (values
      ('public.zella_assistant_mark_wanted(uuid)', '1e0d7b7de888af6b721dc5fa263ab16e', 'f55da172fc3b68096a298335a77d7f50'),
      ('public.zella_assistant_mark_dirty(uuid,text)', '0e63d89c5a849d46a6d08adf404a0d3f', '0f50335d915e9923e95710e0715a5ca5')) v(sig, base, mine) loop
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.base then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_assistant_sync_wake', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> f.mine then
      raise exception 'VERSION_MISMATCH: % is neither part 2''s version (%) nor this file''s', f.sig, f.base;
    end if;
  end loop;
end $$;

-- the address (empty: nothing is called until the owner sets it) and the call secret, made inside Vault
with i as (insert into public.platform_settings (key, value) values ('assistant_sync_url', '""'::jsonb) on conflict (key) do nothing returning key)
insert into public.zella_migration_settings (migration, key) select 'zella_assistant_sync_wake', key from i on conflict do nothing;
do $$ begin
  if not exists (select 1 from vault.secrets where name = 'zella_assistant_sync_secret') then
    perform vault.create_secret(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'zella_assistant_sync_secret',
                                'Zella Voice: assistant-sync edge function call secret');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_assistant_sync_wake', 'created: vault zella_assistant_sync_secret', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

create table if not exists public.assistant_sync_wakes (
  id bigint generated always as identity primary key,
  wake_at timestamptz not null,
  reason text not null check (length(reason) between 1 and 40),
  created_at timestamptz not null default now()
);
comment on table public.assistant_sync_wakes is 'Each wake of the assistant-sync edge function (server record; no business data): one call per debounced moment';
create index if not exists assistant_sync_wakes_at_idx on public.assistant_sync_wakes (wake_at);
alter table public.assistant_sync_wakes enable row level security;
revoke all on public.assistant_sync_wakes from public, anon, authenticated;
grant all on public.assistant_sync_wakes to service_role;
-- what the safety net counts, each through an index (the queue's own (sync, next_attempt_at) index covers due work)
create index if not exists business_assistants_verify_due_idx on public.business_assistants (verify_due_at) where lifecycle = 'active' and sync = 'in_sync';
create index if not exists business_assistants_in_flight_idx on public.business_assistants (sent_at, claimed_at) where sync in ('claimed', 'sending');

CREATE OR REPLACE FUNCTION public.zella_assistant_sync_wake(p_at timestamp with time zone, p_reason text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_url text := nullif(trim(public.zella_setting('assistant_sync_url', '""'::jsonb) #>> '{}'), ''); v_secret text;
        v_at timestamptz := greatest(coalesce(p_at, now()), now());
begin
  if v_url is null or v_url !~ '^https://' then return 'not_set_up'; end if;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_assistant_sync_secret' limit 1;
  if v_secret is null then return 'no_secret'; end if;
  -- one waker at a time; a save never waits for another one's wake (that wake, or the safety net, covers it)
  if not pg_try_advisory_xact_lock(hashtextextended('zella_assistant_sync_wake', 0)) then return 'busy'; end if;
  if exists (select 1 from public.assistant_sync_wakes w where w.wake_at between v_at and v_at + interval '15 seconds'
               and w.created_at > now() - interval '5 minutes')
     -- the safety net: a run woken in the last minute for now is still claiming what is due
     or (p_reason = 'safety_net' and exists (select 1 from public.assistant_sync_wakes w where w.wake_at between now() - interval '60 seconds' and now()
                                               and w.created_at > now() - interval '60 seconds')) then
    return 'already_woken';
  end if;
  delete from public.assistant_sync_wakes where created_at < now() - interval '1 day';
  insert into public.assistant_sync_wakes (wake_at, reason) values (v_at, left(coalesce(nullif(p_reason, ''), 'kick'), 40));
  -- pg_net sends only after this transaction commits, never waited for (ARC-9); the call carries no business data
  perform net.http_post(url := v_url, headers := jsonb_build_object('Content-Type', 'application/json', 'X-Zella-Secret', v_secret),
                        body := jsonb_build_object('task', 'sync', 'not_before', to_char(v_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')),
                        timeout_milliseconds := 5000);
  return 'called';
end $function$;
revoke all on function public.zella_assistant_sync_wake(timestamp with time zone, text) from public, anon, authenticated;
grant execute on function public.zella_assistant_sync_wake(timestamp with time zone, text) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_sync_kick(p_at timestamp with time zone)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  return public.zella_assistant_sync_wake(p_at, 'mark');
exception when others then
  -- a wake never fails the save that asked for it: the next kick or the safety net picks the work up
  raise warning 'zella_assistant_sync_kick: %', sqlstate;
  return 'failed';
end $function$;
revoke all on function public.zella_assistant_sync_kick(timestamp with time zone) from public, anon, authenticated;
grant execute on function public.zella_assistant_sync_kick(timestamp with time zone) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_sync_check(p_secret text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text;
begin
  select decrypted_secret into v from vault.decrypted_secrets where name = 'zella_assistant_sync_secret' limit 1;
  return v is not null and length(v) >= 32 and p_secret is not null and p_secret = v;
end $function$;
revoke all on function public.zella_assistant_sync_check(text) from public, anon, authenticated;
grant execute on function public.zella_assistant_sync_check(text) to service_role;

CREATE OR REPLACE FUNCTION public.zella_dispatch_assistant_sync(p_task text DEFAULT 'sync'::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_url text := nullif(trim(public.zella_setting('assistant_sync_url', '""'::jsonb) #>> '{}'), ''); v_secret text; n bigint;
begin
  if p_task not in ('sync', 'orphans') then raise exception 'BAD_INPUT' using detail = 'task'; end if;
  if v_url is null or v_url !~ '^https://' then return 'not_set_up'; end if;
  if p_task = 'orphans' then
    if not public.zella_dedicated_receptionist_live() then return 'switch_off'; end if;
    select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_assistant_sync_secret' limit 1;
    if v_secret is null then return 'no_secret'; end if;
    perform net.http_post(url := v_url, headers := jsonb_build_object('Content-Type', 'application/json', 'X-Zella-Secret', v_secret),
                          body := '{"task":"orphans"}'::jsonb, timeout_milliseconds := 5000);
    return 'called';
  end if;
  -- what the worker would claim now, each part through an index; nothing due -> no call at all
  select (select count(*) from public.business_assistants a
           where a.lifecycle in ('wanted', 'active') and a.sync in ('pending', 'failed', 'unknown', 'drifted', 'dry_run') and a.next_attempt_at <= now()
             and (a.sync <> 'dry_run' or public.zella_dedicated_receptionist_live()))
       + (select count(*) from public.business_assistants a where a.lifecycle = 'active' and a.sync = 'in_sync' and a.verify_due_at <= now())
       + (select count(*) from public.business_assistants a where a.sync in ('claimed', 'sending')
           and (a.sent_at < now() - interval '10 minutes' or a.claimed_at < now() - interval '10 minutes'))
    into n;
  if n = 0 then return 'nothing_due'; end if;
  return public.zella_assistant_sync_wake(now(), 'safety_net');
end $function$;
revoke all on function public.zella_dispatch_assistant_sync(text) from public, anon, authenticated;
grant execute on function public.zella_dispatch_assistant_sync(text) to service_role;

-- the two mark functions: kick after marking (exact text changes on part 2's versions)
do $$
declare d text; n text;
  sw constant text := 'public.zella_assistant_mark_wanted(uuid)';
  sd constant text := 'public.zella_assistant_mark_dirty(uuid,text)';
  w1 constant text := $o$    perform public.zella_assistant_event(r, 'wanted', null, '{}'::jsonb, null);
  elsif r.lifecycle = 'deleted' then$o$;
  w1n constant text := $n$    perform public.zella_assistant_event(r, 'wanted', null, '{}'::jsonb, null);
    perform public.zella_assistant_sync_kick(r.next_attempt_at);   /* zella_assistant_sync_wake: event based */
  elsif r.lifecycle = 'deleted' then$n$;
  w2 constant text := $o$     where id = r.id returning * into r;
  end if;
  return jsonb_build_object('ok', r.lifecycle in ('wanted', 'active'), 'row_id', r.id, 'lifecycle', r.lifecycle);$o$;
  w2n constant text := $n$     where id = r.id returning * into r;
    perform public.zella_assistant_sync_kick(r.next_attempt_at);   /* zella_assistant_sync_wake: event based */
  end if;
  return jsonb_build_object('ok', r.lifecycle in ('wanted', 'active'), 'row_id', r.id, 'lifecycle', r.lifecycle);$n$;
  d1 constant text := $o$    update public.business_assistants set sync = 'pending', next_attempt_at = v_at, updated_at = now() where id = r.id;
    return true;$o$;
  d1n constant text := $n$    update public.business_assistants set sync = 'pending', next_attempt_at = v_at, updated_at = now() where id = r.id;
    perform public.zella_assistant_sync_kick(v_at);   /* zella_assistant_sync_wake: one call per debounced moment */
    return true;$n$;
  d2 constant text := $o$    update public.business_assistants set next_attempt_at = least(next_attempt_at, v_at), updated_at = now() where id = r.id;
    return true;$o$;
  d2n constant text := $n$    update public.business_assistants set next_attempt_at = least(next_attempt_at, v_at), updated_at = now() where id = r.id
    returning next_attempt_at into v_at;
    perform public.zella_assistant_sync_kick(v_at);   /* zella_assistant_sync_wake: the same moment, so no second call */
    return true;$n$;
begin
  d := pg_get_functiondef(sw::regprocedure);
  if md5(d) = '1e0d7b7de888af6b721dc5fa263ab16e' then
    if (length(d) - length(replace(d, w1, ''))) <> length(w1) or (length(d) - length(replace(d, w2, ''))) <> length(w2) then
      raise exception 'VERSION_MISMATCH: the text this file changes is not in % exactly once', sw;
    end if;
    n := replace(replace(d, w1, w1n), w2, w2n);
    if md5(n) <> 'f55da172fc3b68096a298335a77d7f50' then raise exception 'VERSION_MISMATCH: % would not be this file''s version', sw; end if;
    execute n;
  end if;
  d := pg_get_functiondef(sd::regprocedure);
  if md5(d) = '0e63d89c5a849d46a6d08adf404a0d3f' then
    if (length(d) - length(replace(d, d1, ''))) <> length(d1) or (length(d) - length(replace(d, d2, ''))) <> length(d2) then
      raise exception 'VERSION_MISMATCH: the text this file changes is not in % exactly once', sd;
    end if;
    n := replace(replace(d, d1, d1n), d2, d2n);
    if md5(n) <> '0f50335d915e9923e95710e0715a5ca5' then raise exception 'VERSION_MISMATCH: % would not be this file''s version', sd; end if;
    execute n;
  end if;
  if md5(pg_get_functiondef(sw::regprocedure)) <> 'f55da172fc3b68096a298335a77d7f50' or md5(pg_get_functiondef(sd::regprocedure)) <> '0f50335d915e9923e95710e0715a5ca5' then
    raise exception 'VERSION_MISMATCH: the mark functions are not this file''s versions';
  end if;
end $$;

-- the safety net, created SWITCHED OFF (the owner turns each on); even on, nothing is called until assistant_sync_url is set
do $$ declare j record; v_id bigint; begin
  if to_regnamespace('cron') is null then return; end if;
  for j in select * from (values
      ('zella_assistant_sync_safety', '*/15 * * * *', 'select public.zella_assistant_sync_sweep(100); select public.zella_dispatch_assistant_sync(''sync'')'),
      ('zella_assistant_sync_orphans', '17 3 * * *', 'select public.zella_dispatch_assistant_sync(''orphans'')')) v(name, sched, cmd) loop
    if not exists (select 1 from cron.job where jobname = j.name) then
      v_id := cron.schedule(j.name, j.sched, j.cmd);
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        update cron.job set active = false where jobid = v_id;
      end if;
      -- recorded, so the rollback removes only a job this file made (a job of that name made before it stays)
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_assistant_sync_wake', 'created: cron ' || j.name, 'created by this migration', md5('created'))
      on conflict (migration, signature) do nothing;
    end if;
  end loop;
end $$;

commit;
