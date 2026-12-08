-- Zella Voice: a callback links only to a call of its own business (TEN-5, REQ-DB-ISO-03, REQ-DB-ISO-10; tenant
-- isolation finding F-01; owner approved the full fix, 5 Dec 2026).
--
-- WHY: callbacks.call_id had no foreign key, and zella_create_callback (server only) writes p_call_id without checking
-- that the call belongs to p_business_id. A test linked a business B callback to business A's call. Every caller in the
-- database takes the business from the call row, except zella_report_call_failure(p_business_id, p_call_id, ...),
-- which takes both from its caller.
-- WHAT:
--   1. calls gets the unique index calls_business_id_id_key on (business_id, id), the key a composite foreign key
--      needs (an index, not a constraint: adding a constraint would need an access exclusive lock on calls).
--   2. callbacks gets the composite foreign key (business_id, call_id) -> calls (business_id, id)
--      (callbacks_business_call_fkey), ON DELETE SET NULL (call_id): deleting a call clears only the callback's call,
--      as before (no foreign key used to leave the callback). Added NOT VALID, then VALIDATE in this same file, and only
--      when the pre-apply check below finds no mismatched row. Index callbacks_business_call_idx (DB-15).
--   3. The writer check: trigger zz_tenant_call_link (BEFORE INSERT OR UPDATE OF business_id, call_id) with function
--      zella_callback_call_guard() refuses a call_id that is not a call of the row's business with the stable code
--      'TENANT_MISMATCH: call_id ...' (errcode 23514, the code zella_tenant_link_guard uses). It is a table trigger, not
--      a change to zella_create_callback, so it covers every writer (zella_create_callback and its upsert branch,
--      zella_report_call_failure through it, direct server writes), and it leaves the md5 chains of
--      sql/zella_contact_window.sql and sql/zella_tool_policy_shared.sql (both change zella_create_callback) intact.
--   A refused write is not yet recorded anywhere (the error rolls back the transaction): tenant isolation audit group REC.
-- PRE-APPLY CHECK (DB-5): counts callbacks whose call_id names a call of another business or a call that does not exist.
-- If any exist, this file stops with REVIEW_NEEDED and changes nothing; it never rewrites customer data. The same query,
-- read only, is in docs/admin/DEPLOY_ORDER.md ("Callback call links").
-- LOCKS: calls and callbacks are both locked against writes (share row exclusive) before the pre-apply check, until
-- the end of this transaction, so no call is deleted and no callback written between the check and the foreign key.
-- The locks are taken together and never waited for (NOWAIT, retried every 0.1 s for up to 10 s): while it holds
-- nothing it can't be part of a deadlock with a call or callback write in progress. If they stay busy it stops with
-- LOCK_BUSY and changes nothing; run it again. Every later step needs no other lock on them. Reads are never blocked.
-- Call and callback writes wait while the unique index is built (longer with more calls): apply outside busy hours.
-- VERSION GUARD (DB-3): zella_create_callback must be a version main's files produce (production's, or after
-- sql/zella_contact_window.sql, or after sql/zella_tool_policy_shared.sql, each also with #725's
-- sql/zella_callback_customer.sql, which production has since 7 Dec 2026; owner decision D-258): all insert the callback with business_id =
-- p_business_id and call_id = p_call_id. The objects this file adds must be absent or exactly this file's (the trigger
-- also enabled for every session: a trigger switched off is drift).
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; the guard function is callable by nobody directly.
-- VERIFY: select convalidated from pg_constraint where conname = 'callbacks_business_call_fkey';   -- true
-- TESTS: tests/security/callback_call_link_test.sql (tests/security/run.sh), tests/callback_call_tenant_fk/run.sh.
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_callback_call_tenant_fk_rollback.sql drops exactly what this file adds.
-- DEPLOY: database only, with the owner's approval (NN-4). Rules: TEN-3, TEN-5, TEN-7, TEN-15, DB-1 to DB-5, DB-8,
-- DB-12, DB-15, SEC-5, SEC-9.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the definitions below are compared as Postgres prints them with this search path
set local search_path = public, pg_catalog;

do $$
declare
  s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)';
  h text;
begin
  if to_regclass('public.callbacks') is null or to_regclass('public.calls') is null then
    raise exception 'VERSION_MISMATCH: callbacks or calls is missing';
  end if;
  h := md5(pg_get_functiondef(to_regprocedure(s)));
  -- production's before #725; sql/zella_contact_window.sql's; sql/zella_tool_policy_shared.sql's on each of those; and
  -- (owner decision D-258, the #729 backend review, 7 Dec 2026) #725's sql/zella_callback_customer.sql on each of the
  -- four: production's now (da0bf254), contact window's (3a3e563f, #731), tool policy's (9285ad0b, #733) and both
  -- (8786da22). Exact pairs: this file never changes the function, so each version found is its result (checked at the
  -- end). Every one stores the callback with business_id = p_business_id and call_id = p_call_id
  if h is null or h not in ('f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8',
                            '0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403',
                            'da0bf254779526bd621399be81e823ed', '3a3e563f928e427288c628068d48d32d',
                            '9285ad0b3f7c8b23739b5e597fdc54fc', '8786da222d317e0da57ee11fd81ede69') then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, h;
  end if;
  create temp table zella_callback_call_tenant_fk_found (md5 text not null) on commit drop;
  insert into zella_callback_call_tenant_fk_found values (h);
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'calls_business_id_id_key'
               and indexdef <> 'CREATE UNIQUE INDEX calls_business_id_id_key ON public.calls USING btree (business_id, id)')
     or exists (select 1 from pg_constraint where conname = 'callbacks_business_call_fkey' and conrelid = 'public.callbacks'::regclass
               and pg_get_constraintdef(oid) <> 'FOREIGN KEY (business_id, call_id) REFERENCES calls(business_id, id) ON DELETE SET NULL (call_id)')
     or exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'callbacks_business_call_idx'
               and indexdef <> 'CREATE INDEX callbacks_business_call_idx ON public.callbacks USING btree (business_id, call_id) WHERE (call_id IS NOT NULL)')
     or exists (select 1 from pg_trigger where tgname = 'zz_tenant_call_link' and tgrelid = 'public.callbacks'::regclass
               and (pg_get_triggerdef(oid) <> 'CREATE TRIGGER zz_tenant_call_link BEFORE INSERT OR UPDATE OF business_id, call_id ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_callback_call_guard()'
                    -- switched off, or on for replica sessions only: callers would get a raw foreign key error instead of
                    -- TENANT_MISMATCH (23514), so it is drift, never left as it is
                    or tgenabled <> 'O'))
     or (to_regprocedure('public.zella_callback_call_guard()') is not null
         and md5(pg_get_functiondef(to_regprocedure('public.zella_callback_call_guard()'))) <> '0b6f431f15db2f05d0bdd0a0505cb5e0') then
    raise exception 'VERSION_MISMATCH: a different (or switched off) calls_business_id_id_key, callbacks_business_call_fkey, callbacks_business_call_idx, zz_tenant_call_link or zella_callback_call_guard already exists';
  end if;
end $$;

-- calls and callbacks locked against writes until this transaction ends, so nothing changes after the check; taken
-- together without waiting while holding either (NOWAIT in a subtransaction, which lets go of a partial lock)
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.calls, public.callbacks in share row exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: calls or callbacks stayed busy for 10 seconds. Nothing was changed; run this file again, outside busy calling hours.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;
do $$
declare v_other bigint; v_missing bigint;
begin
  if exists (select 1 from pg_constraint where conname = 'callbacks_business_call_fkey' and conrelid = 'public.callbacks'::regclass and convalidated) then
    return;   -- already applied and validated: every row was checked then, and the key has checked every write since
  end if;
  select count(*) filter (where c.id is not null and c.business_id <> cb.business_id),
         count(*) filter (where c.id is null)
    into v_other, v_missing
    from public.callbacks cb left join public.calls c on c.id = cb.call_id
   where cb.call_id is not null;
  if v_other > 0 or v_missing > 0 then
    raise exception 'REVIEW_NEEDED: % callback(s) link a call of another business and % link a call that does not exist. Nothing was changed. The owner reviews these rows before this file is applied; they are never rewritten by it (DB-5). List them read only with the query in docs/admin/DEPLOY_ORDER.md, "Callback call links".', v_other, v_missing;
  end if;
end $$;

-- the writer check on every writer (a call_id that is not a call of the row's business is refused)
create or replace function public.zella_callback_call_guard() returns trigger
language plpgsql security definer set search_path = public as $function$
begin
  -- zella_callback_call_tenant_fk: TEN-5; the foreign key callbacks_business_call_fkey is the boundary, this gives the stable code
  if new.call_id is not null
     and not exists (select 1 from public.calls c where c.id = new.call_id and c.business_id = new.business_id) then
    raise exception 'TENANT_MISMATCH: call_id is not a call of this business' using errcode = '23514';
  end if;
  return new;
end $function$;
revoke all on function public.zella_callback_call_guard() from public, anon, authenticated, service_role;

create unique index if not exists calls_business_id_id_key on public.calls (business_id, id);
do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'zz_tenant_call_link' and tgrelid = 'public.callbacks'::regclass) then
    create trigger zz_tenant_call_link before insert or update of business_id, call_id on public.callbacks
      for each row execute function public.zella_callback_call_guard();
  end if;
  if not exists (select 1 from pg_constraint where conname = 'callbacks_business_call_fkey' and conrelid = 'public.callbacks'::regclass) then
    alter table public.callbacks add constraint callbacks_business_call_fkey foreign key (business_id, call_id)
      references public.calls (business_id, id) on delete set null (call_id) not valid;
  end if;
end $$;
create index if not exists callbacks_business_call_idx on public.callbacks (business_id, call_id) where call_id is not null;
alter table public.callbacks validate constraint callbacks_business_call_fkey;
do $$ begin   -- the writer function is exactly the version found (this file never changes it)
  if md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure))
     <> (select md5 from zella_callback_call_tenant_fk_found) then
    raise exception 'VERSION_MISMATCH: zella_create_callback changed while this file ran; nothing changed';
  end if;
end $$;

commit;
