-- Zella Voice: the admin dashboard never shows a customer's phone number, not even its last 4 digits (owner, 14 Dec 2026:
-- "caller number your recommendation"; D-292; PRV-3, PRV-7, TEN-8, SUP-1).
-- Before: the admin reads sent the caller's number as its last 4 digits (zella_admin_calls "caller", zella_admin_call_detail
--   "from"/"to", zella_admin_messages and zella_admin_message_detail "to"/"from" for texts, zella_aiphone_call_search
--   "caller"), and a number a caller said or wrote reached admins in full inside summaries, transcripts, notes, errors and
--   texts or emails.
-- Now:
--   zella_hide_phone_numbers(text) and zella_hide_phone_numbers_json(jsonb): new, no data, server only. A phone number
--     written with 10 to 15 digits (spaces, dots, dashes, brackets or a leading +), or a local 7 digit number written
--     555-0142 or 555 0142, becomes "[number hidden]", also right after a date or another number. A date written
--     2026-12-14 (with or without a time) is kept. Numbers spoken as words are not found (a known limit).
--   The customer's side of a call or text is never sent: "caller" (calls list, Find a call) is null, the customer's
--     "from"/"to" is null, and a new "caller_withheld" says whether the caller gave no number at all (keys kept, one key
--     added; BE-8). The business's own number is sent as before.
--   Summaries, transcripts, outcome notes, escalation reasons, failure reasons and details, tool errors, callback outcomes, message bodies, email subjects and bodies, and text metadata pass through zella_hide_phone_numbers.
--   Searching is unchanged: support still finds a call or a text by the digits a customer reads out (Find a call's last 4,
--     the lists' 4 or more digits); no answer ever shows them.
-- WHO CAN DO WHAT AFTER: as before; admins see less.
-- VERSION GUARD (DB-3): each edited function must be the version named here (md5; for the call functions, the version
--   sql/zella_call_answered_readers.sql leaves) or this file's result (zella_admin_no_caller_numbers_record). Otherwise
--   VERSION_MISMATCH and nothing changes. Each edit must match exactly once. Safe to run twice (DB-2). Read committed,
--   under the zella_schema_change lock. Runs after sql/zella_call_answered_readers.sql (deploy order).
-- VERIFY: tests/admin_no_caller_numbers/run.sh. Never production.
-- ROLLBACK: sql/rollback/zella_admin_no_caller_numbers_rollback.sql. No data changes.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$ begin
  if to_regprocedure('public.zella_admin_calls(timestamp with time zone,timestamp with time zone,uuid,text,text,text,boolean,text,integer,integer,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_call_answered_readers.sql first; nothing was changed';
  end if;
end $$;

create table if not exists public.zella_admin_no_caller_numbers_record (
  seq serial primary key, name text not null unique, before_md5 text not null, after_md5 text not null, edits jsonb not null
);
alter table public.zella_admin_no_caller_numbers_record enable row level security;
revoke all on public.zella_admin_no_caller_numbers_record from public, anon, authenticated;
comment on table public.zella_admin_no_caller_numbers_record is 'What the migration changed, for its exact rollback (no customer data).';

-- 1. the two helpers (new; immutable; no data)
create or replace function public.zella_hide_phone_numbers(p text)
returns text language plpgsql immutable set search_path to '' as $f$
-- Each run of digits and separators is read piece by piece (pieces split at spaces): a date (2026-12-14) or a piece
-- without digits ends a number; a number ends once it has 10 digits and the next piece would take it past 11 (a US
-- number with its +1), or past 15. A number of 10 to 15 digits, or a local 7 digit one written 555-0142 or 555 0142,
-- becomes [number hidden]; anything else stays (CodeAnt on #818: a date or a second number next to a number).
declare m text; piece text; tok text; grp text; gd int; td int; out text := p;
begin
  -- text with fewer than 7 digits holds no phone number (digits may be spaced out: 5 5 5 0 1 4 2, CodeAnt on #818)
  if p is null or length(regexp_replace(p, '\D', '', 'g')) < 7 then return p; end if;
  -- separators: spaces, tabs, line breaks (a number split across transcript lines), ( ) . - and / (555/123/4567)
  for m in select (regexp_matches(p, '\+?\(?\d[\d \t\n\r()./-]{5,}\d', 'g'))[1] loop
    grp := ''; gd := 0;
    -- the pieces with their trailing spaces, then an empty piece that ends the last number
    foreach piece in array array(select (regexp_matches(m, '\S+\s*', 'g'))[1]) || array[''] loop
      tok := rtrim(piece); td := length(regexp_replace(tok, '\D', '', 'g'));
      if tok ~ '^\d{4}-\d{2}-\d{2}' or td = 0 or (gd >= 10 and gd + td > 11) or gd + td > 15 then
        if gd between 10 and 15 or (gd = 7 and rtrim(grp) ~ '^\d{3}[ .-]\d{4}$') then
          out := replace(out, rtrim(grp), '[number hidden]');
        end if;
        grp := ''; gd := 0;
        if tok ~ '^\d{4}-\d{2}-\d{2}' or td = 0 then continue; end if;
      end if;
      grp := grp || piece; gd := gd + td;
    end loop;
  end loop;
  return out;
end $f$;
comment on function public.zella_hide_phone_numbers(text) is
  'A phone number written in the text becomes [number hidden] (admin reads, D-292). Numbers spoken as words are not found.';

create or replace function public.zella_hide_phone_numbers_json(p jsonb)
returns jsonb language sql immutable set search_path to '' as $f$
  select case jsonb_typeof(p)
    when 'string' then to_jsonb(public.zella_hide_phone_numbers(p #>> '{}'))
    when 'object' then coalesce((select jsonb_object_agg(k, public.zella_hide_phone_numbers_json(v)) from jsonb_each(p) e(k, v)), '{}'::jsonb)
    when 'array' then coalesce((select jsonb_agg(public.zella_hide_phone_numbers_json(v) order by i) from jsonb_array_elements(p) with ordinality a(v, i)), '[]'::jsonb)
    else p end
$f$;
comment on function public.zella_hide_phone_numbers_json(jsonb) is
  'zella_hide_phone_numbers on every text value in the document (admin reads, D-292).';
revoke all on function public.zella_hide_phone_numbers(text) from public, anon, authenticated;
revoke all on function public.zella_hide_phone_numbers_json(jsonb) from public, anon, authenticated;

-- 2. the admin reads (edits, each exactly once, on the versions named)
do $patch$
declare
  patches constant jsonb := $j$[
 {
  "fn": "public.zella_admin_calls(timestamp with time zone,timestamp with time zone,uuid,text,text,text,boolean,text,integer,integer,text)",
  "known": ["6ec89a8c20c95ec1c8369213acebbc99"],
  "edits": [
   ["'caller', public.zella_admin_mask(case when f.direction = 'inbound' then f.from_number else f.to_number end),",
    "'caller', null::text, 'caller_withheld', nullif(case when f.direction = 'inbound' then f.from_number else f.to_number end, '') is null,   /* D-292 */"],
   ["'failure_reason', f.failure_reason,", "'failure_reason', public.zella_hide_phone_numbers(f.failure_reason),"]
  ]
 },
 {
  "fn": "public.zella_admin_call_detail(uuid,boolean)",
  "known": ["4ee3e4597410cb109fa3c3b1ec712d85"],
  "edits": [
   ["'from', public.zella_admin_mask(c.from_number), 'to', public.zella_admin_mask(c.to_number),",
    "'from', case when c.direction = 'outbound' then public.zella_admin_mask(c.from_number) end, 'to', case when c.direction = 'inbound' then public.zella_admin_mask(c.to_number) end,   /* D-292 */\n      'caller_withheld', nullif(case when c.direction = 'inbound' then c.from_number else c.to_number end, '') is null,"],
   ["'outcome_note', c.outcome_note,", "'outcome_note', public.zella_hide_phone_numbers(c.outcome_note),"],
   ["'failure_reason', c.failure_reason,", "'failure_reason', public.zella_hide_phone_numbers(c.failure_reason),"],
   ["'escalation_reason', c.escalation_reason,", "'escalation_reason', public.zella_hide_phone_numbers(c.escalation_reason),"],
   ["'failure_context', c.failure_context,", "'failure_context', public.zella_hide_phone_numbers_json(c.failure_context),"],
   ["jsonb_build_object('summary', c.summary, 'transcript', c.transcript, 'recording_url'",
    "jsonb_build_object('summary', public.zella_hide_phone_numbers(c.summary), 'transcript', public.zella_hide_phone_numbers(c.transcript), 'recording_url'"],
   ["'error', left(t.error, 160),", "'error', left(public.zella_hide_phone_numbers(t.error), 160),"],
   ["'due_at', k.due_at, 'outcome', k.outcome)", "'due_at', k.due_at, 'outcome', public.zella_hide_phone_numbers(k.outcome))"]
  ]
 },
 {
  "fn": "public.zella_aiphone_call_search(uuid,text,text,timestamp with time zone,timestamp with time zone,text,integer,integer)",
  "known": ["c3628df2cc0bbc0c4485d47786343451"],
  "edits": [
   ["'caller', case when x.caller is null then null else '…' || right(regexp_replace(x.caller, '\\D', '', 'g'), 4) end)",
    "'caller', null::text, 'caller_withheld', nullif(x.caller, '') is null)   /* D-292 */"],
   ["'failure_reason', x.failure_reason,", "'failure_reason', public.zella_hide_phone_numbers(x.failure_reason),"]
  ]
 },
 {
  "fn": "public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)",
  "known": ["c24262336af3803fcb64c29fd5a6ed4e"],
  "edits": [
   ["'to', public.zella_admin_mask(g.to_number), 'from', public.zella_admin_mask(g.from_number), 'kind', g.kind,\n          'provider_id', g.external_message_id, 'conversation_id', g.conversation_id, 'sent_at', g.sent_at, 'delivered_at', g.delivered_at,\n          'error', left(coalesce(g.metadata ->> 'error', g.metadata ->> 'failure_reason'), 160))",
    "'to', case when g.direction = 'inbound' then public.zella_admin_mask(g.to_number) end, 'from', case when g.direction = 'outbound' then public.zella_admin_mask(g.from_number) end, 'kind', g.kind,   /* D-292 */\n          'provider_id', g.external_message_id, 'conversation_id', g.conversation_id, 'sent_at', g.sent_at, 'delivered_at', g.delivered_at,\n          'error', left(public.zella_hide_phone_numbers(coalesce(g.metadata ->> 'error', g.metadata ->> 'failure_reason')), 160))"],
   ["'subject', left(g.subject, 120),", "'subject', left(public.zella_hide_phone_numbers(g.subject), 120),"],
   ["order by ev.created_at desc limit 1),\n          'error', left(coalesce(g.metadata ->> 'error', g.metadata ->> 'failure_reason'), 160))",
    "order by ev.created_at desc limit 1),\n          'error', left(public.zella_hide_phone_numbers(coalesce(g.metadata ->> 'error', g.metadata ->> 'failure_reason')), 160))"]
  ]
 },
 {
  "fn": "public.zella_admin_message_detail(text,uuid,boolean)",
  "known": ["cab55531a0d6e395d60a19393008930b"],
  "edits": [
   ["'to', public.zella_admin_mask(s.to_number), 'from', public.zella_admin_mask(s.from_number),",
    "'to', case when s.direction = 'inbound' then public.zella_admin_mask(s.to_number) end, 'from', case when s.direction = 'outbound' then public.zella_admin_mask(s.from_number) end,   /* D-292 */"],
   ["'meta', s.metadata - 'body' - 'text'),", "'meta', public.zella_hide_phone_numbers_json(s.metadata - 'body' - 'text')),"],
   ["jsonb_build_object('body', public.zella_mask_booking_codes(s.message_body))",
    "jsonb_build_object('body', public.zella_hide_phone_numbers(public.zella_mask_booking_codes(s.message_body)))"],
   ["'subject', public.zella_mask_booking_codes(e.subject),", "'subject', public.zella_hide_phone_numbers(public.zella_mask_booking_codes(e.subject)),"],
   ["'meta', e.metadata - 'body' - 'text' - 'html' - 'body_text' - 'body_html'),",
    "'meta', public.zella_hide_phone_numbers_json(e.metadata - 'body' - 'text' - 'html' - 'body_text' - 'body_html')),"],
   ["jsonb_build_object('body', public.zella_mask_booking_codes(e.body_text))",
    "jsonb_build_object('body', public.zella_hide_phone_numbers(public.zella_mask_booking_codes(e.body_text)))"]
  ]
 }
]$j$;
  e jsonb; x jsonb; f regprocedure; d text; m text; r public.zella_admin_no_caller_numbers_record; n int;
begin
  for e in select * from jsonb_array_elements(patches) loop
    f := to_regprocedure(e ->> 'fn');
    if f is null then raise exception 'VERSION_MISMATCH: % is missing; nothing was changed', e ->> 'fn'; end if;
    d := pg_get_functiondef(f); m := md5(d);
    select * into r from public.zella_admin_no_caller_numbers_record where name = e ->> 'fn';
    if found then   -- this file's version already: a second run changes nothing
      if m = r.after_md5 then continue; end if;
      raise exception 'VERSION_MISMATCH: % changed after this file was applied; nothing was changed', e ->> 'fn';
    end if;
    if not m in (select jsonb_array_elements_text(e -> 'known')) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%); nothing was changed', e ->> 'fn', m;
    end if;
    for x in select * from jsonb_array_elements(e -> 'edits') loop
      n := (length(d) - length(replace(d, x ->> 0, ''))) / length(x ->> 0);
      if n <> 1 then raise exception 'VERSION_MISMATCH: % holds the code to change % times, not once; nothing was changed', e ->> 'fn', n; end if;
      d := replace(d, x ->> 0, x ->> 1);
      if (length(d) - length(replace(d, x ->> 1, ''))) / length(x ->> 1) <> 1 then
        raise exception 'VERSION_MISMATCH: % would hold the new code more than once; nothing was changed', e ->> 'fn';
      end if;
    end loop;
    execute d;   -- same signature: the grants stay as they are
    insert into public.zella_admin_no_caller_numbers_record (name, before_md5, after_md5, edits)
    values (e ->> 'fn', m, md5(pg_get_functiondef(f)), e -> 'edits');
  end loop;
end $patch$;

commit;
