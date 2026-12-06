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
-- Otherwise nothing changes. A different call, even from the same caller, is never merged this way. Production's own
-- rule is unchanged: one open callback per number and reason (the partial unique index on business, the number's
-- digits and reason; docs/VOICE_RELIABILITY.md), so a second call from the same number with the same reason still
-- joins that number's open callback, and the number is called back once (COM-4). The lock makes
-- the two writers of one call wait for each other, in either order, so the second always sees the first (DB-8: a lock,
-- never a bare check then insert). No row is deleted or rewritten in bulk; existing duplicate rows stay as they are.
-- VERSION GUARD (DB-3): zella_create_callback must be #235's version (sql/zella_tool_policy_shared.sql: on production's
-- function 0e45263acc10c0b8fbbee012f15d9f5f, or on sql/zella_contact_window.sql's dc595ffe39f620c988125a160e835403) or
-- this file's (601ba49683ccdc4a02ce4d74b2826589 on production's, 320b40c91c06d41ecd164f6c3ba1e0fc on contact_window's).
-- Otherwise VERSION_MISMATCH and nothing changes. The version replaced is archived first (zella_function_archive,
-- migration 'zella_one_callback_per_transfer').
-- DEPENDS ON: sql/zella_tool_policy_shared.sql (#235) applied first. Runs at read committed only, under the schema
-- change lock (docs/admin/DEPLOY_ORDER.md, "One schema change at a time").
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; zella_create_callback keeps its grants (server only).
-- VERIFY: select md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time
--   zone,uuid,uuid,uuid,text,text)'::regprocedure));  -- one of this file's two md5s below
-- TESTS: tests/one_callback_per_transfer/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_one_callback_per_transfer_rollback.sql restores #235's version exactly.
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
declare s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'; d text; h text;
  o1 constant text := $o$  insert into public.callbacks (business_id, customer_id, call_id, appointment_id, reason, priority, status, contact_number, summary,
$o$;
  o2 constant text := $o$  returning id into v_id;
$o$;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(s) is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  if h in ('601ba49683ccdc4a02ce4d74b2826589', '320b40c91c06d41ecd164f6c3ba1e0fc') then return; end if;   -- already this file's
  if h not in ('0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403') then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%); apply sql/zella_tool_policy_shared.sql first', s, h;
  end if;
  if (length(d) - length(replace(d, o1, ''))) / length(o1) <> 1 or (length(d) - length(replace(d, o2, ''))) / length(o2) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not have the parts this file changes exactly once', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_one_callback_per_transfer', s, d, h) on conflict (migration, signature) do nothing;
  d := replace(d, o1, $n$  -- zella_one_callback_per_transfer (owner decision D-95, AI-20): one open callback per call for a refused or failed
  -- transfer. The calls trigger's 'transfer_failed' and the transfer action's 'needs_human' land on the same callback,
  -- in either order: a lock per call, then the open callback of the call with the other reason, if any, is kept. Its
  -- priority becomes the higher one, its summary, reason, number and call stay (an emergency keeps its words), and the
  -- new words are added to its note once (a full note is shortened first, so the new words always fit). A different call, even from the same number, keeps its own callback.
  if v_reason in ('needs_human', 'transfer_failed') and p_call_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('zella_callback_call:' || p_call_id::text, 0));
    select c.id into v_id from public.callbacks c
     where c.business_id = p_business_id and c.call_id = p_call_id and c.reason in ('needs_human', 'transfer_failed') and c.reason <> v_reason
       and c.status not in ('completed', 'cancelled', 'needs_review')
     order by c.created_at, c.id limit 1 for update;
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
  end if;

  if v_id is null then
$n$ || o1);
  d := replace(d, o2, o2 || $n$  end if;
$n$);
  execute d;
  if md5(pg_get_functiondef(s::regprocedure)) not in ('601ba49683ccdc4a02ce4d74b2826589', '320b40c91c06d41ecd164f6c3ba1e0fc') then
    raise exception 'PATCH_FAILED: % is not this file''s version (%)', s, md5(pg_get_functiondef(s::regprocedure));
  end if;
end $$;
commit;
