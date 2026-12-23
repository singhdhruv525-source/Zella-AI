-- Zella Voice: a callback belongs to the right customer, never someone else's (owner-approved fix and owner answers,
-- 6 Dec 2026; D-128, TEN-4, TEN-5, TEN-9, TEN-11, NN-6, AI-5, SEC-21, ARC-2, ARC-7).
-- WHY:
--   1. zella_create_callback keeps one live callback per business, phone number and reason. A second request on that
--      number was merged into the first whatever its customer: the first callback took the new summary, priority and
--      call, and kept its old customer. Every caller is affected: staff Add callback, missed call, failed transfer,
--      needs a person, new lead, text reschedule, the receptionist.
--   2. A callback with no customer given was linked to whichever customer owns its number. On the receptionist's paths
--      that number can be one the caller only said (args.phone), so anyone who knows a customer's number could put a
--      callback, an urgent "EMERGENCY" one included, on that customer's page (the D-128 hole). The receptionist's
--      emergency path matched the said number itself.
--   3. A customer or appointment given to zella_create_callback was never checked against the business, so a member of
--      one business could link a callback to another business's customer (TEN-5).
-- WHAT (one place, the database: zella_create_callback is the only writer of callbacks):
--   1. callbacks.contact_unverified (boolean, default false): true for a callback with no customer whose number is not
--      the verified caller ID of its call (a number the caller only said, or no call at all).
--   2. Index: callbacks_one_live_idx (business, number digits, reason) becomes callbacks_one_live_customer_idx (business,
--      number digits, reason, customer, and the row's own id when contact_unverified). Owner answers, 6 Dec 2026:
--      - two customers on one phone each get their own callback; a second request from the same customer merges into
--        theirs as before;
--      - an unknown caller's requests combine only when the same caller ID shows them, or the number is one staff typed
--        in (trusted: a later call from it combines into the staff's callback); a number that was only said, or a request
--        with no call that staff didn't enter, stays a callback of its own.
--      The old index is dropped in the same transaction (the conflict target must name the new one).
--   3. zella_create_callback, exact text edits:
--      - a given customer, or appointment, must be one of this business's (TENANT_MISMATCH, errcode 23514, otherwise);
--      - with no customer given, a customer is linked from the number only when the number is trusted: on a call, it is
--        that call's verified caller ID; without a call, the business itself entered or verified it (staff, system, a
--        customer's own text reply). A number from the receptionist ('ai', 'phone_assistant') never picks a customer;
--      - it records contact_unverified, and the conflict target names the new index.
--      - a number with no digits ("unknown", a withheld caller ID) has no key: the index and the conflict target leave
--        it out, as the old index did (its key was null, and nulls were distinct there), so such callbacks are made as
--        before and never merge, and ones already on file don't stop the index build (CodeAnt on #725). They are not
--        refused: a missed call from a withheld number must still be marked and leave its callback (backend review).
--   4. zella_ai_voice, emergency: the customer comes from the call's caller ID, never from a number the caller said.
--      What the caller hears is unchanged in every case (AI-5). On #678's message path (zella_message_customer), its
--      check that undoes a merge into a callback linked to nobody keeps one case: the callback of the same unknown
--      caller ID (not contact_unverified, and this call's caller ID is the number), as the owner decided.
--   5. Viewers and Add callback (TEN-9): not here. sql/zella_callback_scheduling_edit.sql (main's, built) refuses viewers
--      on zella_staff_create_callback and zella_call_schedule_callback; one implementation (ARC-7; main, 6 Dec 2026).
--      This file doesn't touch either function, so the two apply in either order (tested).
-- VERSIONS ACCEPTED (DB-3; main's only, conduct 20; each is edited by exact text, then checked against the result list):
--   zella_create_callback: production (f9221c13), sql/zella_contact_window.sql's (d64861c5), sql/zella_tool_policy_shared.sql's
--     on production (0e45263a) and on contact_window (dc595ffe).
--   zella_ai_voice: sql/zella_message_caller_match.sql's (#678, merged) only, on production's, tool_policy_shared's or the
--     emergency alert email file's (fa8c1422, 6a0e0618, b91f68de). An earlier version still picks a phone message's
--     customer from a number the caller says, which this file doesn't change, so it is refused: apply #678 first
--     (CodeAnt P1 on #725).
--   Open PRs that change these functions (#278, #292): whichever merges later adds the others' versions to its own
--   guard, in that PR (owner, 6 Dec 2026). #678 merged first, so this file carries its versions.
--   The old index: if a pre-baseline bootstrap file (sql/zella_run_all.sql, sql/zella_workflows.sql) is ever run again and
--   brings callbacks_one_live_idx back, running this file again drops it (tested); those files are history, never re-run.
--   Anything else: VERSION_MISMATCH, nothing changes. Apply this file after those files (DEPLOY_ORDER); if one of them
--   comes later, its own guard refuses rather than undo this fix.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Building the index blocks callback
--   writes until it finishes (apply at a quiet hour, DEPLOY_ORDER).
-- WHO CAN DO WHAT AFTER: zella_create_callback stays server only; no other grant changes.
-- VERIFY: tests/callback_customer/run.sh (isolated Postgres only).
--   6. a callback's customer changing onto a customer who already has a live callback on that number and reason (a
--      customer merge, the end-of-call link): the trigger zella_callback_combine combines the two instead of a unique
--      error, which made zella_merge_customers skip every callback and left them on the archived customer, and would
--      have failed the end-of-call report (CodeAnt on #725). The kept callback takes the more urgent priority and the
--      other request in its note; the other is closed as 'combined' (a callback being dialed is never the one closed;
--      if both are being dialed, nothing combines). Same business only; unverified callbacks never
--      combine. Whole class: with the finer index, only a change of customer can newly collide (an insert, a reopen or a
--      number change collided under the old index too; the contact_unverified flag changes only in the backfill and its
--      rollback, which check for it).
-- ROLLBACK: sql/rollback/zella_callback_customer_rollback.sql (exact: the trigger dropped, the two functions back from the archive, the old
--   index back, the column dropped; refuses with CALLBACKS_SPLIT while two live callbacks share a business, number and
--   reason, since the old index can't hold them; a person closes or merges one first).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- the versions this file edits and what each becomes, and the exact edits (one list, read by the guard and the edit)
create temp table zella_callback_customer_versions (sig text primary key, froms text[], tos text[], edits jsonb) on commit drop;
insert into zella_callback_customer_versions values
  ('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)',
   array['f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8', '0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403'],
   array['da0bf254779526bd621399be81e823ed', '3a3e563f928e427288c628068d48d32d', '9285ad0b3f7c8b23739b5e597fdc54fc', '8786da222d317e0da57ee11fd81ede69'],
   jsonb_build_array(
     jsonb_build_array(
$o0$  v_max integer; v_delay integer; v_first integer;$o0$,
$n0$  v_max integer; v_delay integer; v_first integer;
  v_unverified boolean;   -- zella_callback_customer: no customer and no verified caller ID$n0$),
     jsonb_build_array(
$o1$  if v_cust is null then select m.customer_id into v_cust from public.zella_match_customer(p_business_id, p_contact_number, null) m where m.certainty = 'exact'; end if;$o1$,
$n1$  -- zella_callback_customer: a given customer or appointment must be this business's (TEN-5)
  if v_cust is not null and not exists (select 1 from public.customers c where c.id = v_cust and c.business_id = p_business_id) then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the customer is not one of this business''s';
  end if;
  if p_appointment_id is not null and not exists (select 1 from public.appointments a where a.id = p_appointment_id and a.business_id = p_business_id) then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the appointment is not one of this business''s';
  end if;
  -- is the number this business's call's verified caller ID?
  v_unverified := not coalesce(p_call_id is not null and public.zella_digits(p_contact_number) =
                    (select public.zella_digits(k.from_number) from public.calls k where k.id = p_call_id and k.business_id = p_business_id), false);
  -- a customer is picked from the number only when the number is trusted: on a call, that call's verified caller ID;
  -- without a call, a number the business entered or verified itself (staff, system, the customer's own text). Never a
  -- number the caller only said to the receptionist (D-128, TEN-4).
  if v_cust is null and (case when p_call_id is not null then not v_unverified else p_created_by in ('staff', 'system', 'customer_reply') end) then
    select m.customer_id into v_cust from public.zella_match_customer(p_business_id, p_contact_number, null) m where m.certainty = 'exact';
  end if;
  -- an unknown caller's callbacks combine only when the same caller ID shows them, or the number is one staff typed in
  -- (owner, 6 Dec 2026): with no customer, no verified caller ID and not staff's, the callback stands alone
  v_unverified := v_cust is null and v_unverified and p_created_by is distinct from 'staff';$n1$),
     jsonb_build_array(
$o2$  insert into public.callbacks (business_id, customer_id, call_id, appointment_id, reason, priority, status, contact_number, summary,$o2$,
$n2$  -- zella_callback_customer: one writer at a time per live-callback key (business, number, reason, customer), the same
  -- lock the combine trigger takes, so a request and a move onto the same key never meet as a unique error
  -- lock order everywhere: the customer row first (as a customer merge does), then the key; else a merge holding the
  -- customer and this request holding the key wait on each other (backend review of 60f5d6fa)
  if v_cust is not null then perform 1 from public.customers where id = v_cust and business_id = p_business_id for key share; end if;
  if not v_unverified then perform public.zella_callback_key_lock(p_business_id, p_contact_number, v_reason, v_cust); end if;
  insert into public.callbacks (business_id, customer_id, contact_unverified, call_id, appointment_id, reason, priority, status, contact_number, summary,$n2$),
     jsonb_build_array(
$o3$  values (p_business_id, v_cust, p_call_id, p_appointment_id, v_reason, v_priority, 'scheduled', p_contact_number, left(p_summary, 1000),$o3$,
$n3$  values (p_business_id, v_cust, v_unverified, p_call_id, p_appointment_id, v_reason, v_priority, 'scheduled', p_contact_number, left(p_summary, 1000),$n3$),
     jsonb_build_array(
$o4$  on conflict (business_id, (public.zella_digits(contact_number)), reason) where contact_number is not null and status not in ('completed','cancelled','needs_review')$o4$,
$n4$  -- zella_callback_customer: merged only into a live callback of the same customer, or, for an unknown caller, of the same caller ID
  on conflict (business_id, (public.zella_digits(contact_number)), reason, customer_id, (case when contact_unverified then id end))
    where contact_number is not null and public.zella_digits(contact_number) is not null and status not in ('completed', 'cancelled', 'needs_review')$n4$))),
  ('public.zella_ai_voice(text,uuid,text,jsonb)',
   -- #678's versions only (sql/zella_message_caller_match.sql on production's, tool_policy_shared's and the emergency
   -- alert email file's): before #678 the message path picks a customer from the number the caller says, which this
   -- file doesn't change, so an earlier version is refused rather than left open (CodeAnt P1 on #725)
   array['fa8c14221eccf54a589ad2b1e43dce8f', '6a0e0618bb735d5b4645b212e7261f1f', 'b91f68de5f1669bb2678902c9db448a3'],
   array['cf2dacc9d7958f11191ad1307821428c', '45d405b31af1e3115ab2bbabd7ca8296', '84dc18a8196ec588cd2b9141eda69f60'],
   jsonb_build_array(jsonb_build_array(
$o5$    begin
      select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_cphone, null) m where m.certainty = 'exact' limit 1;
    exception when others then v_cust := null; end;
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'emergency'$o5$,
$n5$    begin
      -- zella_callback_customer: the customer comes from the call's verified caller ID, never a number the caller said
      select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_call.from_number, null) m
       where m.certainty = 'exact' and public.zella_digits(v_call.from_number) is not null limit 1;
    exception when others then v_cust := null; end;
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'emergency'$n5$),
     -- #678's message path (only #678's versions hold this text): its check keeps a merge into the callback of the same
     -- unknown caller ID (verified: not contact_unverified, and this call's caller ID is the number); every other case
     -- stays undone (owner, 6 Dec 2026)
     jsonb_build_array(
$o7$                    and (cb.customer_id is distinct from v_cust or (v_cust is null and cb.created_at <> now()))) then$o7$,
$n7$                    and (cb.customer_id is distinct from v_cust or (v_cust is null and cb.created_at <> now()
                         and not (not cb.contact_unverified and coalesce(public.zella_digits(v_call.from_number) = public.zella_digits(v_cphone), false))))) then$n7$)));

do $$
declare
  old_idx constant text := 'CREATE UNIQUE INDEX callbacks_one_live_idx ON public.callbacks USING btree (business_id, zella_digits(contact_number), reason) WHERE ((contact_number IS NOT NULL) AND (status <> ALL (ARRAY[''completed''::text, ''cancelled''::text, ''needs_review''::text])))';
  new_idx constant text := 'CREATE UNIQUE INDEX callbacks_one_live_customer_idx ON public.callbacks USING btree (business_id, zella_digits(contact_number), reason, customer_id, (
CASE
    WHEN contact_unverified THEN id
    ELSE NULL::uuid
END)) NULLS NOT DISTINCT WHERE ((contact_number IS NOT NULL) AND (zella_digits(contact_number) IS NOT NULL) AND (status <> ALL (ARRAY[''completed''::text, ''cancelled''::text, ''needs_review''::text])))';
  r record; d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_match_customer(uuid,text,text)') is null
     or to_regprocedure('public.zella_has_role(uuid,text[])') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for r in select * from zella_callback_customer_versions loop
    if to_regprocedure(r.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', r.sig; end if;
    d := md5(pg_get_functiondef(r.sig::regprocedure));
    if not (d = any (r.froms) or d = any (r.tos)) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', r.sig, d;
    end if;
    -- an archive row, if any, must be a definition this file was written for, and it must be there once the function
    -- is this file's version (so the rollback restores exactly)
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_callback_customer' and a.signature = r.sig
                 and (md5(a.definition) <> a.definition_md5 or not a.definition_md5 = any (r.froms))) then
      raise exception 'VERSION_MISMATCH: the archived % is not a definition this file was written for', r.sig;
    end if;
    if d = any (r.tos) and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_callback_customer' and a.signature = r.sig) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', r.sig;
    end if;
  end loop;
  -- the index: the old one or this file's, never anything else under either name
  if (to_regclass('public.callbacks_one_live_idx') is not null and pg_get_indexdef(to_regclass('public.callbacks_one_live_idx')) <> old_idx)
     or (to_regclass('public.callbacks_one_live_customer_idx') is not null and pg_get_indexdef(to_regclass('public.callbacks_one_live_customer_idx')) <> new_idx)
     or (to_regclass('public.callbacks_one_live_idx') is null and to_regclass('public.callbacks_one_live_customer_idx') is null) then
    raise exception 'VERSION_MISMATCH: the live callbacks index is not the one this file was written for';
  end if;
  -- the column: absent, or this file's
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'callbacks' and column_name = 'contact_unverified'
               and not (data_type = 'boolean' and is_nullable = 'NO' and column_default = 'false')) then
    raise exception 'VERSION_MISMATCH: callbacks.contact_unverified is not the column this file adds';
  end if;
  -- the combine trigger (item 6): absent, or this file's
  if (to_regprocedure('public.zella_callback_combine_trg()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_callback_combine_trg()'))) <> '1bcfad54dc53e965a68a734c121f4526')
     or (to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)'))) <> '502e805307a2948682eb21b4b9366f4e')
     or exists (select 1 from pg_trigger where tgrelid = 'public.callbacks'::regclass and tgname = 'zella_callback_combine'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_callback_combine BEFORE UPDATE OF customer_id ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_callback_combine_trg()') then
    raise exception 'VERSION_MISMATCH: zella_callback_combine is not the trigger this file adds';
  end if;
end $$;

-- 1. the column
alter table public.callbacks add column if not exists contact_unverified boolean not null default false;
comment on column public.callbacks.contact_unverified is
  'Zella Voice: true for a callback with no customer whose number is not its call''s verified caller ID (said, or no call). It never merges with another (owner, 6 Dec 2026; zella_callback_customer).';

-- 2. the index: one live callback per business, number, reason and customer; an unknown caller's only with the same
--    caller ID (an unverified one is keyed by its own id, so it never merges). NULLS NOT DISTINCT: "no customer" is a
--    null that equals itself, never a stand-in value a real customer's id could also be (CodeAnt on #725)
create unique index if not exists callbacks_one_live_customer_idx on public.callbacks
  (business_id, (public.zella_digits(contact_number)), reason, customer_id, (case when contact_unverified then id end))
  nulls not distinct
  -- a number with no digits ("unknown") has no key: left out, as the old index left it out (its key was null, and
  -- nulls were distinct there); this file refuses new ones (CodeAnt on #725)
  where contact_number is not null and public.zella_digits(contact_number) is not null and status not in ('completed', 'cancelled', 'needs_review');
drop index if exists public.callbacks_one_live_idx;

-- the one derivation of a live-callback key's lock (CodeAnt P2 on #725): a transaction-scoped advisory lock on the
-- business, number digits, reason and customer, taken by zella_create_callback before it writes and by the combine
-- trigger before it looks, so two writers aiming at one key take turns and the second sees the first's row. A number with
-- no digits has no key and takes no lock. Unverified callbacks (keyed by their own id) never take it either. The
-- backfill's rollback, the only other writer of a key, holds a table lock on callbacks instead
create or replace function public.zella_callback_key_lock(p_business_id uuid, p_number text, p_reason text, p_customer_id uuid) returns void
language plpgsql security definer set search_path = '' as $f$
begin
  if public.zella_digits(p_number) is null then return; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_callback_key:' || p_business_id::text || ':' || public.zella_digits(p_number) || ':'
                                                  || coalesce(p_reason, '') || ':' || coalesce(p_customer_id::text, '-'), 0));
end $f$;
revoke all on function public.zella_callback_key_lock(uuid, text, text, uuid) from public, anon, authenticated, service_role;
-- the server role may update callbacks directly, and the combine trigger runs as the caller: it may take the lock
-- (only a lock; members still have no access). A screen that lets staff link a callback to a customer must do it through
-- a security definer function, never a direct update (a member's direct update is refused here)
grant execute on function public.zella_callback_key_lock(uuid, text, text, uuid) to service_role;

-- 3 to 5. exact text edits of the functions, originals archived first; grants and owners are kept
do $$
declare
  r record; d text; v_new text; e record; n integer;
begin
  for r in select * from zella_callback_customer_versions loop
    d := pg_get_functiondef(r.sig::regprocedure);
    if md5(d) = any (r.tos) then continue; end if;   -- already this file's version
    v_new := d;
    for e in select value ->> 0 as old_text, value ->> 1 as new_text, coalesce((value ->> 2)::boolean, false) as optional
               from jsonb_array_elements(r.edits) loop
      n := (length(v_new) - length(replace(v_new, e.old_text, ''))) / length(e.old_text);
      if e.optional and n = 0 then continue; end if;   -- a text only some accepted versions hold (#678's)
      if n <> 1 then
        raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', r.sig;
      end if;
      v_new := replace(v_new, e.old_text, e.new_text);
    end loop;
    if not md5(v_new) = r.tos[array_position(r.froms, md5(d))] then
      raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', r.sig, md5(v_new);
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_callback_customer', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;

-- 6. a callback's customer changing (a customer merge, the end-of-call link, any path) onto a customer who already has a
--    live callback on that number and reason: the two are combined, never a unique error (CodeAnt on #725). The kept
--    callback takes the more urgent priority and the other request in its note; the moved one is closed as 'combined'
--    and stays linked to the same customer. Only rows of the same business; an unverified callback never combines.
create or replace function public.zella_callback_combine_trg() returns trigger
language plpgsql set search_path = public as $f$
declare k public.callbacks;
begin
  if new.customer_id is null or new.customer_id is not distinct from old.customer_id or new.contact_number is null
     or new.status in ('completed', 'cancelled', 'needs_review') or new.contact_unverified then
    return new;
  end if;
  -- the key's lock first (the same one zella_create_callback takes): a writer aiming at this key at the same moment
  -- finishes first, and this lookup, a new statement, then sees its row (CodeAnt P2 on #725)
  perform public.zella_callback_key_lock(new.business_id, new.contact_number, new.reason, new.customer_id);
  select * into k from public.callbacks c
   where c.business_id = new.business_id and c.id <> new.id and c.customer_id = new.customer_id and c.reason = new.reason
     and c.contact_number is not null and public.zella_digits(c.contact_number) = public.zella_digits(new.contact_number)
     and c.status not in ('completed', 'cancelled', 'needs_review') and not c.contact_unverified
   for update;
  if k.id is null then return new; end if;
  -- a callback being dialed (in progress, or claimed by the outbound worker within its 15 minute claim) is never
  -- cancelled: if the moving one is, it is kept and the other closes; if both are, nothing combines (the unique error
  -- stands, and a customer merge reports callbacks as skipped until a call ends)
  if new.status = 'in_progress' or new.locked_at >= now() - interval '15 minutes' then
    if k.status = 'in_progress' or k.locked_at >= now() - interval '15 minutes' then return new; end if;
    update public.callbacks set status = 'cancelled', outcome = 'combined', auto_call = false, locked_at = null,
        completed_at = now(), updated_at = now(),
        note = concat_ws(E'\n', nullif(note, ''), 'Combined with another open callback for the same customer, number and reason.')
     where id = k.id;
    new.priority := case when 'urgent' in (k.priority, new.priority) then 'urgent' when 'high' in (k.priority, new.priority) then 'high' else 'normal' end;
    new.call_id := coalesce(new.call_id, k.call_id);
    new.note := concat_ws(E'\n', nullif(new.note, ''),
                          case when nullif(k.summary, '') is not null and k.summary is distinct from new.summary then 'Also asked: ' || k.summary end);
    new.updated_at := now();
    return new;
  end if;
  update public.callbacks set
      priority = case when 'urgent' in (k.priority, new.priority) then 'urgent' when 'high' in (k.priority, new.priority) then 'high' else 'normal' end,
      call_id = coalesce(k.call_id, new.call_id),
      note = concat_ws(E'\n', nullif(k.note, ''),
                       case when nullif(new.summary, '') is not null and new.summary is distinct from k.summary then 'Also asked: ' || new.summary end),
      updated_at = now()
   where id = k.id;
  new.status := 'cancelled'; new.outcome := 'combined'; new.auto_call := false; new.locked_at := null;
  new.completed_at := now(); new.updated_at := now();
  new.note := concat_ws(E'\n', nullif(new.note, ''), 'Combined with another open callback for the same customer, number and reason.');
  return new;
end $f$;
revoke execute on function public.zella_callback_combine_trg() from public, anon, authenticated, service_role;
drop trigger if exists zella_callback_combine on public.callbacks;
create trigger zella_callback_combine before update of customer_id on public.callbacks
  for each row execute function public.zella_callback_combine_trg();
commit;
