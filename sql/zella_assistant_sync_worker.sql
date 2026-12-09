-- Zella Voice: a dedicated receptionist for every business, step 3 part 2: what the assistant-sync and
-- provider-deletions workers need from the database (owner decision D-276, 9 Dec 2026; spec
-- docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md §3.5, §3.6, §3.7; ARC-4, TEN-13, SEC-14).
-- Needs sql/zella_assistant_sync_queue.sql. Nothing here talks to Vapi.
--   zella_assistant_sync_claim (part 2's 8fe09ee4, exact text replacement, archived): a verify envelope also carries the
--       payload Vapi was sent (synced_payload), so the worker projects Vapi's answer onto exactly those key paths for
--       the echo hash (§3.7). Nothing else changes.
--   zella_assistant_queue_orphans(items)    server only: the daily orphan sweep's findings (§3.6). Each item names a
--       Vapi assistant with Zella Voice metadata { vapi_id, business_id, row_id, create_key, created_at }. One that no
--       live row holds is queued in provider_deletions (object_kind 'assistant', reason 'orphan') with one alert per run.
--       Kept, never queued: an id any row holds (unless that row is deleted); a create still in flight or being
--       reconciled (its row, with that create key, has no Vapi id yet); one made in the last hour; one already queued.
--       While dedicated_receptionist_live is off nothing is queued (switch_off). At most 500 items a call.
--   zella_provider_deletion_assistant_check(id, claim, metadata business)   server only: right before a
--       DELETE /assistant/{id}, after the worker read the assistant (§3.5). 'ok' only when the row is an assistant
--       deletion this claim holds, no wanted or active row uses that id, and the assistant's metadata.zella_business_id
--       is the row's business (or, for a row whose business was purged, names a business that no longer exists).
--       Anything else is 'not_ours' (one urgent alert per row: nothing is deleted) or 'not_sending'.
-- Read committed only, under the zella_schema_change lock; 3 second lock wait. Version guard: the new functions absent
-- or exactly this file's; zella_assistant_sync_claim part 2's or this file's, otherwise VERSION_MISMATCH. Safe to run
-- twice. Needs the owner's approval before it is applied (NN-4). Verify: tests/assistant_sync_worker/run.sh.
-- Rollback: sql/rollback/zella_assistant_sync_worker_rollback.sql.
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
      ('public.zella_assistant_queue_orphans(jsonb)', 'eac05361f1557f29ce9254223c7af6e4'),
      ('public.zella_provider_deletion_assistant_check(uuid,bigint,text)', '1f88d91d30dd3038fc8d24993e19c103')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % already exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.business_assistants') is null
     or to_regprocedure('public.zella_assistant_sync_result(uuid,uuid,text,text,timestamp with time zone,text,integer,integer)') is null
     or to_regprocedure('public.zella_dedicated_receptionist_live()') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions' and column_name = 'claim_seq') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_assistant_sync_queue.sql first (and the legal hold deletions)';
  end if;
  d := pg_get_functiondef('public.zella_assistant_sync_claim(integer)'::regprocedure);
  if md5(d) = '8fe09ee45fd8939d8d6dded136c55011' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_assistant_sync_worker', 'public.zella_assistant_sync_claim(integer)', d, md5(d)) on conflict (migration, signature) do nothing;
  elsif md5(d) <> '064078dbbd8b2d8b1c3c1cfce5e414c2' then
    raise exception 'VERSION_MISMATCH: zella_assistant_sync_claim is neither part 2''s version (8fe09ee4) nor this file''s';
  end if;
end $$;

-- zella_assistant_sync_claim: one exact text change on part 2's version
do $$
declare d text; n text;
  sig constant text := 'public.zella_assistant_sync_claim(integer)';
  old1 constant text := $o$      'payload', case when v_op in ('create', 'update', 'reconcile') then r.in_flight_payload end,$o$;
  new1 constant text := $n$      'payload', case when v_op in ('create', 'update', 'reconcile') then r.in_flight_payload when v_op = 'verify' then r.synced_payload end,   /* zella_assistant_sync_worker: the paths the echo hash reads */$n$;
begin
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = '8fe09ee45fd8939d8d6dded136c55011' then
    if (length(d) - length(replace(d, old1, ''))) <> length(old1) then
      raise exception 'VERSION_MISMATCH: the text this file changes is not in % exactly once', sig;
    end if;
    n := replace(d, old1, new1);
    if md5(n) <> '064078dbbd8b2d8b1c3c1cfce5e414c2' then raise exception 'VERSION_MISMATCH: % would not be this file''s version', sig; end if;
    execute n;
  end if;
  if md5(pg_get_functiondef(sig::regprocedure)) <> '064078dbbd8b2d8b1c3c1cfce5e414c2' then
    raise exception 'VERSION_MISMATCH: % is not this file''s version', sig;
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_assistant_queue_orphans(p_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare x jsonb; v_id text; v_biz uuid; v_row uuid; v_key uuid; v_at timestamptz; v_queued int := 0; v_kept int := 0; v_already int := 0; v_bad int := 0;
  UUIDRE constant text := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 500 then raise exception 'BAD_INPUT' using detail = 'items'; end if;
  -- the kill switch stops this too: nothing is queued while it is off
  if not public.zella_dedicated_receptionist_live() then
    return jsonb_build_object('queued', 0, 'kept', jsonb_array_length(p_items), 'already', 0, 'unmarked', 0, 'reason', 'switch_off');
  end if;
  for x in select * from jsonb_array_elements(p_items) loop
    v_id := x ->> 'vapi_id';
    v_biz := case when coalesce(x ->> 'business_id', '') ~ UUIDRE then (x ->> 'business_id')::uuid end;
    v_row := case when coalesce(x ->> 'row_id', '') ~ UUIDRE then (x ->> 'row_id')::uuid end;
    v_key := case when coalesce(x ->> 'create_key', '') ~ UUIDRE then (x ->> 'create_key')::uuid end;
    v_at := case when coalesce(x ->> 'created_at', '') ~ '^\d{4}-\d{2}-\d{2}T' then (x ->> 'created_at')::timestamptz end;
    -- without Zella Voice metadata (the standby, the shared outbound assistant, anything made by hand): never touched
    if v_id is null or v_id !~ '^[A-Za-z0-9_-]{1,200}$' or v_biz is null then v_bad := v_bad + 1; continue; end if;
    if exists (select 1 from public.business_assistants a where a.vapi_assistant_id = v_id and a.lifecycle <> 'deleted')
       or (v_row is not null and v_key is not null and exists (select 1 from public.business_assistants a where a.id = v_row and a.create_key = v_key
                                                                   and a.vapi_assistant_id is null and a.lifecycle in ('wanted', 'active')))
       or v_at is null or v_at > now() - interval '1 hour' then
      v_kept := v_kept + 1; continue;
    end if;
    insert into public.provider_deletions (provider, object_kind, external_id, business_id, reason)
    values ('vapi', 'assistant', v_id, (select b.id from public.businesses b where b.id = v_biz), 'orphan')
    on conflict (provider, object_kind, external_id) do nothing;
    if found then v_queued := v_queued + 1; else v_already := v_already + 1; end if;
  end loop;
  if v_queued > 0 then
    perform public.zella_platform_alert('assistant_orphan', 'Saved receptionists no business uses were found at Vapi',
      v_queued || ' saved receptionist(s) at Vapi belong to no business''s current record (a lost create, or a record removed by hand). Each is queued for deletion; nothing else is touched.',
      'warning', null, to_char(now(), 'YYYY-MM-DD'), jsonb_build_object('queued', v_queued));
  end if;
  return jsonb_build_object('queued', v_queued, 'kept', v_kept, 'already', v_already, 'unmarked', v_bad);
end $function$;
revoke all on function public.zella_assistant_queue_orphans(jsonb) from public, anon, authenticated;
grant execute on function public.zella_assistant_queue_orphans(jsonb) to service_role;

CREATE OR REPLACE FUNCTION public.zella_provider_deletion_assistant_check(p_id uuid, p_claim bigint, p_meta_business text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.provider_deletions; v_meta uuid; v_ok boolean;
begin
  select * into v from public.provider_deletions d where d.id = p_id;
  if not found or v.status <> 'sending' or p_claim is null or v.claim_seq is distinct from p_claim then return 'not_sending'; end if;
  v_meta := case when coalesce(p_meta_business, '') ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then p_meta_business::uuid end;
  v_ok := v.object_kind = 'assistant' and v_meta is not null
          -- never an assistant a business's calls may still use
          and not exists (select 1 from public.business_assistants a where a.vapi_assistant_id = v.external_id and a.lifecycle in ('wanted', 'active'))
          and case when v.business_id is not null then v_meta = v.business_id
                   -- the business was purged (the row's business became null): only an assistant of a business that is gone
                   else not exists (select 1 from public.businesses b where b.id = v_meta) end;
  if v_ok then return 'ok'; end if;
  perform public.zella_platform_alert('assistant_not_ours', 'A Vapi assistant queued for deletion is not that business''s',
    'An assistant queued for deletion at Vapi names another business, or none, in its own record. Nothing was deleted; a person checks it.',
    'urgent', v.business_id, p_id::text, '{}'::jsonb);
  return 'not_ours';
end $function$;
revoke all on function public.zella_provider_deletion_assistant_check(uuid, bigint, text) from public, anon, authenticated;
grant execute on function public.zella_provider_deletion_assistant_check(uuid, bigint, text) to service_role;

commit;
