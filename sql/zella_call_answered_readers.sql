-- Zella Voice: ONE shared definition of an "answered" call, part 2 of 2: every place that says answered, missed or
-- handled uses it (owner, 13 Dec 2026: "yes, fix all three"; D-286). Needs sql/zella_call_answered.sql.
--   calls_view gets an "answered" column (zella_call_answered with the line read once per query), the members' screens'
--     one source; its options, grants and comment are kept. Signed-in users get execute on zella_call_answered and
--     zella_call_answered_min_seconds (no data: a boolean of the values passed in, and one platform number).
--   CRM: zella_calls_page's "answered" filter reads it (zella_call_row passes the column on to each row).
--   Admin AI and phone: zella_admin_calls, zella_admin_call_detail and zella_aiphone_call_search return "answered", and
--     zella_admin_calls also "started_at" (when the call started, beside created_at; fields added, none renamed, BE-8);
--     zella_admin_calls gets a last argument p_filter text default null (the business page's Calls tabs): 'answered'
--     (the definition), 'transferred' (transfer_status 'connected') or 'missed' (status 'missed', the missed-call rule's,
--     which needs status other than 'completed', so never also answered); anything else is BAD_FILTER. The signature
--     changes, so the earlier function is dropped and the new one takes its grants: every earlier call, positional or
--     named, works unchanged (BE-8);
--     the answer rate (zella_admin_voice_overview "answered" and "answer_rate", zella_aiphone_today) counts with it.
--   Health and KPIs: zella_business_metrics "missed" is status 'missed' (it was answered_at null and not ai_handled,
--     never true) and "handled_by_ai" is ai_handled and answered; zella_check_kpis's missed calls are status 'missed';
--     zella_check_milestones counts answered calls; the performance review's "AI handled" counts ai_handled and answered
--     (in zella_performance_review, or in zella_performance_review_range once sql/zella_business_clock.sql is applied;
--     zella_check_kpis is accepted as production's or that file's).
-- WHO CAN DO WHAT AFTER: as before; members see one more column, "answered", on calls they can already read.
-- VERSION GUARD (DB-3): each edited function must be a version named in this file (md5) or this file's result
--   (zella_call_answered_readers_record); calls_view must be production's (md5 c9897726...). Otherwise VERSION_MISMATCH
--   and nothing changes. Safe to run twice (DB-2). Read committed, under the zella_schema_change lock.
-- VERIFY: tests/call_answered/run.sh. Never production.
-- ROLLBACK: sql/rollback/zella_call_answered_readers_rollback.sql, then part 1's. No data changes.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$ begin
  if to_regprocedure('public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,boolean,integer)') is null
     or to_regprocedure('public.zella_call_answered_min_seconds()') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'calls' and column_name = 'caller_spoke') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_call_answered.sql first; nothing was changed';
  end if;
end $$;

create table if not exists public.zella_call_answered_readers_record (
  seq serial primary key, kind text not null, name text not null unique, before_md5 text not null, after_md5 text not null,
  edits jsonb not null default '[]', saved jsonb not null default '{}'
);
alter table public.zella_call_answered_readers_record enable row level security;
revoke all on public.zella_call_answered_readers_record from public, anon, authenticated;
comment on table public.zella_call_answered_readers_record is 'What the migration changed, for its exact rollback (no customer data).';

-- 1. calls_view gets "answered" (the members' screens read it; nothing else in the view changes). CREATE OR REPLACE
-- VIEW resets the view's options, so they are read first and put back. The view's earlier text is kept for the rollback.
do $v$
declare d text; m text; opts text[]; r public.zella_call_answered_readers_record;
begin
  perform set_config('search_path', 'public', true);
  d := pg_get_viewdef('public.calls_view'::regclass); m := md5(d);
  select * into r from public.zella_call_answered_readers_record where name = 'public.calls_view';
  if found then
    if m = r.after_md5 then return; end if;
    raise exception 'VERSION_MISMATCH: calls_view changed after this file was applied; nothing was changed';
  end if;
  if m <> 'c989772614930589957e2a0196ef9e22' then raise exception 'VERSION_MISMATCH: calls_view is not production''s (%); nothing was changed', m; end if;
  if (length(d) - length(replace(d, E'\n   FROM calls c', ''))) / length(E'\n   FROM calls c') <> 1 then
    raise exception 'VERSION_MISMATCH: calls_view''s FROM clause is not where this file expects it; nothing was changed';
  end if;
  select reloptions into opts from pg_class where oid = 'public.calls_view'::regclass;
  execute 'create or replace view public.calls_view as ' || replace(rtrim(d, ';'), E'\n   FROM calls c',
    E',\n    public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> ''ended_reason'', c.caller_spoke, (select public.zella_call_answered_min_seconds())) AS answered\n   FROM calls c');
  if opts is not null then execute format('alter view public.calls_view set (%s)', array_to_string(opts, ', ')); end if;
  insert into public.zella_call_answered_readers_record (kind, name, before_md5, after_md5, saved)
  values ('view', 'public.calls_view', m, md5(pg_get_viewdef('public.calls_view'::regclass)), jsonb_build_object('before', d));
end $v$;
-- signed-in members read the view, so they run the definition: grant execute on the two (no data, a number and a boolean)
grant execute on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, boolean, integer) to authenticated;
grant execute on function public.zella_call_answered_min_seconds() to authenticated;

-- 2. every other place that says answered, missed or handled uses it (edits, each exactly once, on the versions named)
do $patch$
declare
  patches constant jsonb := $j$[
 {
  "fn": "public.zella_calls_page(uuid,text,boolean,integer,jsonb)",
  "known": [
   "884c5119469f8a4c8462c39067c9c3f7"
  ],
  "optional": false,
  "edits": [
   [
    "when 'answered' then v.status in ('answered', 'completed')",
    "when 'answered' then coalesce(v.answered, false)   /* D-286 */"
   ]
  ]
 },
 {
  "fn": "public.zella_admin_calls(timestamp with time zone,timestamp with time zone,uuid,text,text,text,boolean,text,integer,integer)",
  "new_fn": "public.zella_admin_calls(timestamp with time zone,timestamp with time zone,uuid,text,text,text,boolean,text,integer,integer,text)",
  "known": [
   "d182a3dbf2112c0e6f8b64c2c82e9f8c"
  ],
  "optional": false,
  "edits": [
   [
    "p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)\n RETURNS jsonb",
    "p_limit integer DEFAULT 25, p_offset integer DEFAULT 0, p_filter text DEFAULT NULL::text)\n RETURNS jsonb"
   ],
   [
    "  perform public.zella_admin_require('businesses.view');\n  return (with f as (",
    "  perform public.zella_admin_require('businesses.view');\n  if p_filter is not null and p_filter not in ('answered', 'transferred', 'missed') then raise exception 'BAD_FILTER' using errcode = '22023'; end if;\n  return (with f as ("
   ],
   [
    "         and (p_outcome is null or c.outcome = p_outcome)\n",
    "         and (p_outcome is null or c.outcome = p_outcome)\n         and (p_filter is null or (p_filter = 'answered' and public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, (select public.zella_call_answered_min_seconds())))\n              or (p_filter = 'transferred' and c.transfer_status = 'connected') or (p_filter = 'missed' and c.status = 'missed'))\n"
   ],
   [
    "'id', f.id, 'created_at', f.created_at, 'business_id'",
    "'id', f.id, 'created_at', f.created_at, 'started_at', f.started_at, 'business_id'"
   ],
   [
    "'needs_human', f.needs_human) order by",
    "'needs_human', f.needs_human, 'answered', public.zella_call_answered(f.direction, f.status, f.ended_at, f.duration_seconds, f.transfer_status, f.ai_handled, f.metadata ->> 'ended_reason', f.caller_spoke, (select public.zella_call_answered_min_seconds()))) order by"
   ]
  ]
 },
 {
  "fn": "public.zella_admin_call_detail(uuid,boolean)",
  "known": [
   "bfe3118d6e139ed26b473fe62c38edf0"
  ],
  "optional": false,
  "edits": [
   [
    "'has_recording', c.recording_url is not null, 'has_transcript', c.transcript is not null),\n    'content_allowed'",
    "'has_recording', c.recording_url is not null, 'has_transcript', c.transcript is not null,\n      'answered', public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, (select public.zella_call_answered_min_seconds()))),\n    'content_allowed'"
   ]
  ]
 },
 {
  "fn": "public.zella_aiphone_call_search(uuid,text,text,timestamp with time zone,timestamp with time zone,text,integer,integer)",
  "known": [
   "83e1b469371e4212326aff3180c7673b"
  ],
  "optional": false,
  "edits": [
   [
    "c.duration_seconds, case when c.direction = 'inbound' then c.from_number else c.to_number end caller",
    "c.duration_seconds, public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, (select public.zella_call_answered_min_seconds())) answered, case when c.direction = 'inbound' then c.from_number else c.to_number end caller"
   ],
   [
    "'seconds', x.duration_seconds,",
    "'seconds', x.duration_seconds, 'answered', x.answered,"
   ]
  ]
 },
 {
  "fn": "public.zella_admin_voice_overview(timestamp with time zone,timestamp with time zone)",
  "known": [
   "4c18a6e28a80fc1a5666774398ac38c9"
  ],
  "optional": false,
  "edits": [
   [
    "'answered', count(*) filter (where answered_at is not null or status = 'completed'),",
    "'answered', count(*) filter (where public.zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, metadata ->> 'ended_reason', caller_spoke, (select public.zella_call_answered_min_seconds()))),"
   ],
   [
    "round(100.0 * (select count(*) from public.calls where direction = 'inbound' and created_at >= v_from and created_at < v_to\n                                                                       and (answered_at is not null or status = 'completed')) / (r ->> 'inbound')::int, 1)",
    "round(100.0 * (r ->> 'answered')::int / nullif((r ->> 'inbound_ended')::int, 0), 1)"
   ],
   [
    "'inbound', count(*) filter (where direction = 'inbound'),",
    "'inbound', count(*) filter (where direction = 'inbound'),\n    'inbound_ended', count(*) filter (where direction = 'inbound' and ended_at is not null),"
   ]
  ]
 },
 {
  "fn": "public.zella_aiphone_today(uuid)",
  "known": [
   "490f56865f78881b9f26b09813bf41a0"
  ],
  "optional": false,
  "edits": [
   [
    "select count(*) filter (where c.created_at >= now() - interval '24 hours'),",
    "select count(*) filter (where c.created_at >= now() - interval '24 hours' and c.ended_at is not null),   /* D-286: ended calls only */"
   ],
   [
    "count(*) filter (where c.created_at < now() - interval '24 hours'),",
    "count(*) filter (where c.created_at < now() - interval '24 hours' and c.ended_at is not null),"
   ],
   [
    "count(*) filter (where c.created_at >= now() - interval '24 hours' and c.status in ('answered', 'completed')),",
    "count(*) filter (where c.created_at >= now() - interval '24 hours' and public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, (select public.zella_call_answered_min_seconds()))),"
   ],
   [
    "count(*) filter (where c.created_at < now() - interval '24 hours' and c.status in ('answered', 'completed')),",
    "count(*) filter (where c.created_at < now() - interval '24 hours' and public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, (select public.zella_call_answered_min_seconds()))),"
   ]
  ]
 },
 {
  "fn": "public.zella_business_metrics(uuid,timestamp with time zone,timestamp with time zone,uuid)",
  "known": [
   "b675ca9f513fb5f77be3518ae4d2129e"
  ],
  "optional": false,
  "edits": [
   [
    "'missed', count(*) filter (where direction = 'inbound' and answered_at is null and not coalesce(ai_handled, false)),",
    "'missed', count(*) filter (where direction = 'inbound' and status = 'missed'),"
   ],
   [
    "'handled_by_ai', count(*) filter (where ai_handled),",
    "'handled_by_ai', count(*) filter (where ai_handled and public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, (select public.zella_call_answered_min_seconds()))),"
   ]
  ]
 },
 {
  "fn": "public.zella_check_kpis()",
  "known": [
   "ab4ac1ff874a2942b5b84731f1eb65c3",
   "e200a6de93df1d1eed532d63a10c49f8"
  ],
  "optional": false,
  "edits": [
   [
    "and direction = 'inbound' and answered_at is null and not coalesce(ai_handled, false)",
    "and direction = 'inbound' and status = 'missed'"
   ]
  ]
 },
 {
  "fn": "public.zella_check_milestones()",
  "known": [
   "1ac938452f91529554c183e298d8e625"
  ],
  "optional": false,
  "edits": [
   [
    "select count(*) into v_calls from public.calls where business_id = b.id and ai_handled;",
    "select count(*) into v_calls from public.calls where business_id = b.id and ai_handled;\n    -- D-286: answered calls only. Every call the AI took is an upper bound, so the exact count runs only when it\n    -- could reach the next calls milestone not yet given (the rest of the time the job costs what it did)\n    if v_calls >= coalesce((select min(x) from unnest(array[1, 100, 500, 1000, 5000]) x\n                             where not exists (select 1 from public.zella_milestones z where z.business_id = b.id and z.key = 'calls_' || x)), 2147483647) then\n      select count(*) into v_calls from public.calls where business_id = b.id and ai_handled and public.zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, metadata ->> 'ended_reason', caller_spoke, (select public.zella_call_answered_min_seconds()));\n    else v_calls := 0; end if;"
   ]
  ]
 },
 {
  "fn": "public.zella_performance_review(uuid,integer)",
  "known": [
   "ac7d6b2b031b2f9d1bc423fdfbf5660a"
  ],
  "optional": true,
  "edits": [
   [
    "count(*) filter (where coalesce(ai_handled, false)),",
    "count(*) filter (where coalesce(ai_handled, false) and public.zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, metadata ->> 'ended_reason', caller_spoke, (select public.zella_call_answered_min_seconds()))),"
   ]
  ]
 },
 {
  "fn": "public.zella_performance_review_range(uuid,timestamp with time zone,timestamp with time zone,integer)",
  "known": [
   "d7dcf958eeb2b1535174efe29de80b6e"
  ],
  "optional": true,
  "edits": [
   [
    "count(*) filter (where coalesce(ai_handled, false)),",
    "count(*) filter (where coalesce(ai_handled, false) and public.zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, metadata ->> 'ended_reason', caller_spoke, (select public.zella_call_answered_min_seconds()))),"
   ]
  ]
 }
]$j$;
  e jsonb; x jsonb; f regprocedure; g regprocedure; d text; m text; r public.zella_call_answered_readers_record; ok boolean; n int; acl aclitem[]; a record;
begin
  for e in select * from jsonb_array_elements(patches) loop
    select * into r from public.zella_call_answered_readers_record where name = e ->> 'fn';
    if found then   -- this file's version already: a second run changes nothing
      g := to_regprocedure(coalesce(e ->> 'new_fn', e ->> 'fn'));
      if g is not null and md5(pg_get_functiondef(g)) = r.after_md5 then continue; end if;
      raise exception 'VERSION_MISMATCH: % changed after this file was applied; nothing was changed', coalesce(e ->> 'new_fn', e ->> 'fn');
    end if;
    f := to_regprocedure(e ->> 'fn');
    if f is null then
      if (e ->> 'optional')::boolean then continue; end if;
      raise exception 'VERSION_MISMATCH: % is missing; nothing was changed', e ->> 'fn';
    end if;
    if e ? 'new_fn' and to_regprocedure(e ->> 'new_fn') is not null then
      raise exception 'VERSION_MISMATCH: % already exists; nothing was changed', e ->> 'new_fn';
    end if;
    d := pg_get_functiondef(f); m := md5(d);
    ok := m in (select jsonb_array_elements_text(e -> 'known'));
    -- an optional target that does not hold the code (another version of the chain) is left alone
    if not ok and (e ->> 'optional')::boolean then continue; end if;
    if not ok then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%); nothing was changed', e ->> 'fn', m; end if;
    for x in select * from jsonb_array_elements(e -> 'edits') loop
      n := (length(d) - length(replace(d, x ->> 0, ''))) / length(x ->> 0);
      if n <> 1 then raise exception 'VERSION_MISMATCH: % holds the code to change % times, not once; nothing was changed', e ->> 'fn', n; end if;
      d := replace(d, x ->> 0, x ->> 1);
      if (length(d) - length(replace(d, x ->> 1, ''))) / length(x ->> 1) <> 1 then
        raise exception 'VERSION_MISMATCH: % would hold the new code more than once; nothing was changed', e ->> 'fn';
      end if;
    end loop;
    if e ? 'new_fn' then
      -- a new argument (with a default) changes the signature: the old function goes, the new one takes its grants,
      -- so a caller never meets two candidates
      select proacl into acl from pg_proc where oid = f;
      execute format('drop function %s', f);
      execute d;
      g := to_regprocedure(e ->> 'new_fn');
      if g is null then raise exception 'VERSION_MISMATCH: % was not made; nothing was changed', e ->> 'new_fn'; end if;
    -- the new signature: its grants exactly as they were (a new function may get default grants first, so all are revoked)
    execute format('revoke all on function %s from public, anon, authenticated, service_role', g);
    for a in select (aclexplode(acl)).* loop
      if a.grantee <> (select proowner from pg_proc where oid = g) then
        execute format('grant %s on function %s to %s', a.privilege_type, g, case when a.grantee = 0 then 'public' else quote_ident(a.grantee::regrole::text) end);
      end if;
    end loop;
    else
      execute d; g := f;
    end if;
    insert into public.zella_call_answered_readers_record (kind, name, before_md5, after_md5, edits, saved)
    values ('function', e ->> 'fn', m, md5(pg_get_functiondef(g)), e -> 'edits', jsonb_strip_nulls(jsonb_build_object('new_fn', e ->> 'new_fn')));
  end loop;
  if not exists (select 1 from public.zella_call_answered_readers_record rr where rr.name in (select jsonb_array_elements_text('["public.zella_performance_review(uuid,integer)", "public.zella_performance_review_range(uuid,timestamp with time zone,timestamp with time zone,integer)"]'::jsonb))) then
    raise exception 'VERSION_MISMATCH: none of % had the code this file changes; nothing was changed', '["public.zella_performance_review(uuid,integer)", "public.zella_performance_review_range(uuid,timestamp with time zone,timestamp with time zone,integer)"]';
  end if;
end $patch$;

commit;
