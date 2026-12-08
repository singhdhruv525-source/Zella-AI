-- Zella Voice: the merge ledger and the safe readers of a merge time, shared by #726 and #728 (CodeAnt P1 and P2 on #728,
-- owner's ruling; NN-8, TEN-5, ARC-7).
-- WHY: merge provenance must come from the server, never from customers.metadata or consent evidence, which members or
--   old rows can carry. And #726's form lead functions and #728's consent readers must read a merge time by one rule.
-- WHAT (each object created when absent, recorded as created by this file in zella_function_archive; present, it must
--   be exactly this file's, else VERSION_MISMATCH and nothing changes):
--   - zella_evidence_time(jsonb, text): an ISO time with its offset from a jsonb object, else NULL, never an error;
--   - the unique key customers (business_id, id), for the ledger's foreign keys (TEN-5). customers is on the voice path
--     (REL-1, SCL-4): the owner builds its index CONCURRENTLY first, an approved step in docs/admin/DEPLOY_ORDER.md,
--     and this file takes it over (add constraint ... unique using index), with no second build. Without a prebuilt
--     index it builds the key itself. Either way it waits at most 2 seconds for its lock on customers, then stops,
--     changing nothing (lock_timeout); an index under that name that isn't exactly this key stops it (VERSION_MISMATCH);
--   - zella_customer_merges: one row per customer merged away (business, dropped, kept, merged_at; composite foreign
--     keys that include business_id; row security on, no grants). Only zella_merge_customers writes it
--     (sql/zella_merge_keeps_opt_out.sql, #728); with #726 alone it stays empty, so no merge time counts, which is right:
--     no merge has stamped one;
--   - zella_merge_marker_time(uuid, jsonb): a consent row's merged_at counts only when the ledger holds a merge in that
--     business of the record its merge_of names, at exactly that time; else NULL (the opt-in counts normally).
--   #726 (sql/zella_form_lead_match.sql) and #728 (sql/zella_consent_tie_opt_out.sql, zella_consent_tie_callbacks.sql)
--   carry this file byte for byte and require it first, so whichever merges second finds it already there.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: nobody but the database owner runs the two functions or reads or writes the table (SEC-7).
-- VERIFY: tests/consent_tie_opt_out/run.sh, tests/merge_keeps_opt_out/run.sh, tests/form_lead_match/run.sh (isolated).
-- ROLLBACK: sql/rollback/zella_merge_ledger_rollback.sql (drops each object only when this file created it and nothing
--   else uses it; roll the files that use them back first, else HELPER_IN_USE).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- customers carries the voice path: wait at most 2 seconds for a lock on it, then stop, changing nothing (AI-12, REL-1);
-- retry at a quiet moment
set local lock_timeout = '2s';

do $$
declare v_key text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  if to_regprocedure('public.zella_evidence_time(jsonb,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_time(jsonb,text)'))) <> '4be8b3fa9720cedf95afbadd48ab86ee' then
    raise exception 'VERSION_MISMATCH: zella_evidence_time exists and is not this file''s';
  end if;
  if to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)'))) <> 'f4a0da9805b015bd84fa1830e4cd8f78' then
    raise exception 'VERSION_MISMATCH: zella_merge_marker_time exists and is not this file''s';
  end if;
  select pg_get_constraintdef(c.oid) into v_key from pg_constraint c where c.conrelid = 'public.customers'::regclass and c.conname = 'customers_business_id_id_key';
  if v_key is not null and v_key <> 'UNIQUE (business_id, id)' then
    raise exception 'VERSION_MISMATCH: customers_business_id_id_key is not UNIQUE (business_id, id)';
  end if;
  if to_regclass('public.zella_customer_merges') is not null and (select md5(string_agg(x, ',' order by x)) from (
       select a.attname || ':' || format_type(a.atttypid, a.atttypmod) || ':' || a.attnotnull x from pg_attribute a
        where a.attrelid = to_regclass('public.zella_customer_merges') and a.attnum > 0 and not a.attisdropped
       union all select c.conname || ':' || pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = to_regclass('public.zella_customer_merges')
       union all select 'rls:' || c.relrowsecurity from pg_class c where c.oid = to_regclass('public.zella_customer_merges')) s) <> '1b6817f0db3434c257c6c1caaa998faa' then
    raise exception 'VERSION_MISMATCH: zella_customer_merges exists and is not this file''s';
  end if;
  if to_regprocedure('public.zella_evidence_time(jsonb,text)') is null then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_merge_ledger', 'created: public.zella_evidence_time(jsonb,text)', 'created by this migration', md5('created')) on conflict (migration, signature) do nothing;
  end if;
  if to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is null then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_merge_ledger', 'created: public.zella_merge_marker_time(uuid,jsonb)', 'created by this migration', md5('created')) on conflict (migration, signature) do nothing;
  end if;
  if v_key is null then
    -- the owner's prebuilt index (CREATE UNIQUE INDEX CONCURRENTLY, docs/admin/DEPLOY_ORDER.md) is taken over with no
    -- second build; one under that name that isn't exactly a valid unique (business_id, id) index stops the file
    if to_regclass('public.customers_business_id_id_key') is not null then
      if not exists (select 1 from pg_index i where i.indexrelid = to_regclass('public.customers_business_id_id_key')
                       and i.indrelid = 'public.customers'::regclass and i.indisunique and i.indisvalid and i.indpred is null
                       and pg_get_indexdef(i.indexrelid) = 'CREATE UNIQUE INDEX customers_business_id_id_key ON public.customers USING btree (business_id, id)') then
        raise exception 'VERSION_MISMATCH: an index customers_business_id_id_key exists and is not a valid unique (business_id, id) index (drop it and build it again, docs/admin/DEPLOY_ORDER.md)';
      end if;
      alter table public.customers add constraint customers_business_id_id_key unique using index customers_business_id_id_key;
    else
      alter table public.customers add constraint customers_business_id_id_key unique (business_id, id);
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_merge_ledger', 'created: constraint customers_business_id_id_key', 'created by this migration', md5('created')) on conflict (migration, signature) do nothing;
  end if;
  if to_regclass('public.zella_customer_merges') is null then
    create table public.zella_customer_merges (
      business_id uuid not null,
      dropped_id uuid not null,
      kept_id uuid not null,
      merged_at timestamptz not null,
      constraint zella_customer_merges_pkey primary key (business_id, dropped_id),
      constraint zella_customer_merges_dropped_fkey foreign key (business_id, dropped_id) references public.customers (business_id, id) on delete cascade,
      constraint zella_customer_merges_kept_fkey foreign key (business_id, kept_id) references public.customers (business_id, id) on delete cascade,
      constraint zella_customer_merges_not_self check (dropped_id <> kept_id)
    );
    create index zella_customer_merges_kept_idx on public.zella_customer_merges (business_id, kept_id);   -- DB-15
    comment on table public.zella_customer_merges is
      'Zella Voice: one row per customer merged away (dropped into kept, at merged_at); written only by zella_merge_customers. The one source of merge provenance. Server only.';
    alter table public.zella_customer_merges enable row level security;
    revoke all on table public.zella_customer_merges from public, anon, authenticated, service_role;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_merge_ledger', 'created: table zella_customer_merges', 'created by this migration', md5('created')) on conflict (migration, signature) do nothing;
  end if;
end $$;

-- the one safe reader of a time in consent evidence or customer metadata (ARC-7): a value that is not an ISO time with
-- its offset (as jsonb writes a timestamptz) reads as NULL, never an error. Immutable: with its offset given, the result
-- does not depend on the time zone or date style. Server only
create or replace function public.zella_evidence_time(p_evidence jsonb, p_key text) returns timestamptz
language plpgsql immutable set search_path = '' as $f$
declare v text;
begin
  if jsonb_typeof(p_evidence) is distinct from 'object' or jsonb_typeof(p_evidence -> p_key) is distinct from 'string' then return null; end if;
  v := p_evidence ->> p_key;
  if v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,6})?(Z|[+-][0-9]{2}(:?[0-9]{2}(:?[0-9]{2})?)?)$' then return null; end if;
  begin
    return v::timestamptz;
  exception when data_exception then return null;
  end;
end $f$;
revoke all on function public.zella_evidence_time(jsonb, text) from public, anon, authenticated, service_role;

-- the merge time on a consent row is trusted only when the merge ledger confirms it (CodeAnt P2 on #728, ruling: merge
-- provenance comes from the server-only ledger zella_customer_merges, written only by zella_merge_customers): a row's
-- evidence merged_at counts only when the ledger holds a merge in that business of the record named by its merge_of,
-- at exactly that time. Anything else (a value written around the guard, a legacy row, no ledger yet) is NULL: the
-- opt-in then counts as an ordinary row. Never an error. Server only
create or replace function public.zella_merge_marker_time(p_business_id uuid, p_evidence jsonb) returns timestamptz
language plpgsql stable set search_path = '' as $f$
declare v_at timestamptz := public.zella_evidence_time(p_evidence, 'merged_at'); v_of uuid;
begin
  if v_at is null or jsonb_typeof(p_evidence -> 'merge_of') is distinct from 'string'
     or (p_evidence ->> 'merge_of') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     or to_regclass('public.zella_customer_merges') is null then
    return null;
  end if;
  v_of := (p_evidence ->> 'merge_of')::uuid;
  if exists (select 1 from public.zella_customer_merges m where m.business_id = p_business_id and m.dropped_id = v_of and m.merged_at = v_at) then
    return v_at;
  end if;
  return null;
end $f$;
revoke all on function public.zella_merge_marker_time(uuid, jsonb) from public, anon, authenticated, service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_evidence_time(jsonb,text)'::regprocedure)) <> '4be8b3fa9720cedf95afbadd48ab86ee'
     or md5(pg_get_functiondef('public.zella_merge_marker_time(uuid,jsonb)'::regprocedure)) <> 'f4a0da9805b015bd84fa1830e4cd8f78' then
    raise exception 'VERSION_MISMATCH: zella_evidence_time or zella_merge_marker_time did not become this file''s version';
  end if;
end $$;
commit;
