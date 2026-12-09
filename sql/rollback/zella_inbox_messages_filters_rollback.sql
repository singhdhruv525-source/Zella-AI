-- Rollback of sql/zella_inbox_messages_filters.sql: zella_inbox_page goes back to production's version (batch 3's
-- body, md5 bdbd7f014990698f05da3c8d159812c5), byte for byte, so messages and messages_human are refused again.
--
-- VERSION GUARD (DB-3): the function must be the migration's version (72b6a96f6b82a90f1b6ab93759f9576b) or already production's (a second run
-- changes nothing); owner postgres and EXECUTE for postgres, authenticated and service_role, kept by CREATE OR REPLACE
-- and checked again. Otherwise VERSION_MISMATCH and nothing changes.
-- Before rolling back: the redesigned Inbox asks for messages and messages_human; once this runs those tabs say the
-- Inbox couldn't load until the web app no longer asks for them. Roll the web app back first (DB-4).
-- VERIFY: select md5(pg_get_functiondef('public.zella_inbox_page(uuid,text,integer,jsonb)'::regprocedure));  -- bdbd7f01...
-- TESTS: tests/inbox_messages_filters/run.sh
begin;
set local lock_timeout = '5s';

do $$
declare f constant text := 'public.zella_inbox_page(uuid,text,integer,jsonb)';
begin
  if to_regprocedure(f) is null
     or md5(pg_get_functiondef(f::regprocedure)) not in ('72b6a96f6b82a90f1b6ab93759f9576b', 'bdbd7f014990698f05da3c8d159812c5') then
    raise exception 'VERSION_MISMATCH: % is not the version the migration left', f;
  end if;
  if (select proowner::regrole::text from pg_proc where oid = to_regprocedure(f)) <> 'postgres'
     or (select array(select x::text from unnest(proacl) x order by 1) from pg_proc where oid = to_regprocedure(f))
        is distinct from array['authenticated=X/postgres', 'postgres=X/postgres', 'service_role=X/postgres'] then
    raise exception 'VERSION_MISMATCH: % does not have the owner and grants the migration left', f;
  end if;
end $$;

create or replace function public.zella_inbox_page(p_business_id uuid, p_filter text default 'all', p_limit integer default 50, p_after jsonb default null)
returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  c record;
  v_out jsonb;
begin
  perform public.zella_b3_member(p_business_id);
  if coalesce(p_filter, '') not in ('all', 'unread', 'calls', 'sms', 'email', 'missed', 'human') then raise exception 'BAD_FILTER' using errcode = '22023'; end if;
  select * into c from public.zella_b3_cursor(p_after);

  with calls as (
    select v.id, v.started_at, v.created_at, v.status, v.needs_human, v.escalation_resolved_at, v.conversation_id
      from public.calls_view v where v.business_id = p_business_id and coalesce(v.started_at, v.created_at) is not null
  ), base as (
    select 'call' kind, 0 k, coalesce(v.started_at, v.created_at) at, v.id, false unread,
           case p_filter when 'all' then true when 'calls' then true when 'missed' then v.status = 'missed'
                         when 'human' then coalesce(v.needs_human, false) and v.escalation_resolved_at is null else false end matches
      from calls v
    union all
    select 'convo', 1, coalesce(x.last_message_at, x.created_at), x.id, u.unread,
           case p_filter when 'all' then true when 'unread' then u.unread when 'sms' then x.channel = 'sms' when 'email' then x.channel = 'email'
                         when 'human' then not coalesce(x.ai_handled, false) and x.handover_at is not null and x.status <> 'closed' else false end
      from public.conversations x
     cross join lateral (select x.last_inbound_at is not null and (x.last_read_at is null or x.last_inbound_at > x.last_read_at) unread) u
     where x.business_id = p_business_id and x.channel <> 'call' and coalesce(x.last_message_at, x.created_at) is not null
       and not exists (select 1 from calls v where v.conversation_id = x.id)
  ), page as (
    select kind, k, at, id from base
     where matches and (c.t is null or at < c.t or (at = c.t and (k > c.k or (k = c.k and id < c.id))))
     order by at desc, k, id desc limit v_limit + 1
  ), shown as (
    select * from page order by at desc, k, id desc limit v_limit
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('kind', s.kind, 'at', s.at, 'id', s.id, 'row',
               case when s.kind = 'call' then (select public.zella_call_row(v) from public.calls_view v where v.id = s.id)
                    else (select to_jsonb(x) from public.conversations x where x.id = s.id) end) order by s.at desc, s.k, s.id desc), '[]') from shown s),
    'next', case when (select count(*) from page) > v_limit
                 then (select jsonb_build_object('t', at, 'k', k, 'id', id) from (select * from shown order by at, k desc, id limit 1) q) end,
    'total', (select count(*) from base where matches),
    'unread_total', (select count(*) from base where unread))
  into v_out;
  return v_out;
end $$;


-- the owner and grants are kept by CREATE OR REPLACE; checked again before the commit
do $$
declare f constant text := 'public.zella_inbox_page(uuid,text,integer,jsonb)';
begin
  if (select proowner::regrole::text from pg_proc where oid = to_regprocedure(f)) <> 'postgres'
     or (select array(select x::text from unnest(proacl) x order by 1) from pg_proc where oid = to_regprocedure(f))
        is distinct from array['authenticated=X/postgres', 'postgres=X/postgres', 'service_role=X/postgres'] then
    raise exception 'GRANTS_CHANGED: % lost its owner or grants', f;
  end if;
end $$;

commit;
