-- Zella Voice: the CRM's Calls list can be searched and limited to days (23 Dec 2026). Rules DB-3, SCL-1, UX-1, TEN-1,
-- ARCHITECTURE section 18.4b and section 27 (Calls: view list and summaries).
-- The gap: the approved Calls page has a search ("name or what they asked") and a date range. zella_calls_page has neither, and
-- the browser holds one page of 25, so searching there would silently miss every older call.
-- Purpose: one new read, zella_calls_search_page. The same rows, filters, order, cursor and follow ups as zella_calls_page, plus
--   p_search      the caller's name or company, and the call's summary; on the Transcripts tab the transcript too. A search made
--                 of digits (4 or more) also matches the caller's number, however it is written
--   p_from, p_to  calls from p_from up to, not including, p_to (the page sends the business's own days)
--   p_filter      'outgoing' too: the calls made to customers
--   follow_ups: a finished follow up (done, skipped, failed or canceled) is done; zella_calls_page only knew 'completed', a word a
--                 follow up never has, so it stayed open there for good
--   missed_open is still every missed call nobody has followed up, whatever is searched.
-- SECURITY INVOKER: it reads calls_view and customers as the signed in member, so what a person may not see (transcripts and
-- recordings for staff, summaries where the view hides them) can't be found by searching either. A business the caller isn't a
-- member of is refused (NOT_A_MEMBER). Read only: no table, row, index or existing function is changed. The order uses
-- calls_business_created_idx. zella_calls_page stays: the page falls back to it, without search and days, until this is here.
-- Version guard (DB-3): the helpers it uses are the versions it was written for, and the function is missing or this file's;
-- otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/calls_search_page/run.sh (isolated database only). Rollback: sql/rollback/zella_calls_search_page_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare v record; mine oid := to_regprocedure('public.zella_calls_search_page(uuid,text,boolean,text,timestamptz,timestamptz,integer,jsonb)');
begin
  for v in select * from (values
      ('public.zella_b3_member(uuid)', '48bfc07f3c0d0fa715414a62a5e88783'), ('public.zella_b3_like(text)', 'ff5ac58cda56318ce1716b9b5eebdda9'),
      ('public.zella_b3_cursor(jsonb)', '9e108a150e4a0bf46a24e6cf9f0b59b2'), ('public.zella_call_row(public.calls_view)', '04c28e5f32a1c63229128c7116b07be2')) x(sig, want) loop
    if to_regprocedure(v.sig) is null or md5(pg_get_functiondef(to_regprocedure(v.sig))) <> v.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for', v.sig;
    end if;
  end loop;
  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_calls_search_page') <> (case when mine is null then 0 else 1 end)
     or (mine is not null and md5(pg_get_functiondef(mine)) <> 'a127bf61f3ee118a2e7eeae42cda77fb') then
    raise exception 'VERSION_MISMATCH: another zella_calls_search_page is there';
  end if;
end $$;

create or replace function public.zella_calls_search_page(p_business_id uuid, p_filter text default 'all', p_transcripts_only boolean default false,
  p_search text default null, p_from timestamptz default null, p_to timestamptz default null, p_limit integer default 25, p_after jsonb default null)
returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_like text := public.zella_b3_like(p_search);
  v_digits text := case when trim(coalesce(p_search, '')) ~ '^[0-9[:space:]+().\-/]+$' then regexp_replace(left(p_search, 100), '\D', '', 'g') end;
  c record;
  v_out jsonb;
begin
  perform public.zella_b3_member(p_business_id);
  if coalesce(p_filter, '') not in ('all', 'answered', 'missed', 'ai', 'human', 'recorded', 'outgoing') or p_from >= p_to then raise exception 'BAD_FILTER' using errcode = '22023'; end if;
  -- a number is searched by its last ten digits (a leading US 1 or not), and only from four digits on
  v_digits := case when length(v_digits) >= 4 then right(v_digits, 10) end;
  select * into c from public.zella_b3_cursor(p_after);

  with base as (
    select v.id, v.created_at
      from public.calls_view v
     where v.business_id = p_business_id
       and (p_from is null or v.created_at >= p_from) and (p_to is null or v.created_at < p_to)
       and case p_filter when 'missed' then v.status = 'missed'
                         when 'ai' then coalesce(v.ai_handled, false)
                         when 'answered' then v.answered
                         when 'human' then coalesce(v.needs_human, false) and v.escalation_resolved_at is null
                         when 'outgoing' then v.direction = 'outbound'
                         when 'recorded' then v.recording_url is not null and (v.metadata ->> 'recording_consent') is distinct from 'false'
                         else true end
       and (not coalesce(p_transcripts_only, false) or coalesce(v.transcript, '') <> ''
            or (v.recording_url is not null and (v.metadata ->> 'recording_consent') is distinct from 'false'))
       and (v_like is null or v.summary ilike v_like
            or (coalesce(p_transcripts_only, false) and v.transcript ilike v_like)
            or (v_digits is not null and regexp_replace(coalesce(v.from_number, ''), '\D', '', 'g') like '%' || v_digits || '%')
            or exists (select 1 from public.customers p where p.id = v.customer_id and p.business_id = p_business_id
                         and (concat_ws(' ', p.first_name, p.last_name) ilike v_like or p.company_name ilike v_like)))
  ), page as (
    select b.created_at, b.id from base b where c.t is null or (b.created_at, b.id) < (c.t, c.id)
     order by b.created_at desc, b.id desc limit v_limit + 1
  ), shown as (
    select * from page order by created_at desc, id desc limit v_limit
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg((select public.zella_call_row(v) from public.calls_view v where v.id = s.id) || jsonb_build_object('follow_ups', coalesce((
               select jsonb_agg(f order by f ->> 'due_at') from (
                 select jsonb_build_object('id', b.id, 'kind', 'callback', 'reason', b.reason, 'due_at', b.due_at, 'done', b.status in ('completed', 'cancelled')) f
                   from public.callbacks b where b.call_id = s.id
                 union all
                 select jsonb_build_object('id', t.id, 'kind', 'followup', 'due_at', t.due_at, 'done', t.status not in ('pending', 'in_progress', 'unknown'))
                   from public.followup_tasks t where t.call_id = s.id) ff), '[]'))
             order by s.created_at desc, s.id desc), '[]') from shown s),
    'next', case when (select count(*) from page) > v_limit
                 then (select jsonb_build_object('t', created_at, 'id', id) from (select * from shown order by created_at, id limit 1) q) end,
    'total', (select count(*) from base),
    'missed_open', (select count(*) from public.calls_view b where b.business_id = p_business_id and b.status = 'missed' and (b.metadata ->> 'followed_up_at') is null
                      and not exists (select 1 from public.callbacks x where x.call_id = b.id)
                      and not exists (select 1 from public.followup_tasks x where x.call_id = b.id)))
  into v_out;
  return v_out;
end $$;
comment on function public.zella_calls_search_page(uuid, text, boolean, text, timestamptz, timestamptz, integer, jsonb) is
  'The CRM Calls list: filter, search and days, paged by cursor. Runs as the signed in member (23 Dec 2026).';
revoke all on function public.zella_calls_search_page(uuid, text, boolean, text, timestamptz, timestamptz, integer, jsonb) from public, anon;
grant execute on function public.zella_calls_search_page(uuid, text, boolean, text, timestamptz, timestamptz, integer, jsonb) to authenticated, service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_calls_search_page(uuid,text,boolean,text,timestamptz,timestamptz,integer,jsonb)'::regprocedure)) <> 'a127bf61f3ee118a2e7eeae42cda77fb' then
    raise exception 'VERSION_MISMATCH: zella_calls_search_page came out different';
  end if;
end $$;
commit;
