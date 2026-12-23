-- Zella Voice: a dedicated receptionist for every business, step 2c part 2: the database-owned sync queue (owner
-- decision D-276, 9 Dec 2026; spec docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md §3.1 to §3.7,
-- §4.4; ARC-4, AUT-2, AUT-5, SCL-2, TEN-13). Needs sql/zella_dedicated_receptionist.sql (its tables and switch) and
-- sql/zella_provider_deletions_assistant.sql (provider_deletions takes object_kind 'assistant'). Nothing here talks to
-- Vapi: the assistant-sync worker (a later pull request) claims, asks, sends and reports. While
-- dedicated_receptionist_live is off, dispatch answers dry_run and nothing is ever sent.
--   zella_assistant_stopped(business)          server only: why the business takes no calls now (cancelled, frozen for
--                                              deletion, suspended, inactive, the payment stop when enforced), else null.
--   zella_assistant_desired(business)          server only: { ready, hash, assistant, version_id }; hash = md5 of
--                                              zella_assistant_config(business) -> 'assistant' (the eval runner's hash),
--                                              until the routing file splits the per-call parts out.
--   zella_assistant_mark_wanted(business)      server only, idempotent: makes the row (wanted, pending) when the business
--                                              is in scope, not stopped, has an active number with a Vapi id and
--                                              settings that can be sent; a deleted row starts again (D-25).
--   zella_assistant_mark_dirty(business, why)  server only: a newer desired version is waiting; debounce 60 s, 10 s for a
--                                              publish ('publish'); a row already pending sooner keeps its time.
--   Triggers (nothing existing is replaced): a version published (agent_config_versions: publish and rollback) marks
--   the business dirty (10 s); a knowledge item becoming, staying or leaving ready marks it dirty (60 s); cancellation
--   retires the row and queues its Vapi id in provider_deletions (business_deletion); a deletion freeze retires it and
--   "Keep my account" reactivates it; a resumed business's deferred syncs run at once; provider_deletions done or
--   not_found marks it deleted (cancelled, by a legal hold: back to retired); a business row can't be deleted while its
--   assistant is active (retire, queue, purge), and a retired id not yet queued is queued first.
--   zella_assistant_sync_claim(limit)          server only: at most 20 (SCL-2), SKIP LOCKED, within the platform rate
--                                              (assistant_sync_per_minute, halved for 10 minutes after a 429; none for 15
--                                              minutes after a 401 or 403). Envelopes (TEN-13): row, business, operation
--                                              (create, update, verify, reconcile), generation, claim token, payload built
--                                              here from the database. Same hash and verified: skipped_same, nothing sent.
--                                              sending for 10 minutes -> unknown (never retried blind); claimed for 10
--                                              minutes without a go -> pending.
--   zella_assistant_sync_dispatch(row, claim)  server only, right before the request: go (-> sending), dry_run (switch
--                                              off: recorded, nothing sent), or stale, stopped, out_of_scope, retired,
--                                              not_claimed (nothing sent).
--   zella_assistant_sync_result(row, claim, outcome, vapi_id, vapi_updated_at, echo_hash, http_status, retry_after_s)
--                                              server only, for that claim only (a second result counts once). The §3.6
--                                              table: 2xx in_sync (a late answer never overwrites a newer generation: the
--                                              row goes back to pending), 400/422 failed + urgent assistant_sync_refused,
--                                              401/403 failed + vapi_key_problem (the queue backs off), 404 on update or
--                                              verify -> wanted again + assistant_missing, 429 no attempt + Retry-After,
--                                              5xx after go -> unknown, network before go -> pending, after go -> unknown.
--                                              Reconcile: found (adopt), absent (a create twice 5 minutes apart, then
--                                              create again). Verify: drift (echo hash or a later updatedAt) -> drifted,
--                                              assistant_drift once a day, repaired by the next update. Back-off 1, 5, 15,
--                                              60 minutes, then 6 hours; dead letter at 10 attempts with one alert.
--   zella_assistant_sync_sweep(limit)          server only (the slow safety sweep, §3.3 (5)): rows for in-scope
--                                              businesses that have none, dirty marks for settings changed by any path,
--                                              verify due daily. No schedule is created (the sweep is off until one is).
--   zella_admin_business_assistant_requeue(business, reason)
--                                              a Zella Voice admin with ai.configure and two step sign in: a dead letter
--                                              back in the queue, else "Sync now"; audited, a reason.
-- Read committed only, under the zella_schema_change lock; 3 second lock wait. Version guard: every function absent or
-- exactly this file's, otherwise VERSION_MISMATCH. Safe to run twice. Needs the owner's approval before it is applied
-- (NN-4). Verify: tests/assistant_sync_queue/run.sh. Rollback: sql/rollback/zella_assistant_sync_queue_rollback.sql.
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
  for f in select * from (values
      ('public.zella_assistant_stopped(uuid)', '51cdf9ee2c09aeb219d666d28890ce74'),
      ('public.zella_assistant_desired(uuid)', '85bf30f415748d011f2934dbcb5c3a49'),
      ('public.zella_assistant_event(public.business_assistants,text,integer,jsonb,uuid)', 'cd8b2d8c7911183eeab7575c16663143'),
      ('public.zella_assistant_backoff(integer)', '09e37c67b437e6625abb92a2a8a2e8d6'),
      ('public.zella_assistant_mark_wanted(uuid)', '1e0d7b7de888af6b721dc5fa263ab16e'),
      ('public.zella_assistant_mark_dirty(uuid,text)', '0e63d89c5a849d46a6d08adf404a0d3f'),
      ('public.zella_assistant_queue_deletion(uuid)', '9ee1b0e118a79ebc1d30249fa00dbe8a'),
      ('public.zella_assistant_retire(uuid,boolean)', '82d2ea0482ac911ddfdb2c3e7dd482e7'),
      ('public.zella_assistant_sync_claim(integer)', '8fe09ee45fd8939d8d6dded136c55011'),
      ('public.zella_assistant_sync_dispatch(uuid,uuid)', 'eff1a8bb08b552e57829fed7c1b79c86'),
      ('public.zella_assistant_sync_result(uuid,uuid,text,text,timestamp with time zone,text,integer,integer)', 'a37461cbcaa27d919cacc89a35a58da6'),
      ('public.zella_assistant_sync_sweep(integer)', '7d4ba7b0183a17d506ec8fc3121184b2'),
      ('public.zella_admin_business_assistant_requeue(uuid,text)', '0b74806ab9e70d0dd66f0d914ec7dd4d'),
      ('public.zella_assistant_on_publish()', 'e33921d305762e481725e68a27a5de95'),
      ('public.zella_assistant_on_knowledge()', '3ad76271d769ddce78e0eb6b39f4e740'),
      ('public.zella_assistant_on_business()', '465556b5c4cc3cd9cbc2775ed6dcfca7'),
      ('public.zella_assistant_on_business_delete()', 'a3eefe7330b0ffb534813d4fdd215be3'),
      ('public.zella_assistant_on_deletion_request()', '7609ff283f9e0ad2144ff8b06dbc4996'),
      ('public.zella_assistant_on_provider_deletion()', '92d9318ed2e9a127433a895744fb43d0')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % already exists and is not this file''s version', f.sig;
    end if;
  end loop;
  -- sql/zella_dedicated_receptionist.sql, exactly
  if to_regprocedure('public.zella_assistant_in_scope(uuid)') is null
     or md5(pg_get_functiondef('public.zella_assistant_in_scope(uuid)'::regprocedure)) <> '9f4003d032a5d96f44da156c71f16e44'
     or to_regprocedure('public.zella_dedicated_receptionist_live()') is null
     or md5(pg_get_functiondef('public.zella_dedicated_receptionist_live()'::regprocedure)) <> '640b34c815c70f34876dfa830651dbf2'
     or to_regclass('public.business_assistants') is null or to_regclass('public.business_assistant_events') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_dedicated_receptionist.sql first';
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.provider_deletions'::regclass and contype = 'c'
                    and pg_get_constraintdef(oid) like '%object_kind%' and pg_get_constraintdef(oid) like '%''assistant''%') then
    raise exception 'VERSION_MISMATCH: provider_deletions doesn''t take assistants; apply sql/zella_provider_deletions_assistant.sql first';
  end if;
  if to_regprocedure('public.zella_assistant_config(uuid)') is null or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_resolve_platform_alerts(text,uuid,text,text)') is null
     or to_regclass('public.knowledge_items') is null or to_regclass('public.business_deletion_requests') is null then
    raise exception 'VERSION_MISMATCH: zella_assistant_config, the platform alert functions, knowledge_items or business_deletion_requests is missing';
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_assistant_stopped(p_business_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b public.businesses; v_pay jsonb;
begin
  select * into b from public.businesses x where x.id = p_business_id;
  if not found then return 'not_found'; end if;
  if b.cancelled_at is not null then return 'cancelled'; end if;
  if exists (select 1 from public.business_deletion_requests d where d.business_id = p_business_id and d.froze_business
               and d.status in ('requested', 'confirmed', 'blocked')) then return 'frozen'; end if;
  if b.suspended_at is not null then return 'suspended'; end if;
  if not coalesce(b.is_active, false) then return 'inactive'; end if;
  -- the payment stop (sql/zella_payment_stop.sql), only while it stops calls (payment_stop_live)
  if to_regprocedure('public.zella_payment_stop(uuid)') is not null then
    execute 'select public.zella_payment_stop($1)' into v_pay using p_business_id;
    if coalesce((v_pay ->> 'enforced')::boolean, false) then return 'payment_stop'; end if;
  end if;
  return null;
end $function$;
revoke all on function public.zella_assistant_stopped(uuid) from public, anon, authenticated;
grant execute on function public.zella_assistant_stopped(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_desired(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c jsonb := public.zella_assistant_config(p_business_id);
begin
  return jsonb_build_object('ready', coalesce((c ->> 'ready_to_send')::boolean, false), 'hash', md5((c -> 'assistant')::text),
    'assistant', c -> 'assistant',
    'version_id', (select v.id from public.agent_config_versions v where v.business_id = p_business_id and v.status = 'published'
                    order by v.published_at desc nulls last, v.version desc limit 1));
end $function$;
revoke all on function public.zella_assistant_desired(uuid) from public, anon, authenticated;
grant execute on function public.zella_assistant_desired(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_event(r public.business_assistants, p_kind text, p_http integer, p_detail jsonb, p_actor uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into public.business_assistant_events (business_id, assistant_row, kind, generation, hash, http_status, actor, detail)
  values (r.business_id, r.id, p_kind, coalesce(r.in_flight_generation, r.desired_generation), coalesce(r.in_flight_hash, r.desired_hash),
          p_http, p_actor, coalesce(p_detail, '{}'::jsonb));
$function$;
revoke all on function public.zella_assistant_event(public.business_assistants, text, integer, jsonb, uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_backoff(p_attempts integer)
 RETURNS interval
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- 1 min, 5 min, 15 min, 1 h, 6 h, then every 6 h (§3.6)
  select case when p_attempts <= 1 then interval '1 minute' when p_attempts = 2 then interval '5 minutes'
              when p_attempts = 3 then interval '15 minutes' when p_attempts = 4 then interval '1 hour' else interval '6 hours' end
$function$;
revoke all on function public.zella_assistant_backoff(integer) from public, anon, authenticated;
grant execute on function public.zella_assistant_backoff(integer) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_mark_wanted(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants; v_stop text;
begin
  if not public.zella_assistant_in_scope(p_business_id) then return jsonb_build_object('ok', false, 'reason', 'out_of_scope'); end if;
  v_stop := public.zella_assistant_stopped(p_business_id);
  if v_stop is not null then return jsonb_build_object('ok', false, 'reason', v_stop); end if;
  if not exists (select 1 from public.business_phone_numbers n where n.business_id = p_business_id and n.status = 'active' and n.vapi_phone_number_id is not null) then
    return jsonb_build_object('ok', false, 'reason', 'no_number');
  end if;
  if not (public.zella_assistant_desired(p_business_id) ->> 'ready')::boolean then return jsonb_build_object('ok', false, 'reason', 'not_ready'); end if;
  select * into r from public.business_assistants a where a.business_id = p_business_id for update;
  if not found then
    insert into public.business_assistants (business_id) values (p_business_id) on conflict (business_id) do nothing returning * into r;
    if r.id is null then select * into r from public.business_assistants a where a.business_id = p_business_id; end if;
    perform public.zella_assistant_event(r, 'wanted', null, '{}'::jsonb, null);
  elsif r.lifecycle = 'deleted' then
    -- a business that comes back after its assistant was deleted gets a fresh one (D-25); the old id's tail stays in the log
    perform public.zella_assistant_event(r, 'wanted', null, jsonb_build_object('previous_id_tail', right(r.vapi_assistant_id, 6)), null);
    update public.business_assistants set lifecycle = 'wanted', sync = 'pending', vapi_assistant_id = null, create_key = gen_random_uuid(),
           synced_hash = null, synced_payload = null, echo_hash = null, vapi_updated_at = null, verified_at = null, verify_due_at = null,
           attempts = 0, next_attempt_at = now(), last_error_code = null, reconcile_reads = 0, updated_at = now()
     where id = r.id returning * into r;
  end if;
  return jsonb_build_object('ok', r.lifecycle in ('wanted', 'active'), 'row_id', r.id, 'lifecycle', r.lifecycle);
end $function$;
revoke all on function public.zella_assistant_mark_wanted(uuid) from public, anon, authenticated;
grant execute on function public.zella_assistant_mark_wanted(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_mark_dirty(p_business_id uuid, p_reason text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants; v_at timestamptz := now() + case when p_reason = 'publish' then interval '10 seconds' else interval '60 seconds' end;
begin
  select * into r from public.business_assistants a where a.business_id = p_business_id for update;
  if not found or r.lifecycle = 'deleted' then
    return coalesce((public.zella_assistant_mark_wanted(p_business_id) ->> 'ok')::boolean, false);
  end if;
  if r.lifecycle not in ('wanted', 'active') then return false; end if;
  if r.sync in ('in_sync', 'dry_run') then
    update public.business_assistants set sync = 'pending', next_attempt_at = v_at, updated_at = now() where id = r.id;
    return true;
  elsif r.sync = 'pending' then
    -- debounce: ten quick saves send one update; a row already due sooner keeps its time
    update public.business_assistants set next_attempt_at = least(next_attempt_at, v_at), updated_at = now() where id = r.id;
    return true;
  end if;
  -- claimed or sending: the result compares the hash it sent with the current one; failed keeps its back-off;
  -- unknown reconciles first; drifted is repaired anyway; a dead letter waits for a person
  return false;
end $function$;
revoke all on function public.zella_assistant_mark_dirty(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_assistant_mark_dirty(uuid, text) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_queue_deletion(p_row uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants;
begin
  select * into r from public.business_assistants a where a.id = p_row for update;
  if not found or r.vapi_assistant_id is null or r.lifecycle in ('deletion_queued', 'deleted') then return; end if;
  -- the existing queue, its legal-hold gate and vapi_deletion_live (§3.5); the business's own id only
  insert into public.provider_deletions (provider, object_kind, external_id, business_id, reason)
  values ('vapi', 'assistant', r.vapi_assistant_id, r.business_id, 'business_deletion')
  on conflict (provider, object_kind, external_id) do nothing;
  update public.business_assistants set lifecycle = 'deletion_queued', sync = case when sync in ('claimed', 'sending') then 'unknown' else sync end,
         claim_token = null, claimed_at = null, updated_at = now() where id = r.id returning * into r;
  perform public.zella_assistant_event(r, 'deletion_queued', null, '{}'::jsonb, null);
end $function$;
revoke all on function public.zella_assistant_queue_deletion(uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_retire(p_business_id uuid, p_queue boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants;
begin
  select * into r from public.business_assistants a where a.business_id = p_business_id for update;
  if not found or r.lifecycle in ('deletion_queued', 'deleted') then return; end if;
  if r.lifecycle <> 'retired' then
    -- a claim not yet sent is released; one in flight keeps its token, so its answer is still recorded (and its id queued)
    update public.business_assistants set lifecycle = 'retired',
           sync = case when sync = 'claimed' then 'pending' else sync end,
           claim_token = case when sync = 'claimed' then null else claim_token end,
           claimed_at = case when sync = 'claimed' then null else claimed_at end, updated_at = now()
     where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'retired', null, '{}'::jsonb, null);
  end if;
  if p_queue and r.sync <> 'sending' then perform public.zella_assistant_queue_deletion(r.id); end if;
end $function$;
revoke all on function public.zella_assistant_retire(uuid, boolean) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_on_publish()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.status = 'published' and (tg_op = 'INSERT' or old.status is distinct from 'published') then
    perform public.zella_assistant_mark_dirty(new.business_id, 'publish');
  end if;
  return null;
end $function$;
revoke all on function public.zella_assistant_on_publish() from public, anon, authenticated, service_role;
drop trigger if exists zella_assistant_on_publish_trg on public.agent_config_versions;
create trigger zella_assistant_on_publish_trg after insert or update of status on public.agent_config_versions
  for each row execute function public.zella_assistant_on_publish();

CREATE OR REPLACE FUNCTION public.zella_assistant_on_knowledge()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- the prompt lists the business's knowledge topic titles (§5.5): ready items in, edited or out
  if (tg_op <> 'INSERT' and old.status = 'ready') or (tg_op <> 'DELETE' and new.status = 'ready') then
    perform public.zella_assistant_mark_dirty(coalesce(new.business_id, old.business_id), 'knowledge');
    if tg_op = 'UPDATE' and new.business_id is distinct from old.business_id then
      perform public.zella_assistant_mark_dirty(old.business_id, 'knowledge');
    end if;
  end if;
  return null;
end $function$;
revoke all on function public.zella_assistant_on_knowledge() from public, anon, authenticated, service_role;
drop trigger if exists zella_assistant_on_knowledge_trg on public.knowledge_items;
create trigger zella_assistant_on_knowledge_trg after insert or update or delete on public.knowledge_items
  for each row execute function public.zella_assistant_on_knowledge();

CREATE OR REPLACE FUNCTION public.zella_assistant_on_business()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not exists (select 1 from public.business_assistants a where a.business_id = new.id) then return null; end if;
  if new.cancelled_at is not null and old.cancelled_at is null then
    -- closed: retired at once and its Vapi id queued for deletion (Q4, §3.5)
    perform public.zella_assistant_retire(new.id, true);
  elsif public.zella_assistant_stopped(new.id) is null
        and (old.suspended_at is not null or not coalesce(old.is_active, false) or old.cancelled_at is not null) then
    -- resumed: syncs deferred while it was stopped run at once
    update public.business_assistants set next_attempt_at = now(), last_error_code = null, updated_at = now()
     where business_id = new.id and last_error_code = 'business_stopped' and sync in ('pending', 'failed', 'drifted', 'unknown');
  end if;
  return null;
end $function$;
revoke all on function public.zella_assistant_on_business() from public, anon, authenticated, service_role;
drop trigger if exists zella_assistant_on_business_trg on public.businesses;
create trigger zella_assistant_on_business_trg after update of cancelled_at, suspended_at, is_active on public.businesses
  for each row execute function public.zella_assistant_on_business();

CREATE OR REPLACE FUNCTION public.zella_assistant_on_business_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants;
begin
  select * into r from public.business_assistants a where a.business_id = old.id;
  if not found then return old; end if;
  -- the order is retire, queue, purge (§3.5): never purge a business whose assistant still answers
  if r.lifecycle in ('active', 'wanted') and r.vapi_assistant_id is not null or r.lifecycle = 'active' then
    raise exception 'ASSISTANT_ACTIVE: retire the business''s saved receptionist before the business is purged';
  end if;
  if r.lifecycle = 'retired' and r.vapi_assistant_id is not null then
    perform public.zella_assistant_queue_deletion(r.id);   -- provider_deletions.business_id becomes null with the business
  end if;
  return old;
end $function$;
revoke all on function public.zella_assistant_on_business_delete() from public, anon, authenticated, service_role;
drop trigger if exists zella_assistant_on_business_delete_trg on public.businesses;
create trigger zella_assistant_on_business_delete_trg before delete on public.businesses
  for each row execute function public.zella_assistant_on_business_delete();

CREATE OR REPLACE FUNCTION public.zella_assistant_on_deletion_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants; v_open boolean := new.froze_business and new.status in ('requested', 'confirmed', 'blocked');
        v_was boolean := tg_op = 'UPDATE' and old.froze_business and old.status in ('requested', 'confirmed', 'blocked');
begin
  select * into r from public.business_assistants a where a.business_id = new.business_id for update;
  if not found then return null; end if;
  if v_open and not v_was then
    -- frozen for deletion: retired, nothing deleted, so "Keep my account" works (§3.5)
    perform public.zella_assistant_retire(new.business_id, false);
  elsif v_was and not v_open and new.status = 'cancelled' and r.lifecycle = 'retired'
        and public.zella_assistant_stopped(new.business_id) is null then
    -- "Keep my account": active again (or wanted when it never had an id), and marked dirty
    update public.business_assistants set lifecycle = case when vapi_assistant_id is null then 'wanted' else 'active' end,
           sync = case when sync in ('claimed', 'sending', 'unknown') then sync else 'pending' end, next_attempt_at = now(), updated_at = now()
     where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'reactivated', null, '{}'::jsonb, null);
  end if;
  return null;
end $function$;
revoke all on function public.zella_assistant_on_deletion_request() from public, anon, authenticated, service_role;
drop trigger if exists zella_assistant_on_deletion_request_trg on public.business_deletion_requests;
create trigger zella_assistant_on_deletion_request_trg after insert or update of status, froze_business on public.business_deletion_requests
  for each row execute function public.zella_assistant_on_deletion_request();

CREATE OR REPLACE FUNCTION public.zella_assistant_on_provider_deletion()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants;
begin
  if new.object_kind <> 'assistant' or new.status is not distinct from old.status then return null; end if;
  select * into r from public.business_assistants a where a.vapi_assistant_id = new.external_id and a.lifecycle = 'deletion_queued' for update;
  if not found then return null; end if;
  if new.status in ('done', 'not_found') then
    update public.business_assistants set lifecycle = 'deleted', updated_at = now() where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'deleted', null, jsonb_build_object('status', new.status), null);
  elsif new.status = 'cancelled' then
    -- a legal hold cancelled it: the assistant stays at Vapi, unreachable; re-queuing is a person's decision (D-111, D-118)
    update public.business_assistants set lifecycle = 'retired', updated_at = now() where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'retired', null, jsonb_build_object('deletion', 'cancelled'), null);
  end if;
  return null;
end $function$;
revoke all on function public.zella_assistant_on_provider_deletion() from public, anon, authenticated, service_role;
drop trigger if exists zella_assistant_on_provider_deletion_trg on public.provider_deletions;
create trigger zella_assistant_on_provider_deletion_trg after update of status on public.provider_deletions
  for each row execute function public.zella_assistant_on_provider_deletion();

CREATE OR REPLACE FUNCTION public.zella_assistant_sync_claim(p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_live boolean := public.zella_dedicated_receptionist_live();
  v_rate int; v_budget int; r public.business_assistants; d jsonb; v_stop text; v_op text; v_out jsonb := '[]'::jsonb; v_payload jsonb;
  v_ids uuid[] := '{}';
begin
  -- 1. housekeeping: an answer lost in flight is never retried blind; a claim never dispatched is released
  for r in select * from public.business_assistants a where a.sync = 'sending' and a.sent_at < now() - interval '10 minutes' for update skip locked loop
    update public.business_assistants set sync = 'unknown', claim_token = null, claimed_at = null, reconcile_reads = 0,
           next_attempt_at = now(), last_error_code = 'stale_sending', updated_at = now() where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'lost', null, jsonb_build_object('code', 'stale_sending'), null);
  end loop;
  update public.business_assistants set sync = case when in_flight_operation = 'reconcile' then 'unknown' when in_flight_operation = 'verify' then 'in_sync' else 'pending' end,
         claim_token = null, claimed_at = null, updated_at = now()
   where sync = 'claimed' and claimed_at < now() - interval '10 minutes';
  -- 2. a key problem holds the whole queue for 15 minutes (§3.6)
  if exists (select 1 from public.business_assistant_events e where e.kind = 'refused' and e.http_status in (401, 403)
               and e.created_at > now() - interval '15 minutes') then
    return v_out;
  end if;
  -- 3. the platform rate, halved for 10 minutes after a 429; claims in hand and sends in the last minute count
  v_rate := greatest(coalesce((select (s.value #>> '{}')::int from public.platform_settings s where s.key = 'assistant_sync_per_minute'), 30), 1);
  if exists (select 1 from public.business_assistant_events e where e.kind = 'refused' and e.http_status = 429 and e.created_at > now() - interval '10 minutes') then
    v_rate := greatest(v_rate / 2, 1);
  end if;
  v_budget := least(greatest(coalesce(p_limit, 0), 0), 20,
                    v_rate - (select count(*) from public.business_assistants a where a.sync in ('claimed', 'sending') or a.sent_at > now() - interval '1 minute'));
  if v_budget <= 0 then return v_out; end if;
  for r in select * from public.business_assistants a
            where a.lifecycle in ('wanted', 'active') and a.next_attempt_at <= now()
              and (a.sync in ('pending', 'failed', 'unknown', 'drifted') or (a.sync = 'dry_run' and v_live)
                   or (a.sync = 'in_sync' and a.lifecycle = 'active' and a.verify_due_at <= now()))
            order by a.next_attempt_at, a.id limit v_budget * 2
            for update skip locked loop
    exit when cardinality(v_ids) >= v_budget;
    v_stop := public.zella_assistant_stopped(r.business_id);
    if v_stop is null and not public.zella_assistant_in_scope(r.business_id) then v_stop := 'out_of_scope'; end if;
    if v_stop is not null then
      -- deferred, dirty marks kept (§3.4); the log says so once per stop
      if r.last_error_code is distinct from 'business_stopped' then
        perform public.zella_assistant_event(r, 'deferred', null, jsonb_build_object('reason', v_stop), null);
      end if;
      update public.business_assistants set next_attempt_at = now() + interval '15 minutes', last_error_code = 'business_stopped', updated_at = now() where id = r.id;
      continue;
    end if;
    if r.sync = 'unknown' then
      -- reconcile before anything else: a create by its create key, an update by reading the assistant
      v_op := 'reconcile';
    elsif r.sync = 'in_sync' then
      v_op := 'verify';
    else
      d := public.zella_assistant_desired(r.business_id);
      if not (d ->> 'ready')::boolean then
        update public.business_assistants set next_attempt_at = now() + interval '15 minutes', last_error_code = 'not_ready', updated_at = now() where id = r.id;
        continue;
      end if;
      if d ->> 'hash' is distinct from r.desired_hash then
        update public.business_assistants set desired_hash = d ->> 'hash', desired_generation = desired_generation + 1,
               desired_version_id = (d ->> 'version_id')::uuid, updated_at = now() where id = r.id returning * into r;
      end if;
      if r.vapi_assistant_id is null then
        v_op := 'create';
      elsif r.desired_hash = r.synced_hash and r.sync <> 'drifted' and r.verified_at is not null then
        -- nothing to send: Vapi already holds exactly this (§3.3)
        update public.business_assistants set sync = 'in_sync', attempts = 0, last_error_code = null, synced_generation = desired_generation,
               updated_at = now() where id = r.id returning * into r;
        perform public.zella_assistant_event(r, 'skipped_same', null, '{}'::jsonb, null);
        continue;
      else
        v_op := 'update';
      end if;
      v_payload := (d -> 'assistant') || jsonb_build_object('metadata', coalesce(d #> '{assistant,metadata}', '{}'::jsonb)
                     || jsonb_build_object('zella_business_id', r.business_id, 'zella_row_id', r.id, 'zella_create_key', r.create_key));
    end if;
    update public.business_assistants set sync = 'claimed', claim_token = gen_random_uuid(), claimed_at = now(),
           in_flight_operation = v_op,
           in_flight_generation = case when v_op in ('create', 'update') then desired_generation when v_op = 'verify' then synced_generation else in_flight_generation end,
           in_flight_hash = case when v_op in ('create', 'update') then desired_hash when v_op = 'verify' then synced_hash else in_flight_hash end,
           in_flight_version_id = case when v_op in ('create', 'update') then desired_version_id when v_op = 'verify' then synced_version_id else in_flight_version_id end,
           in_flight_payload = case when v_op in ('create', 'update') then v_payload when v_op = 'verify' then null else in_flight_payload end,
           updated_at = now()
     where id = r.id returning * into r;
    v_ids := v_ids || r.id;
    v_out := v_out || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
      'row_id', r.id, 'business_id', r.business_id, 'operation', v_op, 'generation', r.in_flight_generation,
      'claim_token', r.claim_token, 'vapi_assistant_id', r.vapi_assistant_id, 'create_key', r.create_key,
      'payload', case when v_op in ('create', 'update', 'reconcile') then r.in_flight_payload end,
      'reconcile', case when v_op = 'reconcile' then case when r.vapi_assistant_id is null then 'create' else 'update' end end,
      'created_after', case when v_op = 'reconcile' and r.vapi_assistant_id is null then coalesce(r.sent_at, r.updated_at) - interval '1 minute' end,
      'echo_hash', case when v_op = 'verify' then r.echo_hash end, 'vapi_updated_at', case when v_op = 'verify' then r.vapi_updated_at end)));
  end loop;
  return v_out;
end $function$;
revoke all on function public.zella_assistant_sync_claim(integer) from public, anon, authenticated;
grant execute on function public.zella_assistant_sync_claim(integer) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_sync_dispatch(p_row uuid, p_claim uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants; v_stop text; v_back text; v_why text;
begin
  select * into r from public.business_assistants a where a.id = p_row for update;
  if not found or p_claim is null or r.claim_token is distinct from p_claim or r.sync <> 'claimed' then
    return jsonb_build_object('decision', 'not_claimed');
  end if;
  v_back := case r.in_flight_operation when 'reconcile' then 'unknown' when 'verify' then 'in_sync' else 'pending' end;
  v_stop := public.zella_assistant_stopped(r.business_id);
  v_why := case when r.lifecycle not in ('wanted', 'active') then 'retired'
                when v_stop is not null then 'stopped'
                when not public.zella_assistant_in_scope(r.business_id) then 'out_of_scope'
                -- the settings moved on since the claim: send the newer version instead (§3.6)
                when r.in_flight_operation in ('create', 'update') and (public.zella_assistant_desired(r.business_id) ->> 'hash') is distinct from r.in_flight_hash then 'stale'
           end;
  if v_why is not null then
    update public.business_assistants set sync = v_back, claim_token = null, claimed_at = null,
           next_attempt_at = case when v_why = 'stale' then now() else now() + interval '15 minutes' end,
           last_error_code = case when v_why in ('stopped', 'out_of_scope') then 'business_stopped' else last_error_code end, updated_at = now()
     where id = r.id;
    return jsonb_build_object('decision', v_why);
  end if;
  if not public.zella_dedicated_receptionist_live() then
    -- off = dry run (§7.2): prepared and recorded, nothing sent
    if r.in_flight_operation in ('create', 'update') then
      update public.business_assistants set sync = 'dry_run', claim_token = null, claimed_at = null, attempts = 0, last_error_code = null,
             next_attempt_at = now() + interval '1 day', updated_at = now() where id = r.id returning * into r;
      perform public.zella_assistant_event(r, 'dry_run', null, jsonb_build_object('operation', r.in_flight_operation), null);
    else
      update public.business_assistants set sync = v_back, claim_token = null, claimed_at = null, next_attempt_at = now() + interval '1 hour',
             verify_due_at = case when v_back = 'in_sync' then now() + interval '1 day' else verify_due_at end, updated_at = now() where id = r.id;
    end if;
    return jsonb_build_object('decision', 'dry_run');
  end if;
  update public.business_assistants set sync = 'sending', sent_at = now(), updated_at = now() where id = r.id;
  return jsonb_build_object('decision', 'go');
end $function$;
revoke all on function public.zella_assistant_sync_dispatch(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_assistant_sync_dispatch(uuid, uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_sync_result(p_row uuid, p_claim uuid, p_outcome text, p_vapi_id text DEFAULT NULL::text,
   p_vapi_updated_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_echo_hash text DEFAULT NULL::text,
   p_http_status integer DEFAULT NULL::integer, p_retry_after_s integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants; v_op text; v_create boolean; v_attempts int; v_code text; v_kind text; v_cur text; v_drift jsonb;
        v_s int := p_http_status;
begin
  if p_outcome is null or p_outcome not in ('ok', 'http_error', 'network', 'found', 'absent') then raise exception 'BAD_INPUT' using detail = 'outcome'; end if;
  select * into r from public.business_assistants a where a.id = p_row for update;
  -- for that claim only: a second answer, a stale claim or another business's token changes nothing
  if not found or p_claim is null or r.claim_token is distinct from p_claim then return jsonb_build_object('recorded', false, 'reason', 'not_current_claim'); end if;
  if p_outcome <> 'network' and r.sync <> 'sending' then return jsonb_build_object('recorded', false, 'reason', 'not_sent'); end if;
  v_op := r.in_flight_operation;
  v_create := r.vapi_assistant_id is null;   -- a create, or the reconcile of one
  if (p_outcome in ('found', 'absent')) <> (v_op = 'reconcile') and p_outcome not in ('network', 'http_error') then
    raise exception 'BAD_INPUT' using detail = 'outcome_for_operation';
  end if;

  if p_outcome = 'network' and r.sync = 'claimed' then
    -- before go: nothing reached Vapi, no attempt used
    update public.business_assistants set sync = case v_op when 'reconcile' then 'unknown' when 'verify' then 'in_sync' else 'pending' end,
           claim_token = null, claimed_at = null, updated_at = now() where id = r.id returning * into r;
    return jsonb_build_object('recorded', true, 'sync', r.sync);
  end if;

  if p_outcome = 'network' or (p_outcome = 'http_error' and v_s >= 500) then
    v_code := case when p_outcome = 'network' then 'network' else 'vapi_' || v_s end;
    if v_op = 'verify' then
      update public.business_assistants set sync = 'in_sync', claim_token = null, claimed_at = null, verify_due_at = now() + interval '15 minutes',
             last_error_code = v_code, updated_at = now() where id = r.id returning * into r;
      return jsonb_build_object('recorded', true, 'sync', r.sync);
    end if;
    -- after go the request may have reached Vapi: unknown, reconciled before any retry (§3.6). A provider error counts.
    v_attempts := r.attempts + case when p_outcome = 'http_error' or v_op = 'reconcile' then 1 else 0 end;
    update public.business_assistants set sync = 'unknown', claim_token = null, claimed_at = null, attempts = v_attempts,
           reconcile_reads = case when v_op = 'reconcile' then reconcile_reads else 0 end,
           next_attempt_at = now() + case when v_attempts = 0 then interval '1 minute' else public.zella_assistant_backoff(v_attempts) end,
           last_error_code = v_code, updated_at = now() where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'lost', p_http_status, jsonb_build_object('code', v_code, 'operation', v_op), null);
  elsif p_outcome = 'http_error' then
    if v_s is null or v_s < 400 or v_s > 499 then raise exception 'BAD_INPUT' using detail = 'http_status'; end if;
    v_code := 'vapi_' || v_s;
    if v_s = 429 then
      -- no attempt used; Retry-After honoured (else 60 s); the claim halves the platform rate for 10 minutes
      update public.business_assistants set sync = case v_op when 'reconcile' then 'unknown' when 'verify' then 'in_sync' else 'pending' end,
             claim_token = null, claimed_at = null, last_error_code = v_code,
             next_attempt_at = now() + make_interval(secs => least(greatest(coalesce(p_retry_after_s, 60), 1), 3600)),
             verify_due_at = case when v_op = 'verify' then now() + make_interval(secs => least(greatest(coalesce(p_retry_after_s, 60), 1), 3600)) else verify_due_at end,
             updated_at = now() where id = r.id returning * into r;
      perform public.zella_assistant_event(r, 'refused', v_s, jsonb_build_object('code', v_code), null);
      return jsonb_build_object('recorded', true, 'sync', r.sync);
    elsif v_s = 404 and not v_create then
      -- deleted at Vapi: wanted again and recreated through §3.2; the old id's tail stays in the log
      perform public.zella_assistant_event(r, 'refused', v_s, jsonb_build_object('code', 'assistant_missing', 'previous_id_tail', right(r.vapi_assistant_id, 6)), null);
      update public.business_assistants set lifecycle = 'wanted', sync = 'pending', vapi_assistant_id = null, create_key = gen_random_uuid(),
             claim_token = null, claimed_at = null, in_flight_operation = null, in_flight_payload = null, in_flight_hash = null, in_flight_generation = null,
             synced_hash = null, synced_payload = null, echo_hash = null, vapi_updated_at = null, verified_at = null, verify_due_at = null,
             attempts = 0, reconcile_reads = 0, next_attempt_at = now(), last_error_code = 'assistant_missing', updated_at = now()
       where id = r.id returning * into r;
      perform public.zella_platform_alert('assistant_missing', 'A saved receptionist was deleted at Vapi',
        'A business''s saved receptionist is missing at Vapi. It is being created again; calls get the receptionist built per call meanwhile.',
        'warning', r.business_id, '', '{}'::jsonb);
      return jsonb_build_object('recorded', true, 'sync', r.sync);
    end if;
    v_attempts := r.attempts + 1;
    update public.business_assistants set sync = case v_op when 'reconcile' then 'unknown' else 'failed' end,
           claim_token = null, claimed_at = null, attempts = v_attempts, last_error_code = v_code,
           next_attempt_at = now() + public.zella_assistant_backoff(v_attempts), updated_at = now() where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'refused', v_s, jsonb_build_object('code', v_code, 'operation', v_op), null);
    if v_s in (401, 403) then
      perform public.zella_platform_alert('vapi_key_problem', 'Vapi refused the Zella Voice key',
        'Vapi refused the assistant sync''s key. Saved receptionists wait; calls get the receptionist built per call.', 'urgent', null, '', '{}'::jsonb);
    else
      -- a payload problem is ours to fix (never the provider's body, SEC-14)
      perform public.zella_platform_alert('assistant_sync_refused', 'Vapi refused a saved receptionist',
        'Vapi refused a business''s receptionist settings (' || v_code || '). Calls get the receptionist built per call meanwhile.', 'urgent', r.business_id, '', '{}'::jsonb);
    end if;
  elsif p_outcome = 'absent' then
    if v_create then
      -- nothing found by the create key: only after two reads 5 minutes apart is it safe to create again
      update public.business_assistants set reconcile_reads = reconcile_reads + 1, claim_token = null, claimed_at = null,
             sync = case when reconcile_reads + 1 >= 2 then 'pending' else 'unknown' end,
             in_flight_operation = case when reconcile_reads + 1 >= 2 then null else in_flight_operation end,
             next_attempt_at = case when reconcile_reads + 1 >= 2 then now() else now() + interval '5 minutes' end, updated_at = now()
       where id = r.id returning * into r;
      perform public.zella_assistant_event(r, 'reconciled', null, jsonb_build_object('found', false, 'reads', r.reconcile_reads), null);
      if r.sync = 'pending' then update public.business_assistants set reconcile_reads = 0 where id = r.id; end if;
    else
      -- Vapi holds something else: the PATCH is idempotent, so sending again is safe
      update public.business_assistants set sync = 'pending', claim_token = null, claimed_at = null, in_flight_operation = null,
             next_attempt_at = now(), updated_at = now() where id = r.id returning * into r;
      perform public.zella_assistant_event(r, 'reconciled', null, jsonb_build_object('found', false), null);
    end if;
    return jsonb_build_object('recorded', true, 'sync', r.sync);
  elsif v_op = 'verify' then
    -- drift: someone edited it at Vapi (§3.7)
    if p_echo_hash is null then raise exception 'BAD_INPUT' using detail = 'echo_hash'; end if;
    if p_echo_hash is distinct from r.echo_hash or (p_vapi_updated_at is not null and p_vapi_updated_at > r.vapi_updated_at) then
      v_drift := jsonb_build_object('echo_differs', p_echo_hash is distinct from r.echo_hash, 'updated_later', coalesce(p_vapi_updated_at > r.vapi_updated_at, false));
      update public.business_assistants set sync = 'drifted', claim_token = null, claimed_at = null, last_error_code = 'drifted',
             next_attempt_at = now(), updated_at = now() where id = r.id returning * into r;
      perform public.zella_assistant_event(r, 'drift_found', null, v_drift, null);
      perform public.zella_platform_alert('assistant_drift', 'A saved receptionist was changed at Vapi',
        'A business''s saved receptionist was edited outside Zella Voice. It is being put back; calls get the receptionist built per call meanwhile.',
        'warning', r.business_id, to_char(now(), 'YYYY-MM-DD'), '{}'::jsonb);
    else
      update public.business_assistants set sync = 'in_sync', claim_token = null, claimed_at = null, verified_at = now(),
             verify_due_at = now() + interval '1 day', last_error_code = null, updated_at = now() where id = r.id returning * into r;
      perform public.zella_assistant_event(r, 'verified', null, '{}'::jsonb, null);
    end if;
    return jsonb_build_object('recorded', true, 'sync', r.sync);
  else
    -- ok (create or update) or found (reconcile): Vapi holds the payload sent for this claim's generation
    if v_create and (p_vapi_id is null or p_vapi_id !~ '^[A-Za-z0-9_-]{1,200}$') then raise exception 'BAD_INPUT' using detail = 'vapi_id'; end if;
    if p_outcome = 'ok' and p_echo_hash is null then raise exception 'BAD_INPUT' using detail = 'echo_hash'; end if;
    if v_create and exists (select 1 from public.business_assistants a where a.vapi_assistant_id = p_vapi_id and a.id <> r.id) then
      update public.business_assistants set sync = 'failed', claim_token = null, claimed_at = null, attempts = attempts + 1,
             last_error_code = 'vapi_id_conflict', next_attempt_at = now() + public.zella_assistant_backoff(attempts + 1), updated_at = now()
       where id = r.id returning * into r;
      perform public.zella_assistant_event(r, 'refused', null, jsonb_build_object('code', 'vapi_id_conflict'), null);
      perform public.zella_platform_alert('assistant_sync_refused', 'A saved receptionist id belongs to another business',
        'Vapi answered with an assistant id another business already has. Nothing was changed for either business.', 'urgent', r.business_id, '', '{}'::jsonb);
      return jsonb_build_object('recorded', true, 'sync', r.sync);
    end if;
    v_kind := case when p_outcome = 'found' then 'reconciled' when v_create then 'created' when r.last_error_code = 'drifted' then 'drift_repaired' else 'updated' end;
    if r.lifecycle not in ('wanted', 'active') then
      -- retired while in flight: keep the id so it can be deleted; queue it when the business is closed
      update public.business_assistants set vapi_assistant_id = coalesce(vapi_assistant_id, p_vapi_id), sync = 'pending', claim_token = null,
             claimed_at = null, in_flight_operation = null, in_flight_payload = null, updated_at = now() where id = r.id returning * into r;
      perform public.zella_assistant_event(r, v_kind, null, jsonb_build_object('retired', true), null);
      if public.zella_assistant_stopped(r.business_id) = 'cancelled' then perform public.zella_assistant_queue_deletion(r.id); end if;
      return jsonb_build_object('recorded', true, 'sync', r.sync, 'lifecycle', r.lifecycle);
    end if;
    if r.in_flight_generation < r.synced_generation then
      -- an older generation never overwrites a newer one (the same generation is a repair of what Vapi should hold)
      update public.business_assistants set sync = 'pending', claim_token = null, claimed_at = null, next_attempt_at = now(), updated_at = now()
       where id = r.id returning * into r;
      return jsonb_build_object('recorded', false, 'reason', 'older_generation', 'sync', r.sync);
    end if;
    v_cur := public.zella_assistant_desired(r.business_id) ->> 'hash';
    update public.business_assistants set lifecycle = 'active', vapi_assistant_id = coalesce(vapi_assistant_id, p_vapi_id),
           synced_hash = in_flight_hash, synced_generation = in_flight_generation, synced_version_id = in_flight_version_id,
           synced_payload = in_flight_payload, synced_at = now(),
           echo_hash = coalesce(p_echo_hash, echo_hash), vapi_updated_at = coalesce(p_vapi_updated_at, vapi_updated_at),
           verified_at = now(), verify_due_at = now() + interval '15 minutes',
           -- the settings moved on while it was in flight: back to pending, never in sync with an older version
           sync = case when v_cur is distinct from in_flight_hash or desired_generation > in_flight_generation then 'pending' else 'in_sync' end,
           next_attempt_at = case when v_cur is distinct from in_flight_hash or desired_generation > in_flight_generation then now() + interval '10 seconds' else next_attempt_at end,
           claim_token = null, claimed_at = null, attempts = 0, reconcile_reads = 0, last_error_code = null,
           in_flight_operation = null, in_flight_payload = null, updated_at = now()
     where id = r.id returning * into r;
    perform public.zella_assistant_event(r, v_kind, null, case when p_outcome = 'found' then jsonb_build_object('found', true, 'adopted', v_create) else '{}'::jsonb end, null);
    update public.business_assistants set in_flight_hash = null, in_flight_generation = null, in_flight_version_id = null where id = r.id returning * into r;
    if v_kind in ('updated', 'drift_repaired', 'reconciled') then
      perform public.zella_resolve_platform_alerts('assistant_sync_refused', r.business_id, null, 'Synced');
    end if;
    return jsonb_build_object('recorded', true, 'sync', r.sync, 'lifecycle', r.lifecycle);
  end if;
  -- dead letter after 10 attempts: one alert; only a person puts it back (AUT-5)
  if r.attempts >= 10 and r.sync in ('failed', 'unknown') then
    update public.business_assistants set sync = 'dead_letter', updated_at = now() where id = r.id returning * into r;
    perform public.zella_assistant_event(r, 'dead_letter', null, jsonb_build_object('code', r.last_error_code), null);
    perform public.zella_platform_alert('assistant_sync_dead_letter', 'A saved receptionist stopped syncing',
      'A business''s saved receptionist failed 10 times and waits for a person (Put back in the queue). Calls get the receptionist built per call meanwhile.',
      'urgent', r.business_id, '', '{}'::jsonb);
  end if;
  return jsonb_build_object('recorded', true, 'sync', r.sync);
end $function$;
revoke all on function public.zella_assistant_sync_result(uuid, uuid, text, text, timestamp with time zone, text, integer, integer) from public, anon, authenticated;
grant execute on function public.zella_assistant_sync_result(uuid, uuid, text, text, timestamp with time zone, text, integer, integer) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_sync_sweep(p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_lim int := least(greatest(coalesce(p_limit, 100), 1), 500); v_wanted int := 0; v_dirty int := 0; v_verify int := 0; b uuid; r public.business_assistants;
begin
  -- 1. in-scope businesses without a row (catches a go-live or a scope change)
  for b in select x.id from public.businesses x
            where public.zella_assistant_in_scope(x.id) and not exists (select 1 from public.business_assistants a where a.business_id = x.id)
            order by x.id limit v_lim loop
    if (public.zella_assistant_mark_wanted(b) ->> 'ok')::boolean then v_wanted := v_wanted + 1; end if;
  end loop;
  -- 2. settings changed by any path that didn't mark the row (§3.3 (5)), oldest checked first
  for r in select * from public.business_assistants a where a.lifecycle = 'active' and a.sync = 'in_sync'
            order by a.verified_at nulls first, a.id limit v_lim loop
    if (public.zella_assistant_desired(r.business_id) ->> 'hash') is distinct from r.synced_hash then
      if public.zella_assistant_mark_dirty(r.business_id, 'sweep') then v_dirty := v_dirty + 1; end if;
    end if;
  end loop;
  -- 3. a daily verify of every active assistant (§3.7)
  with u as (update public.business_assistants set verify_due_at = now(), updated_at = now()
              where id in (select a.id from public.business_assistants a where a.lifecycle = 'active' and a.sync = 'in_sync'
                             and coalesce(a.verified_at, '-infinity') < now() - interval '1 day' and coalesce(a.verify_due_at, 'infinity') > now()
                           order by a.verified_at nulls first limit v_lim) returning 1)
  select count(*) into v_verify from u;
  return jsonb_build_object('wanted', v_wanted, 'dirty', v_dirty, 'verify_due', v_verify);
end $function$;
revoke all on function public.zella_assistant_sync_sweep(integer) from public, anon, authenticated;
grant execute on function public.zella_assistant_sync_sweep(integer) to service_role;

CREATE OR REPLACE FUNCTION public.zella_admin_business_assistant_requeue(p_business_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid(); r public.business_assistants; v_reason text; v_how text; v_before text;
begin
  if v_uid is null or not public.zella_admin_can('ai.configure') then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if not exists (select 1 from public.businesses b where b.id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  select * into r from public.business_assistants a where a.business_id = p_business_id for update;
  if not found or r.lifecycle = 'deleted' then
    v_how := 'wanted';
    if not coalesce((public.zella_assistant_mark_wanted(p_business_id) ->> 'ok')::boolean, false) then raise exception 'NOT_ELIGIBLE'; end if;
    select * into r from public.business_assistants a where a.business_id = p_business_id;
  elsif r.lifecycle not in ('wanted', 'active') then
    raise exception 'NOT_ELIGIBLE' using detail = r.lifecycle;
  elsif r.sync in ('claimed', 'sending', 'unknown') then
    raise exception 'IN_FLIGHT' using hint = 'A request is in flight or being reconciled; try again in a few minutes.';
  else
    v_before := r.sync;
    v_how := case when r.sync = 'dead_letter' then 'dead_letter' else 'sync_now' end;
    -- "Sync now" also re-checks Vapi's copy (the next claim updates or, when nothing changed, verifies)
    update public.business_assistants set sync = case when sync = 'in_sync' then 'in_sync' else 'pending' end,
           verify_due_at = case when sync = 'in_sync' then now() else verify_due_at end,
           attempts = 0, next_attempt_at = now(), updated_at = now() where id = r.id returning * into r;
  end if;
  perform public.zella_assistant_event(r, 'requeued', null, jsonb_build_object('how', v_how), v_uid);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_uid, 'receptionist.requeued', 'business', p_business_id, jsonb_build_object('sync', v_before),
          jsonb_build_object('how', v_how, 'reason', v_reason));
  return jsonb_build_object('business_id', p_business_id, 'how', v_how, 'sync', r.sync);
end $function$;
revoke all on function public.zella_admin_business_assistant_requeue(uuid, text) from public, anon;
grant execute on function public.zella_admin_business_assistant_requeue(uuid, text) to authenticated;

commit;
