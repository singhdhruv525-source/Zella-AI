-- Zella Voice: ONE shared definition of an "answered" call, part 1 of 2 (owner, 13 Dec 2026: "a call counts as answered
-- when a person answered it, or when the AI actually handled it"; D-286; design note
-- docs/superpowers/specs/2026-12-13-answered-call-definition.md; NN-11, UX-1, ARC-7).
-- PURPOSE: the admin Overview's "Answered today" counted answered_at or ai_handled, which is every inbound call
-- (ai_handled is set when the row is made; answered_at is the AI's pickup). This file adds:
--   calls.caller_spoke (new, nullable): whether the caller said anything, from the provider's message list in the
--     end-of-call report (never the words). Filled from now on by the writer; earlier rows stay null (unknown).
--   zella_caller_spoke(jsonb): that rule for a provider call record (the reconcile path).
--   zella_record_inbound_call(... 12 arguments ..., p_caller_spoke boolean): records the report through the unchanged
--     12 argument function, then the fact. p_caller_spoke is required, so a report without it still reaches the old
--     signature (edge function and workflow redeployed after this file, never before).
--   zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, ended_reason,
--     caller_spoke, min_seconds), immutable: true only for an inbound call that ended with status 'completed', where the
--     caller did not stay silent, and either the transfer was put through (transfer_status 'connected'), or the AI
--     handled it: caller_spoke is true, the provider's duration is longer than min_seconds, and the provider's end
--     reason is missing or one of the normal endings listed in it (a dropped line, a system error, a silence or
--     voicemail ending, or any reason not listed is not answered). Unknown is not answered, never null.
--   zella_call_answered_min_seconds(): the line, the platform's missed-call line missed_call_max_seconds (6 by
--     default; 6 when unset or not a number from 0 to 3600). Callers read it once per query.
--   Edits, each exactly once on the version named: zella_reconcile_call passes zella_caller_spoke(the provider record);
--   zella_admin_industry_summary counts "Answered today" with the definition.
-- DEPENDS ON: sql/zella_admin_industry_reads.sql (applied), zella_setting, the calls columns read.
-- WHO CAN DO WHAT AFTER: unchanged for people. The new functions run for the server role only (part 2 lets signed-in
--   readers run the definition and its line). calls.caller_spoke gets no member grant.
-- VERSION GUARD (DB-3): each function this file edits must be the production version named in it (md5), or this
--   file's own result (recorded in zella_call_answered_record); each new function absent or this file's. Otherwise
--   VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2). Read committed, under the zella_schema_change lock.
-- VERIFY: tests/call_answered/run.sh on an ISOLATED copy of production. Never production.
-- ROLLBACK: sql/rollback/zella_call_answered_rollback.sql (after part 2's): puts every edited function back byte for
--   byte from the record, drops the new functions and the record table, and KEEPS calls.caller_spoke (DB-4).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare known constant jsonb := '{"public.zella_caller_spoke(jsonb)": "cc33639a6bcb82227456f8b78293b8a9", "public.zella_record_inbound_call(text,text,text,text,timestamp with time zone,timestamp with time zone,integer,text,text,text,text,boolean,boolean)": "d6eb6d396e2a2eda31ece25ec75a4afe", "public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,boolean,integer)": "d3aef629b704edd9e2f21718293c748f", "public.zella_call_answered_min_seconds()": "28c87da5228f78047a9130fa3fa6e655"}'; s text;
begin
  if to_regprocedure('public.zella_setting(text,jsonb)') is null then raise exception 'VERSION_MISMATCH: zella_setting is missing; nothing was changed'; end if;
  if (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'calls'
        and column_name in ('direction', 'status', 'ended_at', 'duration_seconds', 'transfer_status', 'ai_handled', 'metadata', 'external_call_id')) <> 8 then
    raise exception 'VERSION_MISMATCH: a calls column this file reads is missing; nothing was changed';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'calls' and column_name = 'caller_spoke' and data_type <> 'boolean') then
    raise exception 'VERSION_MISMATCH: calls.caller_spoke exists with another type; nothing was changed';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists; nothing was changed', s;
    end if;
  end loop;
  -- no other overload of the new names (an older draft of this file included)
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
               and p.proname in ('zella_call_answered', 'zella_call_answered_min_seconds', 'zella_caller_spoke')
               and 'public.' || p.oid::regprocedure::text not in (select jsonb_object_keys(known))
               and p.oid::regprocedure::text not in (select jsonb_object_keys(known))) then
    raise exception 'VERSION_MISMATCH: another function named zella_call_answered, zella_call_answered_min_seconds or zella_caller_spoke exists; nothing was changed';
  end if;
end $$;

create table if not exists public.zella_call_answered_record (
  seq serial primary key, kind text not null, name text not null unique, before_md5 text not null, after_md5 text not null,
  edits jsonb not null default '[]', saved jsonb not null default '{}'
);
alter table public.zella_call_answered_record enable row level security;
revoke all on public.zella_call_answered_record from public, anon, authenticated;
comment on table public.zella_call_answered_record is 'What the migration changed, for its exact rollback (no customer data).';

-- 1. the fact: whether the caller said anything (expand: nullable, filled by the writer from now on; old rows stay null)
alter table public.calls add column if not exists caller_spoke boolean;
comment on column public.calls.caller_spoke is
  'Whether the caller said anything, from the provider''s message list at report time (never the words): true, false, or null when the report had no message list (D-286).';

-- 2. the same rule for a provider call record (a lost report reconciled): true when a message list has a caller ("user")
-- turn with words, false when it has turns but none from the caller, null without a list. The words are read here and
-- never kept. web/supabase/functions/_shared/vapi-call-events.js callerSpoke() applies the same rule to the report.
create or replace function public.zella_caller_spoke(p_call jsonb)
returns boolean language sql immutable set search_path = '' as $f$
  with l (a) as (
    select v.x from (values (p_call #> '{artifact,messages}'), (p_call #> '{artifact,messagesOpenAIFormatted}'),
                            (p_call -> 'messages'), (p_call -> 'messagesOpenAIFormatted')) v (x)
     where jsonb_typeof(v.x) = 'array')
  select case
    when exists (select 1 from l, jsonb_array_elements(l.a) e
                  where jsonb_typeof(e) = 'object' and e ->> 'role' = 'user'
                    and ((jsonb_typeof(e -> 'message') = 'string' and e ->> 'message' ~ '\S')
                         or (jsonb_typeof(e -> 'message') = 'array' and jsonb_array_length(e -> 'message') > 0)
                         or (jsonb_typeof(e -> 'content') = 'string' and e ->> 'content' ~ '\S')
                         or (jsonb_typeof(e -> 'content') = 'array' and jsonb_array_length(e -> 'content') > 0))) then true
    when exists (select 1 from l where jsonb_array_length(l.a) > 0) then false
  end
$f$;
revoke all on function public.zella_caller_spoke(jsonb) from public, anon, authenticated;
grant execute on function public.zella_caller_spoke(jsonb) to service_role;

-- 3. the writer: the end-of-call report now carries p_caller_spoke. A second signature with it as a REQUIRED argument,
-- so a report without it (an edge function or workflow not yet redeployed) still reaches the unchanged 12 argument
-- function, and one with it reaches this one: never an ambiguous call. It records the report exactly as before (the
-- 12 argument function), then the fact; once true it stays true.
create or replace function public.zella_record_inbound_call(p_provider_call_id text, p_called_number text, p_vapi_phone_number_id text,
  p_from_number text, p_started_at timestamptz, p_ended_at timestamptz, p_seconds integer, p_reason text, p_summary text,
  p_recording_url text, p_transcript text, p_wants_callback boolean, p_caller_spoke boolean)
returns text language plpgsql security definer set search_path = '' as $f$
declare v text;
begin
  v := public.zella_record_inbound_call(p_provider_call_id, p_called_number, p_vapi_phone_number_id, p_from_number, p_started_at,
         p_ended_at, p_seconds, p_reason, p_summary, p_recording_url, p_transcript, p_wants_callback);
  if v = 'recorded' and p_caller_spoke is not null then
    update public.calls set caller_spoke = (caller_spoke is true or p_caller_spoke)
     where external_call_id = p_provider_call_id and caller_spoke is distinct from (caller_spoke is true or p_caller_spoke);
  end if;
  return v;
end $f$;
revoke all on function public.zella_record_inbound_call(text, text, text, text, timestamptz, timestamptz, integer, text, text, text, text, boolean, boolean) from public, anon, authenticated;
grant execute on function public.zella_record_inbound_call(text, text, text, text, timestamptz, timestamptz, integer, text, text, text, text, boolean, boolean) to service_role;

-- 4. the one definition (ARC-7). When unsure, a call is NOT answered.
-- No SET search_path on purpose (SEC-5 is for security definer functions; this runs as its caller and reads no table):
-- a SET clause stops Postgres inlining it, which made a count over 300,000 calls 1,603 ms instead of 68 ms. Instead every
-- operator and function in it is schema-qualified, so the caller's search_path can't change what it means.
create or replace function public.zella_call_answered(
  p_direction text, p_status text, p_ended_at timestamptz, p_duration_seconds integer, p_transfer_status text,
  p_ai_handled boolean, p_ended_reason text, p_caller_spoke boolean, p_min_seconds integer)
returns boolean language sql immutable as $f$
  select coalesce(
    p_direction operator(pg_catalog.=) 'inbound' and p_status operator(pg_catalog.=) 'completed' and p_ended_at is not null
    -- a caller who never said anything is never answered
    and p_caller_spoke is not false
    and (
      -- a person took it: the provider reported the call forwarded to the business's transfer number
      p_transfer_status operator(pg_catalog.=) 'connected'
      -- the AI handled it: the caller spoke, the call outlasted the missed-call line, and it ended normally (an end
      -- reason not on this list, exactly as the provider writes it, such as a dropped line or a system error, is not
      -- answered; a missing one is unknown, and the caller having spoken is then the proof)
      or (p_ai_handled and p_caller_spoke and p_duration_seconds operator(pg_catalog.>) p_min_seconds
          and (nullif(p_ended_reason, '') is null
               or p_ended_reason operator(pg_catalog.=) any ('{assistant-ended-call,assistant-ended-call-after-message-spoken,assistant-ended-call-with-hangup-task,assistant-said-end-call-phrase,assistant-forwarded-call,customer-ended-call,customer-ended-call-after-warm-transfer-attempt,customer-ended-call-before-warm-transfer,customer-ended-call-during-transfer,call.in-progress.sip-completed-call,call.in-progress.twilio-completed-call,vonage-completed,call.ending.hook-executed-say,call.ending.hook-executed-transfer}'::text[])))),
    false)
$f$;
revoke all on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, boolean, integer) from public, anon, authenticated;
grant execute on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, boolean, integer) to service_role;
comment on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, boolean, integer) is
  'The one definition of an answered call (sql/zella_call_answered.sql, D-286). p_min_seconds is always zella_call_answered_min_seconds().';

-- its line: the platform's missed-call line, read once per query by each caller. Security definer so a signed-in
-- reader (calls_view, sql/zella_call_answered_readers.sql) can use it: it returns one platform number, no tenant data.
create or replace function public.zella_call_answered_min_seconds()
returns integer language sql stable security definer set search_path = '' as $f$
  select case when jsonb_typeof(s.v) = 'number' and (s.v #>> '{}')::numeric between 0 and 3600
              then floor((s.v #>> '{}')::numeric)::integer else 6 end
    from (select public.zella_setting('missed_call_max_seconds', '6'::jsonb) as v) s
$f$;
revoke all on function public.zella_call_answered_min_seconds() from public, anon, authenticated;
grant execute on function public.zella_call_answered_min_seconds() to service_role;

-- 5. the reconcile path and the admin Overview's "Answered today" use them (edits, each exactly once, on the versions named)
do $patch$
declare
  patches constant jsonb := $j$[
 {
  "fn": "public.zella_call_integrity_trg()",
  "known": [
   "79b62c2de4daf780e909ff2cdd063e0e"
  ],
  "optional": false,
  "edits": [
   [
    "    new.status := 'missed';\n  end if;\n",
    "    new.status := 'missed';\n  end if;\n  /* zella_greeting_hang_up (D-286): the caller hung up during or right after the greeting, before saying anything */\n  if new.status in ('completed', 'answered') and new.ended_at is not null and coalesce(new.metadata ->> 'awaiting_report', 'false') <> 'true'\n     and new.caller_spoke is false and v_reason = 'customer-ended-call' and new.duration_seconds is not null and new.duration_seconds <= 2 * v_max\n     and coalesce(new.transfer_status, '') <> 'connected' and not coalesce(new.needs_human, false) then\n    new.status := 'missed';\n  end if;\n"
   ]
  ]
 },
 {
  "fn": "public.zella_calls_to_callbacks()",
  "known": [
   "d806852d3bbdfa0a6e8e99e80ac7f370",
   "0c55bd05c3063df786fc7606814b6faa"
  ],
  "optional": false,
  "edits": [
   [
    "  if (v_row ->> 'status') = 'missed' and coalesce(v_old ->> 'status', '') <> 'missed' then\n    perform public.zella_create_callback(new.business_id, v_phone, 'missed_call', 'normal', 'Missed call. Call them back.', null, new.customer_id, new.id, null, 'system');\n  end if;\n",
    "  if (v_row ->> 'status') = 'missed' and coalesce(v_old ->> 'status', '') <> 'missed' then\n    if public.zella_digits(v_phone) is null and new.customer_id is null then   /* D-286, COM-13: a hidden number: no automated callback, the team is told */\n      perform public.zella_notify(new.business_id, 'missed_call_hidden_number', 'Missed call from a hidden number',\n        'Someone called from a hidden number and hung up before anyone could help. There is no number to call back.', 'info', 'calls', new.id);\n    else\n      perform public.zella_create_callback(new.business_id, v_phone, 'missed_call', 'normal', 'Missed call. Call them back.', null, new.customer_id, new.id, null, 'system');\n    end if;\n  end if;\n"
   ],
   [
    "  if coalesce((v_row ->> 'transfer_status'), '') in ('failed', 'no_one_available') and coalesce(v_old ->> 'transfer_status', '') not in ('failed', 'no_one_available') then\n",
    "  if public.zella_digits(v_phone) is null and new.customer_id is null then   /* D-286: a hidden number who needs a person: the team is told, nothing to call */\n    if (coalesce((v_row ->> 'transfer_status'), '') in ('failed', 'no_one_available') and coalesce(v_old ->> 'transfer_status', '') not in ('failed', 'no_one_available'))\n       or (coalesce((v_row ->> 'needs_human')::boolean, false) and not coalesce((v_old ->> 'needs_human')::boolean, false) and coalesce(v_row ->> 'transfer_status', '') <> 'connected') then\n      perform public.zella_notify(new.business_id, 'needs_person_hidden_number', 'A caller with a hidden number needs a person',\n        coalesce(nullif(v_row ->> 'escalation_reason', ''), 'The caller needs a person.') || ' There is no number to call back.', 'urgent', 'calls', new.id);\n    end if;\n  elsif coalesce((v_row ->> 'transfer_status'), '') in ('failed', 'no_one_available') and coalesce(v_old ->> 'transfer_status', '') not in ('failed', 'no_one_available') then\n"
   ]
  ]
 },
 {
  "fn": "public.zella_reconcile_call(text,integer,jsonb)",
  "known": [
   "3ce8361c504180cd05c1def66c7914a1"
  ],
  "optional": false,
  "edits": [
   [
    "    coalesce((j #>> '{analysis,structuredData,callback_requested}')::boolean, false));",
    "    coalesce((j #>> '{analysis,structuredData,callback_requested}')::boolean, false),\n    public.zella_caller_spoke(j));   -- D-286: whether the caller spoke, never the words"
   ]
  ]
 },
 {
  "fn": "public.zella_admin_industry_summary()",
  "known": [
   "771fb8fa8101544c0bf7605a1ceef6a0"
  ],
  "optional": false,
  "edits": [
   [
    "declare v jsonb; v_others int; v_zone text; v_zones text[] := '{}';",
    "declare v jsonb; v_others int; v_zone text; v_zones text[] := '{}'; v_line integer;"
   ],
   [
    "  perform public.zella_admin_require('businesses.view');\n",
    "  perform public.zella_admin_require('businesses.view');\n  v_line := public.zella_call_answered_min_seconds();   -- the answered line, read once for every call below (D-286)\n"
   ],
   [
    "and c.direction = 'inbound' and (c.answered_at is not null or c.ai_handled)) t",
    "and public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, v_line)) t"
   ]
  ]
 }
]$j$;
  e jsonb; x jsonb; f regprocedure; g regprocedure; d text; m text; r public.zella_call_answered_record; ok boolean; n int; acl aclitem[]; a record;
begin
  for e in select * from jsonb_array_elements(patches) loop
    select * into r from public.zella_call_answered_record where name = e ->> 'fn';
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
    insert into public.zella_call_answered_record (kind, name, before_md5, after_md5, edits, saved)
    values ('function', e ->> 'fn', m, md5(pg_get_functiondef(g)), e -> 'edits', jsonb_strip_nulls(jsonb_build_object('new_fn', e ->> 'new_fn')));
  end loop;
end $patch$;

commit;
