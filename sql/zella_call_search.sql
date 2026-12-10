-- Zella Voice: finding a call across businesses, with a reason, audited (owner decision AA5, 2 Dec 2026; design
-- "Find a call"; rules SUP-1, SUP-3, PRV-3, PRV-7, SCL-1). Support answers "why didn't my receptionist pick up?"
-- several times a day; until now nothing searched calls across businesses, and nothing asked why.
--   zella_aiphone_call_search(actor, business_text, caller_last4, from, to, reason, limit, offset): an admin with
--   support.manage or calls.content; a typed reason (3 to 300 characters) every time; at least a business name (2 or more
--   characters) or the caller's last 4 digits; a window of at most 31 days (default the last 24 hours). Returns at
--   most 100 calls a page, newest first: business, time, direction, status, failure reason, transfer status, length
--   and the caller as the last 4 digits. Never a transcript, summary, recording, name or full number. Every search is
--   audited (calls.searched) with what was searched and how many calls matched. Calls are found by when they started,
--   including a call recorded up to 30 days late.
-- Who can do what after it: support and content admins search; others are refused. New function only: absent or
-- exactly this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
-- Verify: tests/aiphone_call_search/run.sh. Rollback: sql/rollback/zella_call_search_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_aiphone_call_search(uuid,text,text,timestamp with time zone,timestamp with time zone,text,integer,integer)": "83e1b469371e4212326aff3180c7673b"
  }';
begin
  if to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regprocedure('public.zella_admin_reason(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_aiphone_call_search(p_actor uuid, p_business text, p_last4 text, p_from timestamptz, p_to timestamptz,
  p_reason text, p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; v_biz text := nullif(btrim(coalesce(p_business, '')), ''); v_last4 text := nullif(btrim(coalesce(p_last4, '')), '');
        v_to timestamptz := coalesce(p_to, now()); v_from timestamptz; v_total integer; v_rows jsonb;
        v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100); v_offset integer := least(greatest(coalesce(p_offset, 0), 0), 10000);
begin
  if not (public.zella_actor_can(p_actor, 'support.manage') or public.zella_actor_can(p_actor, 'calls.content')) then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if v_biz is null and v_last4 is null then raise exception 'SEARCH_REQUIRED'; end if;
  if v_biz is not null and (length(v_biz) < 2 or length(v_biz) > 100) then raise exception 'INVALID_SEARCH'; end if;
  if v_last4 is not null and v_last4 !~ '^[0-9]{4}$' then raise exception 'INVALID_SEARCH'; end if;
  v_from := coalesce(p_from, v_to - interval '24 hours');
  if v_from >= v_to or v_to - v_from > interval '31 days' then raise exception 'INVALID_WINDOW'; end if;
  with m as (
    select c.id, c.business_id, b.name, coalesce(c.started_at, c.created_at) at, c.direction, c.status, c.failure_reason, c.transfer_status,
           c.duration_seconds, case when c.direction = 'inbound' then c.from_number else c.to_number end caller
      from public.calls c join public.businesses b on b.id = c.business_id
     -- created_at only narrows the scan to the calls index: a call is recorded when its first event arrives, and a late
     -- status event may carry a start up to 30 days old (zella_voice_reliability.sql), so it can be recorded that much later
     where c.created_at >= v_from - interval '1 day' and c.created_at < v_to + interval '31 days'
       and coalesce(c.started_at, c.created_at) >= v_from and coalesce(c.started_at, c.created_at) < v_to
       and (v_biz is null or b.name ilike '%' || replace(replace(replace(v_biz, '\', '\\'), '%', '\%'), '_', '\_') || '%')
       and (v_last4 is null or right(regexp_replace(coalesce(case when c.direction = 'inbound' then c.from_number else c.to_number end, ''), '\D', '', 'g'), 4) = v_last4))
  select (select count(*) from m),
         coalesce((select jsonb_agg(jsonb_build_object('call_id', x.id, 'business_id', x.business_id, 'business_name', x.name, 'at', x.at,
                     'direction', x.direction, 'status', x.status, 'failure_reason', x.failure_reason, 'transfer_status', x.transfer_status,
                     'seconds', x.duration_seconds, 'caller', case when x.caller is null then null else '…' || right(regexp_replace(x.caller, '\D', '', 'g'), 4) end)
                     order by x.at desc, x.id)
                   from (select * from m order by at desc, id limit v_limit offset v_offset) x), '[]'::jsonb)
    into v_total, v_rows;
  perform public.zella_actor_audit(p_actor, 'calls.searched', 'call_search', null, null, null,
    jsonb_build_object('business_text', v_biz, 'caller_last4', v_last4, 'from', v_from, 'to', v_to, 'matched', v_total, 'reason', v_reason));
  return jsonb_build_object('total', v_total, 'limit', v_limit, 'offset', v_offset, 'from', v_from, 'to', v_to, 'calls', v_rows);
end $$;

revoke all on function public.zella_aiphone_call_search(uuid, text, text, timestamptz, timestamptz, text, integer, integer) from public, anon, authenticated;
grant execute on function public.zella_aiphone_call_search(uuid, text, text, timestamptz, timestamptz, text, integer, integer) to service_role;

commit;
