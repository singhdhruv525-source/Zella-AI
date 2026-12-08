-- Zella Voice: one callback per refused or failed transfer (owner decision D-95, 5 Dec 2026; AI-20, ARC-7, DB-8).
--
-- WHY: one refused or failed transfer queued two open callbacks for the same call. The calls trigger
-- (zella_calls_to_callbacks) queues an urgent 'transfer_failed' callback when the call's transfer status becomes
-- 'no_one_available' or 'failed'; the transfer action (#235's refusal fallback and production's "nobody available"
-- step) then queues a high 'needs_human' callback for the same call, and a call marked for a person earlier already has
-- one. zella_create_callback merges only callbacks with the same number and the same reason, so the two reasons stayed
-- two rows. AI-20: a failed transfer "creates one urgent callback and notifies staff".
-- WHAT: zella_create_callback, the one writer every path uses (ARC-7). For a 'needs_human' or 'transfer_failed'
-- callback of a call, it first takes a lock per call (pg_advisory_xact_lock), then looks for an open callback of the
-- same call with the other of those two reasons. If there is one, that callback is kept and nothing is inserted: its
-- priority becomes the higher of the two (so urgent once the transfer failed, AI-20), its summary, reason, number and
-- call stay (an "EMERGENCY - " callback keeps its words and urgency, #235), the new reason's words are added to its note
-- once ("Also: ..."; a different number the caller gave is added too; a full note is shortened first, so these words
-- always fit), and staff are notified as for any callback.
-- When the call has two such callbacks (an emergency that gave another number keeps its own, #725), the one kept is the
-- most urgent, then the emergency's ("EMERGENCY - "), then the older, then the smaller id: the same every time, since
-- two callbacks made in one transaction have the same created_at (review of #292, D-108).
-- When the provider reports the transfer failed, the calls trigger first cancels the call's system needs_human callback
-- ("replaced by the urgent transfer did not connect callback"). If that callback held an emergency's words
-- ("EMERGENCY - "), they are carried over to the new urgent callback: its summary, with the transfer's words and any
-- other number the emergency gave in its note, so they are always on a live callback (CodeAnt nitpick on #278).
-- Otherwise nothing changes. A different call, even from the same caller, is never merged this way. #725's rule is
-- unchanged: one open callback per business, number's digits, reason and customer (an unknown caller's only under the
-- same verified caller ID; sql/zella_callback_customer.sql), so a second call of the same customer with the same reason
-- still joins that open callback, and the number is called back once (COM-4). The lock makes
-- the two writers of one call wait for each other, in either order, so the second always sees the first (DB-8: a lock,
-- never a bare check then insert). No row is deleted or rewritten in bulk; existing duplicate rows stay as they are.
-- LOCKS: the per-call lock is taken after #725's customer row and key locks, right before the insert. The two writers
-- of one call ask for different keys (their reasons differ), so neither waits on the other's key: the second waits only
-- for the call, and the first never needs anything the second holds.
-- VERSION GUARD (DB-3): zella_create_callback must be #235's version with #725's callback key (the md5s #725 lists for
-- sql/zella_tool_policy_shared.sql: 9285ad0b3f7c8b23739b5e597fdc54fc on production's function, which has #725 since
-- 7 Dec 2026, or 8786da222d317e0da57ee11fd81ede69 on sql/zella_contact_window.sql's), or this file's result of one
-- of them (b4101afb7bd7287d40e8f73e877719b4, 2390e0c9ea43b34471c738d53e7aa705, exact pairs). Otherwise VERSION_MISMATCH
-- and nothing changes. The version replaced is archived first (zella_function_archive, migration
-- 'zella_one_callback_per_transfer'); a re-run on this file's version checks that its archived original is the paired
-- one, whole (its text matches its checksum), or stops with VERSION_MISMATCH.
-- DEPENDS ON: sql/zella_tool_policy_shared.sql (#235) and sql/zella_callback_customer.sql (#725, applied 7 Dec 2026)
-- first; docs/admin/deploy-order.txt lists this file after them. No later pending file changes zella_create_callback.
-- Runs at read committed only, under the schema change lock (docs/admin/DEPLOY_ORDER.md, "One schema change at a time").
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; zella_create_callback keeps its grants (server only).
-- VERIFY: select md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time
--   zone,uuid,uuid,uuid,text,text)'::regprocedure));  -- one of this file's two md5s above
-- TESTS: tests/one_callback_per_transfer/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_one_callback_per_transfer_rollback.sql restores #235's version exactly,
--   only from an archived copy that is exactly the paired original (ROLLBACK_ARCHIVE_MISSING when there is none).
-- DEPLOY: database only, after #235's file, with the owner's approval (NN-4).
-- Rules: AI-20, ARC-7, DB-1 to DB-4, DB-8, TEN-3, QA-3.
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'; d text; h text; i integer; a record;
  -- the versions this file is written for (#235's zella_tool_policy_shared with #725's zella_callback_customer: on
  -- production's function, and on contact window's) and, at the same place, what each becomes: exact pairs, read by the
  -- guard, the re-run check and the rollback
  v_from constant text[] := array['9285ad0b3f7c8b23739b5e597fdc54fc', '8786da222d317e0da57ee11fd81ede69'];
  v_to constant text[] := array['b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705'];
  o1 constant text := $o$  insert into public.callbacks (business_id, customer_id, contact_unverified, call_id, appointment_id, reason, priority, status, contact_number, summary,
$o$;
  o2 constant text := $o$  returning id into v_id;
$o$;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(s) is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  i := array_position(v_to, h);
  if i is not null then
    -- already this file's: a re-run changes nothing, and only while the archived original is the one this version was
    -- made from (whole: its text matches its checksum), so the rollback can always put it back
    select * into a from public.zella_function_archive where migration = 'zella_one_callback_per_transfer' and signature = s;
    if not found or a.definition_md5 is distinct from v_from[i] or md5(a.definition) is distinct from v_from[i] then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or is not %', s, v_from[i];
    end if;
    return;
  end if;
  i := array_position(v_from, h);
  if i is null then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%); apply sql/zella_tool_policy_shared.sql first', s, h;
  end if;
  if (length(d) - length(replace(d, o1, ''))) / length(o1) <> 1 or (length(d) - length(replace(d, o2, ''))) / length(o2) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not have the parts this file changes exactly once', s;
  end if;
  if exists (select 1 from public.zella_function_archive where migration = 'zella_one_callback_per_transfer' and signature = s) then
    raise exception 'VERSION_MISMATCH: an archived copy of % from this file is already there, but the function is not this file''s version', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_one_callback_per_transfer', s, d, h);
  d := replace(d, o1, $n$  -- zella_one_callback_per_transfer (owner decision D-95, AI-20): one open callback per call for a refused or failed
  -- transfer. The calls trigger's 'transfer_failed' and the transfer action's 'needs_human' land on the same callback,
  -- in either order: a lock per call (taken after the key lock above; two writers of one call hold different keys, so
  -- they never wait on each other's key), then the open callback of the call with the other reason, if any, is kept.
  -- Its priority becomes the higher one, its summary, reason, number, customer and call stay (an emergency keeps its
  -- words), and the new words are added to its note once (a full note is shortened first, so the new words always
  -- fit). A different call, even from the same number, keeps its own callback.
  if v_reason in ('needs_human', 'transfer_failed') and p_call_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('zella_callback_call:' || p_call_id::text, 0));
    select c.id into v_id from public.callbacks c
     where c.business_id = p_business_id and c.call_id = p_call_id and c.reason in ('needs_human', 'transfer_failed') and c.reason <> v_reason
       and c.status not in ('completed', 'cancelled', 'needs_review')
     -- the pick, when the call has two such callbacks (an emergency that gave another number keeps its own, #725): the
     -- most urgent first, then the emergency's ("EMERGENCY - "), then the older, then the smaller id. Two callbacks made
     -- in one transaction have the same created_at, so the id alone would decide at random (review of #292, D-108)
     order by case c.priority when 'urgent' then 0 when 'high' then 1 when 'normal' then 2 else 3 end,
              coalesce(left(c.summary, 12) = 'EMERGENCY - ', false) desc, c.created_at, c.id
     limit 1 for update;
    if v_id is not null then
      update public.callbacks c
         set priority = case when v_priority = 'urgent' or c.priority = 'urgent' then 'urgent' when v_priority = 'high' or c.priority = 'high' then 'high' else 'normal' end,
             note = case when x.also is null or position(x.also in coalesce(c.note, '')) > 0 then c.note
                         else left(coalesce(left(c.note, greatest(0, 999 - length(x.also))) || ' ', '') || x.also, 1000) end,
             updated_at = now()
        from (select nullif(concat_ws(' ',
                       case when nullif(trim(coalesce(p_summary, '')), '') is not null and left(p_summary, 1000) is distinct from b.summary then 'Also: ' || left(trim(p_summary), 500) end,
                       case when public.zella_digits(p_contact_number) is distinct from public.zella_digits(b.contact_number) and public.zella_digits(p_contact_number) is not null
                            then 'Number given: ' || left(trim(p_contact_number), 30) || '.' end), '') as also
                from public.callbacks b where b.id = v_id) x
       where c.id = v_id;
    end if;
    -- a failed transfer reported by the provider: the calls trigger has just cancelled the call's system needs_human
    -- callback ("replaced by the urgent transfer did not connect callback"), so there is no open one to land on. When
    -- that callback held an emergency's words ("EMERGENCY - "), they are carried over to this new urgent callback: its
    -- summary, with the transfer's words and any other number the emergency gave in its note, so the emergency's
    -- details are always on a live callback, never only on the cancelled row (CodeAnt nitpick on #278)
    if v_id is null and v_reason = 'transfer_failed' then
      declare e record;
      begin
        select c.summary, c.contact_number into e from public.callbacks c
         where c.business_id = p_business_id and c.call_id = p_call_id and c.reason = 'needs_human' and c.status = 'cancelled'
           and c.outcome = 'replaced_by_transfer_failed' and left(c.summary, 12) = 'EMERGENCY - '
         order by c.updated_at desc, c.id limit 1;
        if found then
          v_note := nullif(concat_ws(' ', v_note,
                      case when nullif(trim(coalesce(p_summary, '')), '') is not null then 'Also: ' || left(trim(p_summary), 500) end,
                      case when public.zella_digits(e.contact_number) is distinct from public.zella_digits(p_contact_number) and public.zella_digits(e.contact_number) is not null
                           then 'Number given: ' || left(trim(e.contact_number), 30) || '.' end), '');
          p_summary := e.summary;
        end if;
      end;
    end if;
  end if;

  if v_id is null then
$n$ || o1);
  d := replace(d, o2, o2 || $n$  end if;
$n$);
  execute d;
  if md5(pg_get_functiondef(s::regprocedure)) is distinct from v_to[i] then
    raise exception 'PATCH_FAILED: % is not this file''s version of % (%)', s, v_from[i], md5(pg_get_functiondef(s::regprocedure));
  end if;
end $$;
commit;
