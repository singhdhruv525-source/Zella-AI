-- Zella Voice: an incoming text belongs to the business that owns the number it was sent to, never to the business named
-- in the request (tenant isolation audit F-07; TEN-4, TEN-11, TEN-12, NN-8).
-- WHY: the n8n event gateway takes business_id from the request body and zella_ingest_event accepted it, so a STOP, a START
--   or a reply sent to Business A's number could be recorded for Business B. The keyword handler could also be called with
--   any business by the server's key.
-- WHAT IT CHANGES:
--   1. zella_ingest_event: a text (message.received, channel sms) first goes through zella_inbound_text_check (new, server's
--      own functions only). To the business's own number: exactly as before. To another business's number, an unknown number,
--      or with no receiving number: nothing is stored for the named business; the event is kept in quarantined_events. A
--      mismatch is also recorded in tenant_mismatches (one urgent alert).
--   2. A STOP is never lost: it is recorded for the business that owns the number it reached, also when the request names
--      another business or that business is closed; to the shared number, by the shared number's rule. With no owner it is
--      kept with its sender and raises an urgent alert.
--   3. The shared number keeps today's handling (owner, option a) for a STOP and for a business that really texted the person
--      from it in the last 90 days; anything else is kept, not assigned.
--   4. zella_handle_inbound_sms_keyword can no longer be called with the server's key (its definition is not touched): the
--      two number-bound paths, zella_receive_inbound_sms and zella_route_inbound_sms_event, still use it.
-- THE GATEWAY NEEDS NO CHANGE: a kept event answers with an id as a stored one does, so the caller does not send it again;
--   the answer also says quarantined and why.
-- VERSION GUARD (DB-3): production's zella_ingest_event or this file's (original in zella_function_archive). Read committed,
--   zella_schema_change lock, safe to run twice (DB-2).
-- NEEDS, applied first: sql/zella_quarantined_events.sql.
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/run.sh (F-07). Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_inbound_text_binding_rollback.sql (exact).
-- DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$ begin
  if to_regprocedure('public.zella_quarantine_event(text,text,text,text,text,text,text,uuid,uuid,boolean)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_quarantined_events.sql first';
  end if;
  if to_regprocedure('public.zella_handle_inbound_sms_keyword(uuid,text,text)') is null or to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)') is null
     or to_regprocedure('public.zella_shared_number_stop(text,text,text)') is null or to_regprocedure('public.zella_record_tenant_mismatch(jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
end $do$;
-- the new functions: absent, or exactly this file's
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_inbound_text_check(uuid,text,text,jsonb,text)', 'bbc697a17de5c9fd4bb66d1a5f077d4a')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', e.sig;
    end if;
  end loop;
end $do$;
create or replace function public.zella_inbound_text_check(p_claimed uuid, p_source text, p_key text, p_payload jsonb, p_ref text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_to text := public.zella_sms_e164(p_payload ->> 'to'); v_shared text := public.zella_shared_sms_number();
  v_from text := left(trim(coalesce(p_payload ->> 'from', '')), 40); v_body text := left(trim(coalesce(p_payload ->> 'body', '')), 1600);
  k text := public.zella_sms_stop_keyword(p_payload ->> 'body'); v_biz uuid; v_open boolean; v_reason text; q jsonb; v_action text; v_who text; v_stop boolean;
begin
  v_who := coalesce(public.zella_sms_e164(v_from), nullif(v_from, ''));
  select b.cancelled_at is null into v_open from public.businesses b where b.id = p_claimed;
  if v_to is null then v_reason := 'no_receiving_number';
  elsif v_to = v_shared then
    -- the shared number is no business's own: a STOP goes on as today (every business that texted the person, NN-8);
    -- anything else only for a business that really texted this person from it in the last 90 days
    if v_open and (k is not null or exists (select 1 from public.sms_messages m
          where m.business_id = p_claimed and m.direction = 'outbound' and m.created_at > now() - interval '90 days'
            and m.status not in ('dry_run', 'blocked') and coalesce(m.metadata ->> 'staff_alert', '') <> 'true'
            and public.zella_sms_e164(m.to_number) = v_who
            and (m.from_number is null or public.zella_sms_e164(m.from_number) = v_shared))) then
      return null;
    end if;
    v_reason := 'shared_number';
  else
    select n.business_id into v_biz from public.business_phone_numbers n where n.e164 = v_to;
    if v_biz = p_claimed and (v_open or k is null) then return null; end if;   -- its own number (a closed business is refused by the caller)
    v_reason := case when v_biz is null then 'unknown_number' when v_biz = p_claimed then 'business_inactive' else 'business_mismatch' end;
  end if;

  -- can this STOP be recorded here and now? Otherwise a person is told
  v_stop := k is not null and length(coalesce(public.zella_digits(v_from), '')) >= 10 and (v_biz is not null or coalesce(v_to = v_shared, false));
  -- the key is unique per business, so the named business is part of the event's reference
  q := public.zella_quarantine_event(p_source, 'message.received', p_key || ':' || coalesce(p_claimed::text, '-'), v_reason,
         coalesce(v_to, p_payload ->> 'to'), v_who, k, p_claimed, v_biz, p_alert => case when k is not null then not v_stop else v_biz is null end);
  if (q ->> 'new')::boolean then
    if v_reason = 'business_mismatch' then
      perform public.zella_record_tenant_mismatch(jsonb_build_object('function', 'zella_ingest_event', 'reason', 'provider_mapping_mismatch',
        'actor_kind', 'webhook', 'business_id', v_biz, 'other_business_id', p_claimed));
    end if;
    -- a STOP is never lost (NN-8): it counts for the business that owns the number it was sent to, or by the shared
    -- number's rule; with neither, it waits as an urgent alert with its sender kept
    if v_stop and v_biz is not null then perform public.zella_handle_inbound_sms_keyword(v_biz, v_from, v_body); v_action := 'opted_out';
    elsif v_stop then perform public.zella_shared_number_stop(v_from, k, p_ref); v_action := 'opted_out';
    end if;
  end if;
  return jsonb_strip_nulls(jsonb_build_object('id', q -> 'id', 'duplicate', not (q ->> 'new')::boolean, 'quarantined', true, 'reason', v_reason, 'action', v_action));
end $function$;
revoke all on function public.zella_inbound_text_check(uuid,text,text,jsonb,text) from public, anon, authenticated, service_role;
do $do$
declare e record; d text; v_live text; v_skip boolean := false;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
    (1, 'public.zella_ingest_event(uuid,text,text,text,jsonb,text,uuid,uuid)', '1c415e9d9d1667bf946ece17793e73d5', '982f9b3fc70bf71f573c30c568065db1', true, true,
     $o$declare v_id uuid; b public.businesses;
begin
$o$,
     $n$declare v_id uuid; b public.businesses; v_held jsonb;
begin
  -- zella_inbound_text_binding (TEN-11): a text belongs to the business that owns the number it was sent to; the business
  -- in the request is only compared
  if p_event_type = 'message.received' and trim(coalesce(p_payload ->> 'channel', '')) = 'sms' then
    v_held := public.zella_inbound_text_check(p_business_id, p_source, p_idempotency_key, p_payload, p_provider_event_id);
    if v_held is not null then return v_held; end if;
  end if;
$n$)) v(n, sig, base, want, first, last, o, w) order by n loop
    if e.first then
      if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
      d := pg_get_functiondef(e.sig::regprocedure);
      v_live := md5(d);
      v_skip := v_live = e.want;   -- already this file's
      if not v_skip then
        if v_live <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, v_live; end if;
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_inbound_text_binding', e.sig, d, v_live)
        on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
      end if;
    end if;
    continue when v_skip;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    d := replace(d, e.o, e.w);
    if e.last then
      execute d;
      if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'PATCH_FAILED: %', e.sig; end if;
    end if;
  end loop;
end $do$;
revoke execute on function public.zella_handle_inbound_sms_keyword(uuid,text,text) from public, anon, authenticated, service_role;
commit;
