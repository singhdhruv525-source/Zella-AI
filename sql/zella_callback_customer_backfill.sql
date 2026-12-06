-- Zella Voice: one-time backfill for sql/zella_callback_customer.sql (owner decision, 6 Dec 2026; DB-5: a data change
-- the owner approved, run only with the owner's approval at deploy, after a backup).
-- WHY: sql/zella_callback_customer.sql adds callbacks.contact_unverified with the default false, so every callback made
--   before it counts as "the number is the caller ID". Some live callbacks with no customer were made from a number the
--   caller only said, before the fix. A later call from that number's real owner would combine into a stranger's old
--   callback.
-- WHAT: marks contact_unverified = true on live callbacks (status not completed, cancelled or needs_review) with no
--   customer whose call's caller ID differs from their number. Nothing else changes: no other column, no other row.
--   Each row it marks is recorded in zella_callback_unverified_backfill (callback, business, when), which is what the
--   rollback turns back. Server only: row security on, no policies, no grants.
-- DEPENDS ON: sql/zella_callback_customer.sql applied (the column and its index).
-- SAFE TO RUN TWICE (DB-2): a second run marks only rows not marked yet (none, unless new ones appeared) and records
--   each row once.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock; it locks callbacks against writes
--   (share row exclusive) while it marks, so a callback made at that moment is either seen or made after with its flag.
-- BEFORE (DEPLOY_ORDER): back up the rows it will touch, read only:
--   select c.* from public.callbacks c join public.calls k on k.id = c.call_id and k.business_id = c.business_id
--    where c.customer_id is null and not c.contact_unverified and c.contact_number is not null
--      and c.status not in ('completed', 'cancelled', 'needs_review')
--      and public.zella_digits(k.from_number) is distinct from public.zella_digits(c.contact_number);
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
  if to_regclass('public.zella_callback_unverified_backfill') is not null and (select string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod), ',' order by a.attnum)
       from pg_attribute a where a.attrelid = to_regclass('public.zella_callback_unverified_backfill') and a.attnum > 0 and not a.attisdropped)
     <> 'callback_id:uuid,business_id:uuid,marked_at:timestamp with time zone' then
    raise exception 'VERSION_MISMATCH: zella_callback_unverified_backfill is not this file''s table';
  end if;
end $$;

create table if not exists public.zella_callback_unverified_backfill (
  callback_id uuid primary key,
  business_id uuid not null references public.businesses(id) on delete cascade,
  marked_at timestamptz not null default now()
);
comment on table public.zella_callback_unverified_backfill is
  'Zella Voice: callbacks sql/zella_callback_customer_backfill.sql marked contact_unverified (the rollback turns exactly these back). Server only.';
alter table public.zella_callback_unverified_backfill enable row level security;
revoke all on public.zella_callback_unverified_backfill from public, anon, authenticated, service_role;

lock table public.callbacks in share row exclusive mode;
with marked as (
  update public.callbacks c set contact_unverified = true
    from public.calls k
   where k.id = c.call_id and k.business_id = c.business_id
     and c.customer_id is null and not c.contact_unverified and c.contact_number is not null
     and c.status not in ('completed', 'cancelled', 'needs_review')
     and public.zella_digits(k.from_number) is distinct from public.zella_digits(c.contact_number)
  returning c.id, c.business_id)
insert into public.zella_callback_unverified_backfill (callback_id, business_id)
select id, business_id from marked on conflict (callback_id) do nothing;
commit;
