-- Zella Voice: text pumping guard (owner decision D8, 1 Dec 2026; docs/admin/ADMIN_GAPS.md #29; COM-13, CST-1,
-- VEN-4, AUT-4, AUT-5). Texts to one number range pause automatically after a burst, with an alert, and only a person
-- lifts the pause.
-- A range is a destination's country code plus its first 6 national digits (in the US: +1, area code and exchange,
-- e.g. +1555555 for +15555550100), the block that SMS pumping fraud targets.
-- Now:
--   - sms_range_counters: live texts handed towards the provider per range and minute (platform data, no business
--     and no phone number beyond the range; row security on, server only). Rows older than a day are removed as new
--     ones come in.
--   - sms_range_holds: a pause per range (held or lifted), when it tripped, how many texts were in the window, and who
--     lifted it, when and why (row security on, server only; read and lifted through the admin functions below).
--   - zella_sms_range(p_phone): the range of a number (+E.164, or 10 US digits).
--   - zella_sms_range_check(p_to): server only, at the dispatch boundary. Locks the range, answers "held" when it is
--     paused; when this text would be one more than the limit (platform setting sms_range_burst_limit, default 20)
--     within the window (sms_range_burst_minutes, default 10; counted per minute, the oldest minute in full), it pauses
--     the range and raises an urgent platform alert (sms_range_paused); otherwise it counts this text.
--   - zella_log_outbound_sms: after the sender check of sql/zella_texting_sender.sql, a live text to a paused range
--     is not logged and not sent: its claimed reminder or task is held (back to pending in 15 minutes, its attempt
--     given back, reason "held: texting_range_paused"), and the answer is {duplicate: true, status: 'held'} so that
--     every version of the n8n worker stops without sending. Held texts are retried every 15 minutes and go once the
--     range is lifted (a reminder is never sent after its appointment: the claim skips it as before). Calls with one
--     dedupe key run one at a time, so a text that was not new is never counted; a failed text requeued goes through
--     the same checks and records the sender it now goes from.
--   - zella_admin_sms_range_holds(p_status, p_limit, p_offset): businesses.view, a page at a time (at most 200), each
--     hold with how many texts are waiting on it.
--   - zella_admin_lift_sms_range_hold(p_hold_id, p_reason): comms.manage, a reason, audited (comms.sms_range_lifted);
--     resolves the alert and clears the range's counts under the range lock, so only texts after the lift count
--     towards the next burst (those in the lift's own minute too).
-- Dry runs are never counted or held (nothing is sent). Texts to a business's own team (zella_claim_staff_sms) are
-- not counted: they go to members' own phones and are capped at 5 an hour per business.
-- Who can do what after it: the server runs the check and the log; platform admins read and lift as above; nobody
-- else reads or writes either table.
-- Guarded: zella_log_outbound_sms must be sql/zella_texting_sender.sql's version (archived for the rollback) or this
-- file's; new functions absent or this file's. Owner decision D-258 (7 Dec 2026): #727 (sql/zella_sms_stop_line.sql)
-- goes first, so it may also be #727's on the sender's (e0da1b39); exact pairs, it becomes 4e198fda, exactly what #727's
-- edit makes of this file's own version (made by exact edits, checked), so the log keeps the stop line whole. #727 is
-- applied and lists only this file's earlier versions, so on this file's own version (2c1420a6) it refuses: #727 first.
-- The work envelope (owner ruling on #736, Option A; TEN-13, F-06): the follow-up and reminder workers put the claim
-- token in p_meta; zella_log_outbound_sms removes it before anything is stored, logged or returned, and
-- zella_text_item_finish (the sender's 0b4ae294, archived, becomes 540b2de1) holds or skips an enveloped item only with
-- its token (CLAIM_LOST otherwise, nothing changed), and any item only when it is the text's customer's (the log passes
-- its own p_customer_id; review of #736); the service role loses execute on it (only the log calls it).
-- Otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Needs the owner's approval before it is applied, after sql/zella_texting_sender.sql.
-- Verify: select count(*) from public.sms_range_holds where status = 'held';
-- Rollback: sql/rollback/zella_texting_range_guard_rollback.sql. Tests: tests/texting_sender/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"), as the texting sender does:
-- read committed, then the project's schema change lock, before the version check; every lock after it waits at most
-- 5 seconds, so a busy table makes the file fail, changing nothing, to be run again when quiet (reviews of #736)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '5s';

do $$
declare f record; d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_text_item_finish(uuid,jsonb,boolean,text)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_resolve_platform_alerts(text,uuid,text,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_texting_sender.sql first)';
  end if;
  d := pg_get_functiondef('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'::regprocedure);
  -- exact pairs (owner decision D-258, 7 Dec 2026): sql/zella_texting_sender.sql's version d4822732 becomes 2c1420a6, and
  -- #727's on it (sql/zella_sms_stop_line.sql, e0da1b39) becomes 4e198fda, exactly what #727's edit makes of this file's own
  -- version, so the log's stop line fit stays; either found version is archived for the rollback
  if md5(d) in ('d4822732a8572cb7b921278f3398c90f', 'e0da1b39d78d6334df92c52c1cdb7467') then
    -- an archived copy already there must be exactly the version found: its stored checksum and that of its own text
    -- (CodeAnt on #736; as #731, #732 and #733 check)
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_texting_range_guard'
                 and a.signature = 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'
                 and (a.definition_md5 <> md5(d) or md5(a.definition) <> a.definition_md5)) then
      raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of zella_log_outbound_sms for this file; nothing changed';
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_texting_range_guard', 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', d, md5(d))
    on conflict (migration, signature) do nothing;
  elsif md5(d) not in ('2c1420a632b7aa6dfbfcf8377bb789fb', '4e198fda7b1958308d41b112b535013d') then
    raise exception 'VERSION_MISMATCH: zella_log_outbound_sms is not a version this file was written for';
  -- already this file's (a re-run): its archived original must be there, whole and the exact pair of the version found
  -- (2c1420a6 from d4822732, 4e198fda from e0da1b39), as the rollback requires; otherwise nothing changes
  elsif not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_texting_range_guard'
                      and a.signature = 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'
                      and md5(a.definition) = a.definition_md5
                      and a.definition_md5 = case md5(d) when '2c1420a632b7aa6dfbfcf8377bb789fb' then 'd4822732a8572cb7b921278f3398c90f'
                                                         else 'e0da1b39d78d6334df92c52c1cdb7467' end) then
    raise exception 'VERSION_MISMATCH: zella_log_outbound_sms is this file''s version but its archived original is missing or changed; nothing changed';
  end if;
  -- the work envelope (owner ruling on #736, Option A): zella_text_item_finish, sql/zella_texting_sender.sql's version
  -- 0b4ae294 (archived for the rollback), becomes 540b2de1; already that: kept; anything else: VERSION_MISMATCH
  d := pg_get_functiondef('public.zella_text_item_finish(uuid,jsonb,boolean,text)'::regprocedure);
  if md5(d) = '0b4ae2948a8595d31741dc8d467c844e' then
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_texting_range_guard'
                 and a.signature = 'public.zella_text_item_finish(uuid,jsonb,boolean,text)'
                 and (a.definition_md5 <> md5(d) or md5(a.definition) <> a.definition_md5)) then
      raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of zella_text_item_finish for this file; nothing changed';
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_texting_range_guard', 'public.zella_text_item_finish(uuid,jsonb,boolean,text)', d, md5(d))
    on conflict (migration, signature) do nothing;
  elsif md5(d) <> '540b2de14627f7695588a478ce825bee' then
    raise exception 'VERSION_MISMATCH: zella_text_item_finish is not a version this file was written for';
  -- already this file's: its archived original (the sender's 0b4ae294) must be there and whole, as above
  elsif not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_texting_range_guard'
                      and a.signature = 'public.zella_text_item_finish(uuid,jsonb,boolean,text)'
                      and md5(a.definition) = a.definition_md5 and a.definition_md5 = '0b4ae2948a8595d31741dc8d467c844e') then
    raise exception 'VERSION_MISMATCH: zella_text_item_finish is this file''s version but its archived original is missing or changed; nothing changed';
  end if;
  for f in select * from (values
      ('public.zella_sms_range(text)', '460b52e9a7ce4ae7b2713070bd14b670'),
      ('public.zella_sms_range_check(text)', '836cffc686f48b515ef904ac0a8b1418'),
      ('public.zella_admin_sms_range_holds(text,integer,integer)', '32a14aa53ca62162d9e82c290450cc46'),
      ('public.zella_admin_lift_sms_range_hold(uuid,text)', '4a72734f601d7d28790a6b264bf8e9d1')) v(sig, mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
end $$;

-- owner decision D-258: on #727's version (e0da1b39) this file's change is made by exact edits (the same change as its
-- full version below: the range check after the sender check), kept aside and put in place after the full version, then
-- checked (4e198fda), all in this one transaction; already this file's result on #727's: kept as it is
create temp table zella_texting_range_guard_keep (sig text primary key, def text not null, want text not null) on commit drop;
do $$
declare s constant text := 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'; d text; e jsonb;
  edits constant jsonb := jsonb_build_array(
         jsonb_build_array($o1$declare r public.sms_messages; v_sender jsonb; v_why text;
$o1$::text, $n1$declare r public.sms_messages; v_sender jsonb; v_why text; v_guard jsonb;
  /* zella_texting_range_guard: the work envelope's claim token rides in p_meta for zella_text_item_finish only, never stored */
  v_meta jsonb := coalesce(p_meta, '{}'::jsonb) - 'claim_token';
$n1$::text),
         jsonb_build_array($o3$          coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('dedupe_key', p_dedupe_key))
$o3$::text, $n3$          v_meta || jsonb_build_object('dedupe_key', p_dedupe_key))
$n3$::text),
         jsonb_build_array($o4$        perform public.zella_text_item_finish(p_business_id, p_meta, false, v_why);
$o4$::text, $n4$        perform public.zella_text_item_finish(p_business_id, p_meta || jsonb_build_object('customer_id', p_customer_id), false, v_why);
$n4$::text),
         jsonb_build_array($o2$      end if;
    end if;
$o2$::text, $n2$      end if;
      /* zella_texting_range_guard: a paused number range holds the text (D8) */
      v_guard := public.zella_sms_range_check(p_to);
      if (v_guard ->> 'held')::boolean then
        perform public.zella_text_item_finish(p_business_id, p_meta || jsonb_build_object('customer_id', p_customer_id), true, 'texting_range_paused');
        return jsonb_build_object('id', null, 'duplicate', true, 'status', 'held', 'held', true, 'reason', 'texting_range_paused');
      end if;
    end if;
$n2$::text));
begin
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = '4e198fda7b1958308d41b112b535013d' then
    insert into zella_texting_range_guard_keep values (s, d, md5(d));
  elsif md5(d) = 'e0da1b39d78d6334df92c52c1cdb7467' then
    for e in select * from jsonb_array_elements(edits) loop
      if (length(d) - length(replace(d, e ->> 0, ''))) / length(e ->> 0) <> 1 then
        raise exception 'VERSION_MISMATCH: % does not have a part this file changes exactly once', s;
      end if;
      d := replace(d, e ->> 0, e ->> 1);
    end loop;
    if md5(d) <> '4e198fda7b1958308d41b112b535013d' then raise exception 'VERSION_MISMATCH: % would not become this file''s version; nothing changed', s; end if;
    insert into zella_texting_range_guard_keep values (s, d, md5(d));
  end if;
end $$;

create table if not exists public.sms_range_counters (
  range_prefix text not null check (range_prefix ~ '^\+[0-9]{4,8}$'),
  bucket timestamptz not null,
  texts integer not null default 0 check (texts >= 0),
  primary key (range_prefix, bucket)
);
create index if not exists sms_range_counters_bucket on public.sms_range_counters (bucket);
comment on table public.sms_range_counters is 'Zella Voice: live texts per number range and minute (pumping guard D8). Platform data. sql/zella_texting_range_guard.sql';

create table if not exists public.sms_range_holds (
  id uuid primary key default gen_random_uuid(),
  range_prefix text not null check (range_prefix ~ '^\+[0-9]{4,8}$'),
  status text not null default 'held' check (status in ('held', 'lifted')),
  texts_in_window integer not null default 0,
  window_minutes integer not null default 10,
  tripped_at timestamptz not null default now(),
  lifted_at timestamptz,
  lifted_by uuid,
  lift_reason text check (lift_reason is null or length(lift_reason) <= 300),
  constraint sms_range_holds_lifted check (status <> 'lifted' or (lifted_at is not null and lift_reason is not null))
);
create unique index if not exists sms_range_holds_one_held on public.sms_range_holds (range_prefix) where status = 'held';
create index if not exists sms_range_holds_range on public.sms_range_holds (range_prefix, lifted_at desc);
create index if not exists sms_range_holds_status on public.sms_range_holds (status, tripped_at desc);
comment on table public.sms_range_holds is 'Zella Voice: number ranges whose texts are paused (pumping guard D8); lifted only by a person. sql/zella_texting_range_guard.sql';

alter table public.sms_range_counters enable row level security;
alter table public.sms_range_holds enable row level security;
-- the two step sign in rule (sql/zella_mfa_enforcement.sql's restrictive zella_mfa_required, the form
-- sql/zella_mfa_policy_gap.sql uses) on the new tables, as on every other table with row security (TEN-2, SEC-17).
-- Restrictive: it grants nothing. Dropped with a table the rollback drops; kept on a table it keeps.
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'sms_range_counters' and policyname = 'zella_mfa_required') then
    execute 'create policy zella_mfa_required on public.sms_range_counters as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))';
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'sms_range_holds' and policyname = 'zella_mfa_required') then
    execute 'create policy zella_mfa_required on public.sms_range_holds as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))';
  end if;
end $$;
revoke all on table public.sms_range_counters from public, anon, authenticated;
revoke all on table public.sms_range_holds from public, anon, authenticated;
grant select, insert, update, delete on table public.sms_range_counters to service_role;
grant select, insert, update, delete on table public.sms_range_holds to service_role;

create or replace function public.zella_sms_range(p_phone text) returns text
language plpgsql immutable set search_path to 'public' as $function$
declare d text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if coalesce(p_phone, '') not like '+%' and length(d) = 10 then d := '1' || d; end if;
  if length(d) = 11 and left(d, 1) = '1' then return '+' || left(d, 7); end if;   -- +1, area code, exchange
  if coalesce(p_phone, '') like '+%' and length(d) between 8 and 15 then return '+' || left(d, 7); end if;
  return null;
end $function$;

create or replace function public.zella_sms_range_check(p_to text) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_range text := public.zella_sms_range(p_to);
  v_limit integer := greatest(1, least(coalesce((public.zella_setting('sms_range_burst_limit', '20'::jsonb) #>> '{}')::integer, 20), 10000));
  v_minutes integer := greatest(1, least(coalesce((public.zella_setting('sms_range_burst_minutes', '10'::jsonb) #>> '{}')::integer, 10), 1440));
  v_n integer; v_hold uuid;
begin
  if v_range is null then return jsonb_build_object('held', false, 'range', null); end if;
  perform pg_advisory_xact_lock(hashtext('zella_sms_range:' || v_range));
  select id into v_hold from sms_range_holds where range_prefix = v_range and status = 'held';
  if v_hold is not null then return jsonb_build_object('held', true, 'range', v_range, 'hold_id', v_hold, 'tripped', false); end if;
  -- every minute that overlaps the window counts in full (a lift clears the range's counts)
  select coalesce(sum(texts), 0) into v_n from sms_range_counters
   where range_prefix = v_range and bucket >= date_trunc('minute', now() - make_interval(mins => v_minutes));
  if v_n >= v_limit then
    insert into sms_range_holds (range_prefix, texts_in_window, window_minutes) values (v_range, v_n, v_minutes) returning id into v_hold;
    perform public.zella_platform_alert('sms_range_paused', 'Texts to a number range paused',
      'More than ' || v_limit || ' texts to ' || v_range || '… within ' || v_minutes || ' minutes. Texts to this range are held until a person lifts the pause (Messaging).',
      'urgent', null, v_range, jsonb_build_object('range', v_range, 'texts', v_n, 'window_minutes', v_minutes, 'hold_id', v_hold));
    return jsonb_build_object('held', true, 'range', v_range, 'hold_id', v_hold, 'tripped', true);
  end if;
  insert into sms_range_counters (range_prefix, bucket, texts) values (v_range, date_trunc('minute', now()), 1)
  on conflict (range_prefix, bucket) do update set texts = sms_range_counters.texts + 1;
  delete from sms_range_counters where ctid in (select ctid from sms_range_counters where bucket < now() - interval '1 day' limit 100);
  return jsonb_build_object('held', false, 'range', v_range, 'texts', v_n + 1);
end $function$;

-- finish one claimed text item of this business (sql/zella_texting_sender.sql's, with the work envelope; owner ruling on
-- #736, Option A; TEN-13, F-06): an item claimed with an envelope is held or skipped only with its claim token (from
-- p_meta, where the n8n worker puts it), checked as its enveloped completion checks it (zella_complete_followup_task,
-- zella_complete_reminder); the claim is cleared first, as the table's owner, then the item is finished. No token or a
-- wrong one: CLAIM_LOST, nothing changed (the log still holds or refuses the text, so nothing is sent). An item claimed
-- without an envelope is finished as before. Only an item of p_business_id and of the text's customer (p_meta's
-- customer_id, set by the log from its p_customer_id), in its claimed state, is ever touched.
create or replace function public.zella_text_item_finish(p_business_id uuid, p_meta jsonb, p_hold boolean, p_reason text) returns text
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_uuid constant text := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
  v_reason text := coalesce(nullif(trim(p_reason), ''), 'skipped');
  v_token text := p_meta ->> 'claim_token';
  -- the text's customer, which the log adds to p_meta from its own p_customer_id (over any the worker sent): an item is
  -- touched only when it is that customer's, so a right token never holds or skips an item through an unrelated text
  -- of the same business (tenant hardening, review of #736; TEN-13); no customer: no item
  v_customer uuid := case when coalesce(p_meta ->> 'customer_id', '') ~ v_uuid then (p_meta ->> 'customer_id')::uuid end;
  v_id uuid; v_hash text;
begin
  if coalesce(p_meta ->> 'reminder_id', '') ~ v_uuid then
    v_id := (p_meta ->> 'reminder_id')::uuid;
    select to_jsonb(a) ->> 'claim_token_hash' into v_hash from appointment_reminders a
     where a.id = v_id and a.business_id = p_business_id and a.customer_id = v_customer and a.status = 'sending' for update;
    if not found then return 'none'; end if;
    if v_hash is not null then
      if v_token is null or v_hash <> encode(sha256(convert_to(v_token, 'UTF8')), 'hex') then return 'CLAIM_LOST'; end if;
      execute 'update public.appointment_reminders set claim_token_hash = null where id = $1' using v_id;
    end if;
    if p_hold then
      update appointment_reminders set status = 'pending', due_at = now() + interval '15 minutes', attempts = greatest(attempts - 1, 0),
             error = left('held: ' || v_reason, 300)
       where id = v_id and business_id = p_business_id and customer_id = v_customer and status = 'sending';
    else
      update appointment_reminders set status = 'skipped', error = left(v_reason, 300)
       where id = v_id and business_id = p_business_id and customer_id = v_customer and status = 'sending';
    end if;
  elsif coalesce(p_meta ->> 'task_id', '') ~ v_uuid then
    v_id := (p_meta ->> 'task_id')::uuid;
    select to_jsonb(t) ->> 'claim_token_hash' into v_hash from followup_tasks t
     where t.id = v_id and t.business_id = p_business_id and t.customer_id = v_customer and t.status = 'in_progress' for update;
    if not found then return 'none'; end if;
    if v_hash is not null then
      if v_token is null or v_hash <> encode(sha256(convert_to(v_token, 'UTF8')), 'hex') then return 'CLAIM_LOST'; end if;
      execute 'update public.followup_tasks set claim_token_hash = null, claim_expires_at = null where id = $1' using v_id;
    end if;
    if p_hold then
      update followup_tasks set status = 'pending', due_at = now() + interval '15 minutes', attempts = greatest(attempts - 1, 0),
             outcome = left('held: ' || v_reason, 100), claimed_at = null, updated_at = now()
       where id = v_id and business_id = p_business_id and customer_id = v_customer and status = 'in_progress';
    else
      update followup_tasks set status = 'skipped', outcome = left(v_reason, 100), completed_at = now(), updated_at = now()
       where id = v_id and business_id = p_business_id and customer_id = v_customer and status = 'in_progress';
    end if;
  else
    return 'none';
  end if;
  if not found then return 'none'; end if;
  return case when p_hold then 'held' else 'skipped' end;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_log_outbound_sms(p_business_id uuid, p_customer_id uuid, p_to text, p_from text, p_body text, p_dedupe_key text, p_status text DEFAULT 'queued'::text, p_meta jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.sms_messages; v_sender jsonb; v_why text; v_guard jsonb;
  /* zella_texting_range_guard: the work envelope's claim token rides in p_meta for zella_text_item_finish only, never stored */
  v_meta jsonb := coalesce(p_meta, '{}'::jsonb) - 'claim_token';
begin
  if p_dedupe_key is null or length(p_dedupe_key) < 8 then raise exception 'INVALID_DEDUPE_KEY'; end if;
  if p_status not in ('queued', 'dry_run', 'blocked') then raise exception 'INVALID_STATUS'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'INVALID_BUSINESS'; end if;
  if p_customer_id is not null and not exists (select 1 from public.customers where id = p_customer_id and business_id = p_business_id) then
    raise exception 'TENANT_MISMATCH';
  end if;
  /* one call per text at a time: a second call with the same key waits for the first and is answered as its duplicate */
  perform pg_advisory_xact_lock(hashtextextended('zella_sms_dedupe:' || p_business_id::text || ':' || p_dedupe_key, 0));
  /* zella_texting_sender: the dispatch boundary. A live text goes only from the business's own, registered number. */
  if p_status = 'queued' then
    /* locked: a failure recorded meanwhile can't requeue it past the checks below */
    select * into r from public.sms_messages where business_id = p_business_id and metadata ->> 'dedupe_key' = p_dedupe_key for update;
    if r.id is null or r.status = 'failed' then
      v_sender := public.zella_text_sender(p_business_id);
      v_why := coalesce(v_sender ->> 'reason', case when p_from is distinct from v_sender ->> 'from' then 'sender_not_business_number' end);
      if v_why is not null then
        perform public.zella_text_item_finish(p_business_id, p_meta || jsonb_build_object('customer_id', p_customer_id), false, v_why);
        return jsonb_build_object('id', null, 'duplicate', true, 'status', 'blocked', 'reason', v_why);
      end if;
      /* zella_texting_range_guard: a paused number range holds the text (D8) */
      v_guard := public.zella_sms_range_check(p_to);
      if (v_guard ->> 'held')::boolean then
        perform public.zella_text_item_finish(p_business_id, p_meta || jsonb_build_object('customer_id', p_customer_id), true, 'texting_range_paused');
        return jsonb_build_object('id', null, 'duplicate', true, 'status', 'held', 'held', true, 'reason', 'texting_range_paused');
      end if;
    end if;
    r := null;
  end if;
  insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, metadata)
  values (p_business_id, p_customer_id, 'outbound', p_status, nullif(p_from, ''), p_to, left(p_body, 1600),
          v_meta || jsonb_build_object('dedupe_key', p_dedupe_key))
  on conflict (business_id, (metadata ->> 'dedupe_key')) where metadata ->> 'dedupe_key' is not null do nothing
  returning * into r;
  if r.id is not null then return jsonb_build_object('id', r.id, 'duplicate', false, 'status', r.status); end if;

  select * into r from public.sms_messages where business_id = p_business_id and metadata ->> 'dedupe_key' = p_dedupe_key;
  if r.status = 'failed' and p_status = 'queued' then
    update public.sms_messages set status = 'queued', from_number = nullif(p_from, ''), updated_at = now() where id = r.id;
    return jsonb_build_object('id', r.id, 'duplicate', false, 'status', 'queued');
  end if;
  return jsonb_build_object('id', r.id, 'duplicate', true, 'status', r.status);
end $function$;

create or replace function public.zella_admin_sms_range_holds(p_status text default 'held', p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $function$
declare v_limit integer := greatest(1, least(coalesce(p_limit, 50), 200)); v_offset integer := greatest(0, coalesce(p_offset, 0)); v_out jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  if p_status is not null and p_status not in ('held', 'lifted') then raise exception 'INVALID_STATUS'; end if;
  select jsonb_build_object('total', (select count(*) from sms_range_holds where p_status is null or status = p_status), 'limit', v_limit, 'offset', v_offset,
    'items', coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'range', h.range_prefix, 'status', h.status, 'texts_in_window', h.texts_in_window,
        'window_minutes', h.window_minutes, 'tripped_at', h.tripped_at, 'lifted_at', h.lifted_at, 'lift_reason', h.lift_reason,
        'waiting', case when h.status = 'held' then
          (select count(*) from appointment_reminders a join customers c on c.id = a.customer_id
            where a.status = 'pending' and a.error = 'held: texting_range_paused' and public.zella_sms_range(c.phone) = h.range_prefix)
          + (select count(*) from followup_tasks t join customers c on c.id = t.customer_id
            where t.status = 'pending' and t.outcome = 'held: texting_range_paused' and public.zella_sms_range(c.phone) = h.range_prefix) end)
      order by h.tripped_at desc, h.id), '[]'::jsonb))
    into v_out
    from (select * from sms_range_holds where p_status is null or status = p_status order by tripped_at desc, id limit v_limit offset v_offset) h;
  return v_out;
end $function$;

create or replace function public.zella_admin_lift_sms_range_hold(p_hold_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_uid uuid := public.zella_admin_require('comms.manage');
  v_reason text := public.zella_admin_reason(p_reason);
  o public.sms_range_holds; n public.sms_range_holds;
begin
  select * into o from sms_range_holds where id = p_hold_id;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtext('zella_sms_range:' || o.range_prefix));   -- the lock zella_sms_range_check takes
  select * into o from sms_range_holds where id = p_hold_id for update;
  if o.status <> 'held' then raise exception 'NOT_HELD'; end if;
  update sms_range_holds set status = 'lifted', lifted_at = now(), lifted_by = v_uid, lift_reason = v_reason where id = p_hold_id returning * into n;
  delete from sms_range_counters where range_prefix = n.range_prefix;   -- only texts after the lift count
  perform public.zella_admin_audit('comms.sms_range_lifted', 'sms_range_hold', n.id, null, to_jsonb(o), to_jsonb(n));
  perform public.zella_resolve_platform_alerts('sms_range_paused', null, n.range_prefix, 'Lifted: ' || v_reason);
  return jsonb_build_object('id', n.id, 'range', n.range_prefix, 'status', n.status, 'lifted_at', n.lifted_at);
end $function$;

revoke all on function public.zella_sms_range(text) from public, anon, authenticated;
revoke all on function public.zella_sms_range_check(text) from public, anon, authenticated;
revoke all on function public.zella_log_outbound_sms(uuid, uuid, text, text, text, text, text, jsonb) from public, anon, authenticated;
-- server only through the log (owner ruling on #736): no worker, edge function or app calls it directly (repository
-- searched, 7 Dec 2026), so the service role loses it too; the rollback grants it back
revoke all on function public.zella_text_item_finish(uuid, jsonb, boolean, text) from public, anon, authenticated, service_role;
revoke all on function public.zella_admin_sms_range_holds(text, integer, integer) from public, anon;
revoke all on function public.zella_admin_lift_sms_range_hold(uuid, text) from public, anon;
grant execute on function public.zella_sms_range(text) to service_role;
grant execute on function public.zella_sms_range_check(text) to service_role;
grant execute on function public.zella_log_outbound_sms(uuid, uuid, text, text, text, text, text, jsonb) to service_role;
grant execute on function public.zella_admin_sms_range_holds(text, integer, integer) to authenticated, service_role;
grant execute on function public.zella_admin_lift_sms_range_hold(uuid, text) to authenticated, service_role;

do $$   -- owner decision D-258: the version kept aside above goes in place of the full version, checked (grants are kept)
declare r record;
begin
  if md5(pg_get_functiondef('public.zella_text_item_finish(uuid,jsonb,boolean,text)'::regprocedure)) <> '540b2de14627f7695588a478ce825bee' then
    raise exception 'VERSION_MISMATCH: zella_text_item_finish did not become this file''s version; nothing changed';
  end if;
  for r in select * from zella_texting_range_guard_keep loop
    execute r.def;
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.want then
      raise exception 'VERSION_MISMATCH: % did not become this file''s version; nothing changed', r.sig;
    end if;
  end loop;
end $$;

commit;
