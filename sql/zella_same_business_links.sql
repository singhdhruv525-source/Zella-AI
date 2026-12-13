-- Every link between two business-owned rows stays inside one business, enforced by the database (backend check
-- 13 Dec 2026, item 10; TEN-5: "rows may only link to rows of the same business, enforced by the database with
-- composite foreign keys that include business_id"). Safe to run twice. Rollback:
-- sql/rollback/zella_same_business_links_rollback.sql. Verify: tests/same_business_links/run.sh on an ISOLATED copy of
-- production (tests/lib/build_live.sh). Never production.
-- WHY: 130 single-column foreign keys link one business-owned table to another (appointments.customer_id -> customers,
-- callback_attempts.callback_id -> callbacks, ...). They prove the row exists, not that it belongs to the same
-- business. Today the writes go through functions that check, and the one table app users write directly
-- (knowledge_items) is guarded by a trigger, so nothing was exploitable; production had 0 mismatched rows on
-- 13 Dec 2026. This adds the database's own guarantee next to every such link.
-- HOW, for every single-column foreign key from a table with business_id to another table with business_id (except the
-- table businesses, and links on business_id itself):
--   1. the parent gets a unique index on (business_id, <referenced column>) if it has none (the referenced column is
--      already unique, so this never refuses an existing row);
--   2. the child gets a second foreign key (business_id, <column>) -> parent (business_id, <referenced column>),
--      added NOT VALID and then validated. It is NO ACTION: the existing key keeps deciding deletes (cascade, set null,
--      restrict), and a null link or a null business_id is not checked (MATCH SIMPLE), as before.
--   Each added key and index is recorded in public.zella_same_business_links (server only), so the rollback removes
--   exactly what this file added. Links that already have such a key are left alone.
-- It applies to the links that exist when it runs (it runs last in the deploy order, after every pending file).
-- WHO CAN DO WHAT AFTER: unchanged, except that a write linking rows of two businesses is refused (23503), even from
-- server code.
-- VERSION GUARD (DB-3): refuses (VERSION_MISMATCH) if any existing row already links two businesses, naming the links,
-- so nothing is half applied; the record table must be this file's if it exists.
-- VERIFY: select count(*) from public.zella_same_business_links;
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- every key added below locks its two tables against writes until commit (the whole file takes well under a second on
-- production's data); never wait in a queue for a lock while holding those: if a table is busy, stop and change nothing
set local lock_timeout = '3s';

create table if not exists public.zella_same_business_links (
  kind text not null check (kind in ('index', 'constraint')),
  table_name text not null,
  object_name text not null,
  added_at timestamptz not null default now(),
  primary key (kind, table_name, object_name)
);
alter table public.zella_same_business_links enable row level security;
revoke all on public.zella_same_business_links from public, anon, authenticated;
comment on table public.zella_same_business_links is
  'What sql/zella_same_business_links.sql added (composite same-business keys and their parent indexes), for its exact rollback.';

do $$
declare
  l record; bad text := ''; n bigint; idx text; con text;
begin
  -- the links to cover: single-column keys from a business-owned table to another business-owned table
  create temp table zz_links on commit drop as
  select c.oid con_oid, c.conname, cl.relname child, pcl.relname parent, a.attname col, pa.attname pcol
    from pg_constraint c join pg_class cl on cl.oid = c.conrelid join pg_class pcl on pcl.oid = c.confrelid
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    join pg_attribute pa on pa.attrelid = c.confrelid and pa.attnum = c.confkey[1]
   where c.contype = 'f' and array_length(c.conkey, 1) = 1 and c.conparentid = 0
     and cl.relnamespace = 'public'::regnamespace and pcl.relnamespace = 'public'::regnamespace
     and pcl.relname <> 'businesses' and a.attname <> 'business_id'
     and exists (select 1 from pg_attribute x where x.attrelid = c.conrelid and x.attname = 'business_id' and not x.attisdropped)
     and exists (select 1 from pg_attribute x where x.attrelid = c.confrelid and x.attname = 'business_id' and not x.attisdropped);

  -- refuse before changing anything if a row already crosses businesses
  for l in select * from zz_links loop
    execute format('select count(*) from public.%I c join public.%I p on p.%I = c.%I where c.business_id <> p.business_id',
                   l.child, l.parent, l.pcol, l.col) into n;
    if n > 0 then bad := bad || format(' %s.%s->%s (%s rows)', l.child, l.col, l.parent, n); end if;
  end loop;
  if bad <> '' then raise exception 'VERSION_MISMATCH: rows already link two businesses:%', bad; end if;

  for l in select * from zz_links order by child, col loop
    -- 1. the parent's (business_id, referenced column) unique index
    if not exists (
      select 1 from pg_index x
       where x.indrelid = ('public.' || l.parent)::regclass and x.indisunique and x.indisvalid and x.indisready
         and x.indpred is null and x.indexprs is null
         and x.indnkeyatts = 2
         and (select array_agg(attname order by attname) from pg_attribute where attrelid = x.indrelid and attnum = any(x.indkey))
             = (select array_agg(v order by v) from unnest(array['business_id', l.pcol]) v)) then
      idx := left(l.parent, 40) || '_biz_' || left(l.pcol, 12) || '_key';
      execute format('create unique index %I on public.%I (business_id, %I)', idx, l.parent, l.pcol);
      insert into public.zella_same_business_links (kind, table_name, object_name) values ('index', l.parent, idx);
    end if;
    -- 2. the child's (business_id, column) key
    if not exists (
      select 1 from pg_constraint c
       where c.conrelid = ('public.' || l.child)::regclass and c.contype = 'f' and c.confrelid = ('public.' || l.parent)::regclass
         and array_length(c.conkey, 1) = 2
         and (select array_agg(attname order by attname) from pg_attribute where attrelid = c.conrelid and attnum = any(c.conkey))
             = (select array_agg(v order by v) from unnest(array['business_id', l.col]) v)) then
      con := left(l.conname, 50) || '_same_biz';
      execute format('alter table public.%I add constraint %I foreign key (business_id, %I) references public.%I (business_id, %I) not valid',
                     l.child, con, l.col, l.parent, l.pcol);
      execute format('alter table public.%I validate constraint %I', l.child, con);
      insert into public.zella_same_business_links (kind, table_name, object_name) values ('constraint', l.child, con);
    end if;
  end loop;
end $$;
commit;
