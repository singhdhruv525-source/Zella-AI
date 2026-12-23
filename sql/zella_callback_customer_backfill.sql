-- Zella Voice: one-time backfill for sql/zella_callback_customer.sql (owner decision, 6 Dec 2026; DB-5: a data change
-- the owner approved, run only with the owner's approval at deploy, after a backup).
-- WHY: sql/zella_callback_customer.sql adds callbacks.contact_unverified with the default false, so every callback made
--   before it counts as "the number is the caller ID". Some live callbacks with no customer were made from a number the
--   caller only said, before the fix. A later call from that number's real owner would combine into a stranger's old
--   callback.
-- WHAT: marks contact_unverified = true on live callbacks (status not completed, cancelled or needs_review) with no
--   customer whose number is not their own call's caller ID: a number the caller only said, no call at all (staff,
--   system or text callbacks), or a call of another business. That is the rule sql/zella_callback_customer.sql applies
--   to new callbacks. Nothing else changes: no other column, no other row.
--   Each row it marks is recorded in zella_callback_unverified_backfill (callback, its business, when), which is what
--   the rollback turns back. A child of callbacks, so tenant owned (TEN-1, TEN-10): business_id not null, a foreign
--   key to businesses, and a composite foreign key (business_id, callback_id) to callbacks (business_id, id) on delete
--   cascade, so a row can only name its callback's own business (TEN-5). For that key, a unique index on callbacks
--   (business_id, id) is added (callbacks_business_id_id_key; checked by its exact definition; made and marked by its
--   comment only when absent; the rollback drops it only when this file made it and no constraint uses it). business_id is indexed (DB-15). Server only:
--   row security on, no policies, no grants. It is listed in the failed payment stop's payment_stop_tables (#676,
--   D-124) as not guarded, ('zella_callback_unverified_backfill', false, 'written by the server, or a record of another
--   write'); the list is made, empty and in #676's shape, if #676 isn't applied yet, so the two files apply in either
--   order (the pattern of #705).
-- DEPENDS ON: sql/zella_callback_customer.sql applied (the column and its index).
-- SAFE TO RUN TWICE (DB-2): a second run marks only rows not marked yet (none, unless new ones appeared) and records
--   each row once.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock; it locks callbacks against writes
--   (share row exclusive) while it marks, so a callback made at that moment is either seen or made after with its flag.
-- BEFORE (DEPLOY_ORDER): back up the rows it will touch, read only:
--   select c.* from public.callbacks c left join public.calls k on k.id = c.call_id and k.business_id = c.business_id
--    where c.customer_id is null and not c.contact_unverified and c.contact_number is not null
--      and c.status not in ('completed', 'cancelled', 'needs_review') and c.created_by is distinct from 'staff'
--      and (k.id is null or not coalesce(public.zella_digits(k.from_number) = public.zella_digits(c.contact_number), false));
-- VERIFY: select count(*) from public.zella_callback_unverified_backfill;  -- the number of rows marked
-- ROLLBACK: sql/rollback/zella_callback_customer_backfill_rollback.sql (exact: turns back exactly the recorded rows,
--   refuses BACKFILL_CONFLICT if one would then share its number and reason with another live callback of an unknown
--   caller, drops the record table). Run it before sql/zella_callback_customer.sql's rollback (that one refuses while
--   this record table exists).
-- Rules: DB-2, DB-4, DB-5, TEN-1, TEN-2, SEC-7, D-128.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$ begin
  if to_regclass('public.callbacks_one_live_customer_idx') is null or not exists (select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'callbacks' and column_name = 'contact_unverified') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_callback_customer.sql first';
  end if;
  if to_regclass('public.callbacks_business_id_id_key') is not null
     and pg_get_indexdef(to_regclass('public.callbacks_business_id_id_key')) <> 'CREATE UNIQUE INDEX callbacks_business_id_id_key ON public.callbacks USING btree (business_id, id)' then
    raise exception 'VERSION_MISMATCH: callbacks_business_id_id_key is not the index this file adds';
  end if;
  if to_regclass('public.zella_callback_unverified_backfill') is not null and (
       (select string_agg(c.conname || ':' || pg_get_constraintdef(c.oid), ',' order by c.conname) from pg_constraint c
         where c.conrelid = to_regclass('public.zella_callback_unverified_backfill'))
       is distinct from 'zella_callback_unverified_backfill_business_fkey:FOREIGN KEY (business_id) REFERENCES businesses(id) ON DELETE CASCADE,zella_callback_unverified_backfill_callback_fkey:FOREIGN KEY (business_id, callback_id) REFERENCES callbacks(business_id, id) ON DELETE CASCADE,zella_callback_unverified_backfill_pkey:PRIMARY KEY (callback_id)') then
    raise exception 'VERSION_MISMATCH: zella_callback_unverified_backfill is not this file''s table';
  end if;
  if to_regclass('public.zella_callback_unverified_backfill') is not null and (select string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod), ',' order by a.attnum)
       from pg_attribute a where a.attrelid = to_regclass('public.zella_callback_unverified_backfill') and a.attnum > 0 and not a.attisdropped)
     <> 'callback_id:uuid,business_id:uuid,marked_at:timestamp with time zone' then
    raise exception 'VERSION_MISMATCH: zella_callback_unverified_backfill is not this file''s table';
  end if;
end $$;

-- the composite key's target: one row per (business, id) on callbacks, as id alone already is
-- made, and marked as this file's, only when absent: an index someone else made stays theirs (the rollback drops only
-- this file's, and only when nothing uses it)
do $$ begin
  if to_regclass('public.callbacks_business_id_id_key') is null then
    create unique index callbacks_business_id_id_key on public.callbacks (business_id, id);
    comment on index public.callbacks_business_id_id_key is 'Zella Voice: (business, id) for composite foreign keys (TEN-5); added by sql/zella_callback_customer_backfill.sql';
  end if;
end $$;
create table if not exists public.zella_callback_unverified_backfill (
  callback_id uuid,
  business_id uuid not null,
  marked_at timestamptz not null default now(),
  constraint zella_callback_unverified_backfill_pkey primary key (callback_id),
  constraint zella_callback_unverified_backfill_business_fkey foreign key (business_id) references public.businesses (id) on delete cascade,
  constraint zella_callback_unverified_backfill_callback_fkey foreign key (business_id, callback_id)
    references public.callbacks (business_id, id) on delete cascade
);
create index if not exists zella_callback_unverified_backfill_business_idx on public.zella_callback_unverified_backfill (business_id);
comment on table public.zella_callback_unverified_backfill is
  'Zella Voice: callbacks sql/zella_callback_customer_backfill.sql marked contact_unverified (the rollback turns exactly these back). Server only.';
alter table public.zella_callback_unverified_backfill enable row level security;
revoke all on public.zella_callback_unverified_backfill from public, anon, authenticated, service_role;

-- the failed payment stop's list (#676, D-124): this table is not guarded. An existing list must be #676's exactly
-- (columns, constraints, indexes, triggers; owner, grants, row security, comment, policies), as #705 checks it; any
-- other is refused (VERSION_MISMATCH), never adopted, and nothing changes.
do $$
declare t regclass := to_regclass('public.payment_stop_tables'); v_shape text; v_sec text; v_path text := current_setting('search_path');
begin
  if t is not null then
    perform set_config('search_path', 'public', true);   -- the definitions below print names the same way wherever it runs
    select md5(string_agg(x, ',' order by x collate "C")) into v_shape from (
      select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
        from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = t and a.attnum > 0 and not a.attisdropped
      union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
      union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
      union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) s;
    select md5((c.relowner = (select oid from pg_roles where rolname = current_user))::text || '|'
               || coalesce((select string_agg(case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end || ':'
                                              || a.privilege_type || ':' || a.is_grantable, ','
                                              order by case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end, a.privilege_type)
                              from aclexplode(c.relacl) a where a.grantee <> c.relowner), '') || '|' || c.relrowsecurity || '|' || c.relforcerowsecurity || '|'
               || coalesce(obj_description(c.oid, 'pg_class'), '') || '|'
               || coalesce((select string_agg(p.polname || p.polpermissive::text || p.polcmd::text || coalesce(pg_get_expr(p.polqual, p.polrelid), '')
                                              || coalesce(pg_get_expr(p.polwithcheck, p.polrelid), ''), ',' order by p.polname)
                              from pg_policy p where p.polrelid = c.oid), ''))
      into v_sec from pg_class c where c.oid = t;
    perform set_config('search_path', v_path, true);
    if v_shape is distinct from 'fea36dd1f7392465ef280286c2881aa3' or v_sec is distinct from 'a8887abf4ccbe74989681db0e78ede79' then
      raise exception 'VERSION_MISMATCH: a different payment_stop_tables already exists';
    end if;
  end if;
end $$;
create table if not exists public.payment_stop_tables (
  table_name text primary key,
  guarded boolean not null,
  why text not null
);
comment on table public.payment_stop_tables is
  'Zella Voice failed payment stop: every table with a business''s rows, guarded or not and why (sql/zella_payment_stop_writes.sql)';
alter table public.payment_stop_tables enable row level security;
revoke all on table public.payment_stop_tables from public, anon, authenticated, service_role;
grant select on table public.payment_stop_tables to service_role;
insert into public.payment_stop_tables (table_name, guarded, why)
values ('zella_callback_unverified_backfill', false, 'written by the server, or a record of another write')
on conflict (table_name) do nothing;

lock table public.callbacks in share row exclusive mode;
with marked as (
  update public.callbacks c set contact_unverified = true
   where c.id in (
     select c2.id from public.callbacks c2
       left join public.calls k on k.id = c2.call_id and k.business_id = c2.business_id
      where c2.customer_id is null and not c2.contact_unverified and c2.contact_number is not null
        and c2.status not in ('completed', 'cancelled', 'needs_review')
        and c2.created_by is distinct from 'staff'   -- a number staff typed in is trusted (owner, 6 Dec 2026)
        -- verified only when both numbers have digits and they are equal: no digits never verify each other
        and (k.id is null or not coalesce(public.zella_digits(k.from_number) = public.zella_digits(c2.contact_number), false)))
  returning c.id, c.business_id)
insert into public.zella_callback_unverified_backfill (callback_id, business_id)
select id, business_id from marked on conflict (callback_id) do nothing;
commit;
