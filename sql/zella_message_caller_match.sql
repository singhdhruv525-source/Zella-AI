-- Zella Voice: a phone message is linked to an existing customer only on a real match (owner decision D-128,
-- 5 Dec 2026; TEN-11, NN-6, AI-5, SEC-21).
-- WHY (CodeAnt review of PR #262): take_message (zella_ai_voice, action 'message') linked the message and its callback
-- to whichever customer had the callback number the caller gave. Anyone who knows a customer's number could put a
-- message, and a callback task, on that customer's page.
-- WHAT: one block of zella_ai_voice's message action now asks zella_message_customer(business, caller ID, number
-- given, name given), a new server only function, instead of matching the number alone:
--   - a caller recognized by caller ID (the caller ID matches exactly one customer) who gives their own number, or no
--     number, is linked to that customer as before (D-128 1a);
--   - otherwise the number given must match exactly one customer AND the name given must be that customer's full name
--     (first and last both on file and both said; case, accents and spaces ignored; D-128 2a);
--   - the number matches a customer but the name doesn't (or isn't given): a new lead (source 'phone message') with
--     the name the caller said is created, flagged in duplicate review against that customer, with a task, for staff to
--     link or merge (D-128 5a). The message and callback go to the new lead. The number given is kept in the lead's
--     notes, the review and the callback, never in its phone field, so the customer whose number it is still matches
--     alone, by caller ID too (owner, 5 Dec 2026);
--   - the number matches nobody, or several customers: unlinked, as before.
--   The tool's answer is the same in every case, so the caller learns nothing about the customer (AI-5, SEC-21). The
--   match is made here, never by the model. Booking details and confirmation codes are not matched yet: take_message
--   has no fields for them; adding those is a later step that needs the owner's approval and the AI evaluation set
--   (D-128 6a). In that step a matching booking confirmation code counts as a detail (the owner's key proof), as do a
--   booking's date or service, and its time only together with its date, for bookings not cancelled that are upcoming
--   or from the last 90 days (D-128 3a, 4a). Nothing else in zella_ai_voice changes.
-- WHO CAN DO WHAT AFTER: unchanged; zella_ai_voice stays service role only, and the new function is callable by nobody
-- but the database owner (revoked from public, anon, authenticated and service_role).
-- VERSION GUARD (DB-3): zella_ai_voice must be production's (923639e65151324cdeb431e26367fea1), PR #235's
-- (sql/zella_tool_policy_shared.sql, d1b0fa83bce646e586692ad4d95a442b) or sql/zella_emergency_alert_email.sql's
-- (1e2176ba3a7f0d4f1b6fcadeba49e341), each becoming this file's edit of it (see v_versions below); the new function
-- absent or this file's. Anything else stops with VERSION_MISMATCH. The original is kept in zella_function_archive.
-- Safe to run twice (DB-2). Run at read committed under the zella_schema_change lock.
-- VERIFY: tests/message_caller_match/run.sh on an isolated database.
-- ROLLBACK: sql/rollback/zella_message_caller_match_rollback.sql (restores the archived definition exactly and drops
-- the new function; leads and duplicate reviews it created stay, they are the business's records).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- original definitions replaced by a migration, kept for its exact rollback; no tenant data
create table if not exists public.zella_function_archive (
  migration text not null,
  signature text not null,
  definition text not null,
  definition_md5 text not null,
  saved_at timestamptz not null default now(),
  primary key (migration, signature)
);
alter table public.zella_function_archive enable row level security;
revoke all on table public.zella_function_archive from public, anon, authenticated;

do $$
declare f regprocedure := to_regprocedure('public.zella_message_customer(uuid,text,text,text)');
begin
  if f is not null and md5(pg_get_functiondef(f)) <> 'aab31acfdb13f07f83ac3ada314f8ea3' then
    raise exception 'VERSION_MISMATCH: zella_message_customer exists and is not this file''s version';
  end if;
end $$;

-- The customer a phone message belongs to (D-128). Server only; called by zella_ai_voice's message action.
create or replace function public.zella_message_customer(p_business_id uuid, p_caller_id text, p_phone text, p_name text)
returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_known uuid; v_cand uuid; v_count integer; v_c record; v_new uuid; v_first text; v_last text;
  -- lower case, accents folded, spaces collapsed (no unaccent extension on this database)
  v_from constant text := 'áàâäãåāéèêëēíìîïīóòôöõøōúùûüūçñýÿ';
  v_to constant text := 'aaaaaaaeeeeeiiiiiooooooouuuuucnyy';
begin
  -- recognized by caller ID: exactly one customer has the number the call came from
  if public.zella_digits(p_caller_id) is not null then
    select count(*), (array_agg(c.id))[1] into v_count, v_known from public.customers c
     where c.business_id = p_business_id and public.zella_digits(c.phone) = public.zella_digits(p_caller_id);
    if v_count <> 1 then v_known := null; end if;
  end if;
  -- they gave their own number (or none, so the caller ID is the number): linked as before (D-128 1a)
  if v_known is not null and public.zella_digits(p_phone) = public.zella_digits(p_caller_id) then
    return v_known;
  end if;

  select count(*), (array_agg(c.id))[1] into v_count, v_cand from public.customers c
   where c.business_id = p_business_id and public.zella_digits(p_phone) is not null
     and public.zella_digits(c.phone) = public.zella_digits(p_phone);
  if v_count = 0 then return null; end if;            -- nobody has that number: unlinked, as before
  if v_count = 1 then
    select first_name, last_name into v_c from public.customers where id = v_cand;
    -- the full name on file, said by the caller (D-128 2a); a customer without both names can't be matched by name
    if nullif(btrim(v_c.first_name), '') is not null and nullif(btrim(v_c.last_name), '') is not null
       and nullif(btrim(p_name), '') is not null
       and translate(lower(regexp_replace(btrim(p_name), '\s+', ' ', 'g')), v_from, v_to)
           = translate(lower(regexp_replace(btrim(v_c.first_name) || ' ' || btrim(v_c.last_name), '\s+', ' ', 'g')), v_from, v_to) then
      return v_cand;
    end if;
  else
    v_cand := null;                                   -- several customers share it: review against none of them
  end if;

  -- the number is on file but nothing else matched: a new lead with what the caller said, for staff (D-128 5a). The
  -- number given is kept in its notes (and the review and the callback), never in its phone field, so the customer
  -- whose number it is still matches alone, by caller ID too (owner, 5 Dec 2026)
  v_first := nullif(split_part(btrim(coalesce(p_name, '')), ' ', 1), '');
  v_last := nullif(btrim(substr(btrim(coalesce(p_name, '')), length(coalesce(v_first, '')) + 1)), '');
  insert into public.customers (business_id, first_name, last_name, source, lead_stage, notes)
  values (p_business_id, left(v_first, 80), left(v_last, 80), 'phone message', 'new',
          'Phone message. Number given: ' || left(btrim(p_phone), 30) || '. Possibly the same person as a customer on file; check the duplicate review.')
  returning id into v_new;
  insert into public.duplicate_reviews (business_id, customer_id, incoming)
  values (p_business_id, v_cand, jsonb_build_object('customer_id', v_new, 'first_name', v_first, 'last_name', v_last,
          'phone', btrim(p_phone), 'source', 'phone message'));
  perform public.zella_create_task(p_business_id, v_new, 'duplicate_review',
    'Possible duplicate: check ' || coalesce(nullif(btrim(p_name), ''), 'a phone message'),
    'A caller left a message with a number already on file, but the other details did not match, so it was saved as a new contact. Link or merge it if it is the same person.',
    'normal', now() + interval '1 day', null, 'ai');
  return v_new;
end $$;
revoke all on function public.zella_message_customer(uuid, text, text, text) from public, anon, authenticated, service_role;

do $$
declare
  s constant text := 'public.zella_ai_voice(text,uuid,text,jsonb)';
  d text; v_new text; v_target text;
  -- each accepted version and this file's edit of it
  v_versions constant jsonb := '{"923639e65151324cdeb431e26367fea1": "bcddacf1889975780264237bab39b70b",
                                 "d1b0fa83bce646e586692ad4d95a442b": "45de27c32c97345278605dbf07e92d16",
                                 "1e2176ba3a7f0d4f1b6fcadeba49e341": "703db07e1c4d1382be2560a00199dd77"}';
  anchor constant text := $old$    begin
      select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_cphone, null) m where m.certainty = 'exact' limit 1;
    exception when others then v_cust := null; end;
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'message',$old$;
  patch constant text := $new$    -- linked only on a real match, checked here (D-128): the caller's own number, or the number and full name
    v_cust := public.zella_message_customer(v_biz, v_call.from_number, v_cphone, v_cname);
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'message',$new$;
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) in (select value #>> '{}' from jsonb_each(v_versions)) then return; end if;   -- already applied
  v_target := v_versions ->> md5(d);
  if v_target is null then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
  end if;
  v_new := replace(d, anchor, patch);
  if v_new = d or md5(v_new) <> v_target then
    raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (md5 %)', s, md5(v_new);
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_message_caller_match', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;
commit;
