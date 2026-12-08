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
--     (first and last both on file and both said; case, accents (any letter that decomposes, plus ø ł đ ħ) and spaces
--     ignored; D-128 2a);
--   - the number matches a customer but the name doesn't (or isn't given): a new lead (source 'phone message') with
--     the name the caller said is created, flagged in duplicate review against that customer, with a task, for staff to
--     link or merge (D-128 5a). The message and callback go to the new lead. The number given is kept in the lead's
--     notes, the review and the callback, never in its phone field, so the customer whose number it is still matches
--     alone, by caller ID too (owner, 5 Dec 2026);
--   - several customers share the number: never linked to any of them; a new lead as above, with one duplicate review
--     against each of them (at most 10), so staff can merge with the right one; a merge closes the lead's other
--     reviews (CodeAnt P2 on #678);
--   - the number matches nobody: unlinked, as before.
--   A live callback already on the number for another customer, or for no customer (zella_create_callback keeps one
--   per number and reason and merges into it), is never rewritten or re-pointed by a message not verified as theirs:
--   no callback is added then; the number already has one (CodeAnt P1 and P2 on #678). The review names the lead as its
--   duplicate_customer_id, the format zella_resolve_duplicate merges (moving the lead's message and callback) and keeps
--   separate (adding nobody); that path of zella_resolve_duplicate now closes the review's tasks too.
--   The tool's answer is the same in every case, so the caller learns nothing about the customer (AI-5, SEC-21). The
--   match is made here, never by the model. Booking details and confirmation codes are not matched yet: take_message
--   has no fields for them; adding those is a later step that needs the owner's approval and the AI evaluation set
--   (D-128 6a). In that step a matching booking confirmation code counts as a detail (the owner's key proof), as do a
--   booking's date or service, and its time only together with its date, for bookings not cancelled that are upcoming
--   or from the last 90 days (D-128 3a, 4a). Nothing else in zella_ai_voice changes.
-- WHO CAN DO WHAT AFTER: unchanged; zella_ai_voice stays service role only, and the new function is callable by nobody
-- but the database owner (revoked from public, anon, authenticated and service_role).
-- VERSION GUARD (DB-3): zella_resolve_duplicate must be production's (4fb68a46448421454f1c1b4482f3b4e1) or this file's
-- (da85e9e8c0192121b255377403b98609); zella_ai_voice must be production's (923639e65151324cdeb431e26367fea1), PR #235's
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
  if f is not null and md5(pg_get_functiondef(f)) <> 'a5303149351791ef979a5895888dbe67' then
    raise exception 'VERSION_MISMATCH: zella_message_customer exists and is not this file''s version';
  end if;
end $$;

-- The customer a phone message belongs to (D-128). Server only; called by zella_ai_voice's message action.
create or replace function public.zella_message_customer(p_business_id uuid, p_caller_id text, p_phone text, p_name text)
returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_known uuid; v_cand uuid; v_count integer; v_c record; v_new uuid; v_first text; v_last text;
  -- lower case, accents removed (every letter is decomposed, NFD, and its accent marks dropped, so Dvořák reads
  -- dvorak), spaces collapsed; then the letters that don't decompose (no unaccent extension on this database)
  v_from constant text := 'øłđħ';
  v_to constant text := 'oldh';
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
       and translate(lower(regexp_replace(regexp_replace(normalize(btrim(p_name), NFD), '[\u0300-\u036f]', '', 'g'), '\s+', ' ', 'g')), v_from, v_to)
           = translate(lower(regexp_replace(regexp_replace(normalize(btrim(v_c.first_name) || ' ' || btrim(v_c.last_name), NFD), '[\u0300-\u036f]', '', 'g'), '\s+', ' ', 'g')), v_from, v_to) then
      return v_cand;
    end if;
  end if;
  -- several customers share it: never linked to any of them; the lead is reviewed against each (below)

  -- the number is on file but nothing else matched: a new lead with what the caller said, for staff (D-128 5a). The
  -- number given is kept in its notes (and the review and the callback), never in its phone field, so the customer
  -- whose number it is still matches alone, by caller ID too (owner, 5 Dec 2026)
  v_first := nullif(split_part(btrim(coalesce(p_name, '')), ' ', 1), '');
  v_last := nullif(btrim(substr(btrim(coalesce(p_name, '')), length(coalesce(v_first, '')) + 1)), '');
  insert into public.customers (business_id, first_name, last_name, source, lead_stage, notes)
  values (p_business_id, left(v_first, 80), left(v_last, 80), 'phone message', 'new',
          'Phone message. Number given: ' || left(btrim(p_phone), 30) || '. Possibly the same person as a customer on file; check the duplicate review.')
  returning id into v_new;
  -- the lead is the review's duplicate (duplicate_customer_id), the format zella_resolve_duplicate merges and keeps
  -- separate without making another customer (CodeAnt on #678). One review against each customer who has the number
  -- (at most 10, oldest first), so staff can merge with the right one when several share it (CodeAnt P2 on #678)
  insert into public.duplicate_reviews (business_id, customer_id, incoming)
  select p_business_id, c.id, jsonb_build_object('duplicate_customer_id', v_new, 'first_name', v_first, 'last_name', v_last,
         'phone', btrim(p_phone), 'source', 'phone message')
    from public.customers c
   where c.business_id = p_business_id and c.id <> v_new and public.zella_digits(c.phone) = public.zella_digits(p_phone)
   order by c.created_at, c.id limit 10;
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
  v_versions constant jsonb := '{"923639e65151324cdeb431e26367fea1": "fa8c14221eccf54a589ad2b1e43dce8f",
                                 "d1b0fa83bce646e586692ad4d95a442b": "6a0e0618bb735d5b4645b212e7261f1f",
                                 "1e2176ba3a7f0d4f1b6fcadeba49e341": "b91f68de5f1669bb2678902c9db448a3"}';
  anchor constant text := $old$    begin
      select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_cphone, null) m where m.certainty = 'exact' limit 1;
    exception when others then v_cust := null; end;
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'message',$old$;
  patch constant text := $new$    -- linked only on a real match, checked here (D-128): the caller's own number, or the number and full name
    v_cust := public.zella_message_customer(v_biz, v_call.from_number, v_cphone, v_cname);
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'message',$new$;
  anchor2 constant text := $old$    perform public.zella_create_callback(v_biz, v_cphone, case when v_is_open then 'requested' else 'after_hours' end, 'normal',
      left(coalesce(v_cname || ': ', '') || v_msg, 500), null, v_cust, v_call.id, null, 'phone_assistant', null);
    return jsonb_build_object('ok', true, 'status', 'message_saved'$old$;
  -- zella_create_callback keeps one live callback per number and reason and merges a new one into it (its upsert),
  -- keeping its customer: a message not verified as that customer's, or one linked to nobody, must never rewrite or
  -- re-point it (CodeAnt P1 and P2s on #678). Checked after the upsert, inside a subtransaction: the upsert holds the
  -- row, so a callback another writer is creating at the same moment is seen once it commits, and a merge into a
  -- callback of another customer (or of nobody) is undone whole, its notification too. The number already has its
  -- callback; the message stays on its own record (and the lead's review task).
  patch2 constant text := $new$    begin
      -- the upsert first, then the check in its own statement: a statement's snapshot is taken when it starts, so a
      -- callback another writer committed while the upsert waited is seen only by the next statement. The setting is
      -- only the hand-off of the callback's id between those two statements (local, and undone with them).
      -- A callback of another customer is never merged into; nor, for a caller linked to nobody, one that was already
      -- there (any callback another transaction created: its created_at differs from this transaction's now(), earlier or
      -- later, since zella_create_callback never sets it). If zella_create_callback links a fresh
      -- callback to a customer by the number alone, that is undone too: the message then has no callback (fail safe).
      perform set_config('zella.message_callback', public.zella_create_callback(v_biz, v_cphone, case when v_is_open then 'requested' else 'after_hours' end, 'normal',
        left(coalesce(v_cname || ': ', '') || v_msg, 500), null, v_cust, v_call.id, null, 'phone_assistant', null)::text, true);
      if exists (select 1 from public.callbacks cb where cb.id = current_setting('zella.message_callback')::uuid
                    and (cb.customer_id is distinct from v_cust or (v_cust is null and cb.created_at <> now()))) then
        raise exception using errcode = 'ZM678', message = 'the number''s callback belongs to another customer';
      end if;
    exception when sqlstate 'ZM678' then null;   -- undone: that callback stays exactly as it was
    end;
    return jsonb_build_object('ok', true, 'status', 'message_saved'$new$;
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) in (select value #>> '{}' from jsonb_each(v_versions)) then return; end if;   -- already applied
  v_target := v_versions ->> md5(d);
  if v_target is null then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
  end if;
  v_new := replace(replace(d, anchor, patch), anchor2, patch2);
  if v_new = d or md5(v_new) <> v_target then
    raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (md5 %)', s, md5(v_new);
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_message_caller_match', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;
-- zella_resolve_duplicate: a review whose duplicate is a customer (duplicate_customer_id, as the phone message lead's
-- review is) closes its own task when it is merged, kept separate or dismissed: the lead's open duplicate review task,
-- never a task of the customer's other reviews, and only once no other review of the lead is open (CodeAnt on #678).
-- A merge also closes the lead's other reviews. Before, this path returned before the task cleanup the other path has. Production's version
-- (4fb68a46448421454f1c1b4482f3b4e1) or this file's; anything else stops with VERSION_MISMATCH.
do $$
declare
  s constant text := 'public.zella_resolve_duplicate(uuid,text)';
  v_source constant text := '4fb68a46448421454f1c1b4482f3b4e1';
  v_target constant text := 'da85e9e8c0192121b255377403b98609';
  anchor constant text := $old$    if p_action = 'merge' then
      perform public.zella_merge_customers(d.business_id, d.customer_id, (i ->> 'duplicate_customer_id')::uuid);
      return d.customer_id;
    elsif p_action in ('keep_separate', 'dismiss') then
      update public.duplicate_reviews set status = case when p_action = 'dismiss' then 'dismissed' else 'kept_separate' end, resolved_by = auth.uid(), resolved_at = now() where id = p_review_id;
      return d.customer_id;
    end if;$old$;
  patch constant text := $new$    if p_action in ('merge', 'keep_separate', 'dismiss') then
      -- zella_message_caller_match: this review's task closes (the lead's, before a merge moves the lead's rows), never a
      -- task of another review; while another review of the lead is still open (a shared number), its task stays
      update public.crm_tasks set status = 'done', completed_at = now()
       where business_id = d.business_id and kind = 'duplicate_review' and status = 'open'
         and customer_id = (i ->> 'duplicate_customer_id')::uuid
         and (p_action = 'merge' or not exists (select 1 from public.duplicate_reviews r
                where r.business_id = d.business_id and r.id <> p_review_id and r.status = 'open'
                  and r.incoming ->> 'duplicate_customer_id' = i ->> 'duplicate_customer_id'));
    end if;
    if p_action = 'merge' then
      perform public.zella_merge_customers(d.business_id, d.customer_id, (i ->> 'duplicate_customer_id')::uuid);
      -- the lead's other open reviews (a number several customers share) can't be merged any more: closed
      update public.duplicate_reviews set status = 'dismissed', resolved_by = auth.uid(), resolved_at = now()
       where business_id = d.business_id and id <> p_review_id and status = 'open'
         and incoming ->> 'duplicate_customer_id' = i ->> 'duplicate_customer_id';
      return d.customer_id;
    elsif p_action in ('keep_separate', 'dismiss') then
      update public.duplicate_reviews set status = case when p_action = 'dismiss' then 'dismissed' else 'kept_separate' end, resolved_by = auth.uid(), resolved_at = now() where id = p_review_id;
      return d.customer_id;
    end if;$new$;
  d text; v_new text;
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = v_target then return; end if;   -- already applied
  if md5(d) <> v_source then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d); end if;
  v_new := replace(d, anchor, patch);
  if md5(v_new) <> v_target then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (md5 %)', s, md5(v_new); end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_message_caller_match', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;
commit;
