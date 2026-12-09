-- Zella Voice: a released number goes to a different business only through an approved number move (owner decision
-- D-89, 4 Dec 2026; TEN-11, NN-6, AA14).
-- WHY: zella_admin_number_release deletes a paused number's row. Nothing remembered which business it came from, so
-- an admin with telephony.manage could pause and release business A's number and assign it to business B at once,
-- without the losing business's consent, an owner's approval and the 24 hour hold a number move needs. A's callers
-- would then reach B.
-- WHAT:
--   1. released_phone_numbers: one row per released number (e164), the business it last belonged to and when.
--      Tenant owned (business_id, removed with the business), server only: row security on, no policies, nothing
--      granted. Filled by a BEFORE DELETE trigger on business_phone_numbers (zella_released_number_record), so every
--      release path is covered; a number removed with its whole business is not recorded. A TRUNCATE skips row
--      triggers, so a BEFORE TRUNCATE trigger (zella_released_number_record_all) records every number it removes the
--      same way (CodeAnt on #263: the server key may truncate the table). Both triggers take a per
--      number transaction lock first, so an assignment made while a release of that number is still in progress waits
--      for it and then sees its record (CodeAnt, PR #266). The guard checks by writing (insert on conflict), so a
--      repeatable read or serializable assignment whose snapshot predates the release fails with a serialization
--      error instead of missing the record.
--   2. released_phone_ids: the voice provider phone ID of each released number that had one, with the same business,
--      filled by the same triggers (tenant review of #266, P1: production's zella_business_for_number routes a call by
--      that ID alone and prefers it, so a released ID given to another business would send the old callers there).
--   3. A BEFORE INSERT OR UPDATE OF vapi_phone_number_id trigger (zella_released_number_guard) refuses a released
--      number, and a released phone ID on a new row or as a first voice link, for any other business
--      (NUMBER_RELEASED_ELSEWHERE for the number, PHONE_ID_RELEASED_ELSEWHERE for the phone ID; check_violation). Assigning it back to the same business is allowed, as today, and
--      clears the record. To give it to another business: assign it back to the business it left, then a number move
--      (sql/zella_number_moves.sql: consent, an owner's approval, the 24 hour hold). Moves change business_id on an
--      existing row, so they are not affected.
-- No existing rows change; numbers released before this file are not recorded (production's release audit rows hold no
-- business match to rely on, and the release function came with no history table).
-- WHO CAN DO WHAT AFTER: nobody reads or writes released_phone_numbers except through the triggers; a different
-- business gets a released number only through an approved move.
-- NEEDS: sql/zella_phone_routing_identity.sql, enabled and exactly its version (a number's e164 can't be changed in
-- place and its business can't be changed directly, so the record can't be dodged by editing another row). Apply before deploying owner-provision-business (it answers the refusal with a 409).
-- VERSION GUARD (DB-3): the table, functions and triggers must be absent or exactly this file's (functions record
-- 8cae8b01a021f90f4c590c608384f9f0, guard cd6e3cdc901f1cc704d376b08e24c759, record_all 693a25c99e5ce702467f2ca4d4f3c8a1;
-- triggers b373e7b0b13c59af929671b83013111b, e1bf404269ea044f000a0c873dee4959, b220002d44716a044438ce26f09af230);
-- otherwise VERSION_MISMATCH. Safe to run twice (DB-2). Run at read committed under the zella_schema_change lock.
-- VERIFY: tests/released_number_moves/run.sh on an isolated database.
-- ROLLBACK: sql/rollback/zella_released_number_moves_rollback.sql (drops the triggers and functions; keeps both tables
-- with their records, DB-4).
-- KNOWN BEHAVIOR (by design): a number removed together with its whole business is not recorded, so it is free at once
-- and whoever gets it next receives that removed business's callers.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare r record; f regprocedure;
begin
  -- the routing guard must be there, enabled and exactly its file's version (function and trigger), not just named
  if to_regclass('public.business_phone_numbers') is null
     or to_regprocedure('public.zella_phone_routing_identity_guard()') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_phone_routing_identity_guard()'))) <> 'c65bb7d1ee170217a6c6a45e946dcc06'
     or not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_routing_identity_guard'
                      and tgenabled = 'O' and md5(pg_get_triggerdef(oid)) = '3538d8f46f5ea4b559fa3412d6cdbf7d') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_phone_routing_identity.sql first (its guard must be enabled and unchanged)';
  end if;
  for r in select * from (values ('public.zella_released_number_record()', '8cae8b01a021f90f4c590c608384f9f0'), ('public.zella_released_number_guard()', 'cd6e3cdc901f1cc704d376b08e24c759'),
                                 ('public.zella_released_number_record_all()', '693a25c99e5ce702467f2ca4d4f3c8a1')) v(sig, want) loop
    f := to_regprocedure(r.sig);
    if f is not null and md5(pg_get_functiondef(f)) <> r.want then raise exception 'VERSION_MISMATCH: % is not this file''s version', r.sig; end if;
  end loop;
  for r in select * from (values ('zella_released_number_record', 'b373e7b0b13c59af929671b83013111b'), ('zella_released_number_guard', 'e1bf404269ea044f000a0c873dee4959'),
                                 ('zella_released_number_record_all', 'b220002d44716a044438ce26f09af230')) v(tg, want) loop
    if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = r.tg
                 and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> r.want)) then
      raise exception 'VERSION_MISMATCH: the % trigger is not this file''s version', r.tg;
    end if;
  end loop;
  if to_regclass('public.released_phone_numbers') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.released_phone_numbers') and objsubid = 0
          and description = 'Zella Voice released numbers (sql/zella_released_number_moves.sql)') then
    raise exception 'VERSION_MISMATCH: public.released_phone_numbers exists but is not this file''s table';
  end if;
  if to_regclass('public.released_phone_ids') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.released_phone_ids') and objsubid = 0
          and description = 'Zella Voice released phone IDs (sql/zella_released_number_moves.sql)') then
    raise exception 'VERSION_MISMATCH: public.released_phone_ids exists but is not this file''s table';
  end if;
  -- and each kept table has its unique key, which the triggers' ON CONFLICT needs (CodeAnt on #266): a table with the
  -- comment but not the key is refused, never adopted
  for r in select * from (values ('public.released_phone_numbers', 'e164'), ('public.released_phone_ids', 'vapi_phone_number_id')) v(tbl, col) loop
    if to_regclass(r.tbl) is not null and not exists (
         select 1 from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = i.indkey[0]
          where i.indrelid = to_regclass(r.tbl) and i.indisunique and i.indisvalid and i.indnkeyatts = 1
            and i.indpred is null and i.indexprs is null and a.attname = r.col) then
      raise exception 'VERSION_MISMATCH: % exists but has no unique key on %', r.tbl, r.col;
    end if;
  end loop;
end $$;

create table if not exists public.released_phone_numbers (
  e164 text primary key,
  business_id uuid not null references public.businesses(id) on delete cascade,
  released_at timestamptz not null default now()
);
comment on table public.released_phone_numbers is 'Zella Voice released numbers (sql/zella_released_number_moves.sql)';
create index if not exists released_phone_numbers_business_id_idx on public.released_phone_numbers (business_id);
alter table public.released_phone_numbers enable row level security;
revoke all on table public.released_phone_numbers from public, anon, authenticated, service_role;

-- the voice provider phone ID of each released number that had one (tenant review of #266, P1): calls are routed by it
-- alone, so it follows the same rule as the number
create table if not exists public.released_phone_ids (
  vapi_phone_number_id text primary key,
  business_id uuid not null references public.businesses(id) on delete cascade,
  released_at timestamptz not null default now()
);
comment on table public.released_phone_ids is 'Zella Voice released phone IDs (sql/zella_released_number_moves.sql)';
create index if not exists released_phone_ids_business_id_idx on public.released_phone_ids (business_id);
alter table public.released_phone_ids enable row level security;
revoke all on table public.released_phone_ids from public, anon, authenticated, service_role;

create or replace function public.zella_released_number_record() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- before the row goes: an assignment of this number or its voice provider phone ID waits until the release commits,
  -- then sees the record (the number's lock first, then the ID's, the order the guard takes them)
  perform pg_advisory_xact_lock(hashtextextended('zella_phone_number:' || old.e164, 0));
  if old.vapi_phone_number_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_id:' || old.vapi_phone_number_id, 0));
  end if;
  -- a number removed together with its business is not recorded: that business is gone
  if exists (select 1 from public.businesses where id = old.business_id) then
    insert into public.released_phone_numbers (e164, business_id, released_at) values (old.e164, old.business_id, now())
    on conflict (e164) do update set business_id = excluded.business_id, released_at = excluded.released_at;
    if old.vapi_phone_number_id is not null then
      insert into public.released_phone_ids (vapi_phone_number_id, business_id, released_at) values (old.vapi_phone_number_id, old.business_id, now())
      on conflict (vapi_phone_number_id) do update set business_id = excluded.business_id, released_at = excluded.released_at;
    end if;
  end if;
  return old;
end $$;

create or replace function public.zella_released_number_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_from uuid;
begin
  -- the number: on insert only (#263 keeps a registered number from changing in place)
  if tg_op = 'INSERT' then
    -- waits for a release of this number still in progress (zella_released_number_record), then reads what it committed
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_number:' || new.e164, 0));
    -- a write, not a read, so no snapshot can miss the record: at read committed it takes the committed record (its
    -- business kept) or adds a placeholder for this business; at repeatable read or serializable a record committed
    -- after the transaction's snapshot is a serialization failure, never a pass (CodeAnt, PR #266)
    insert into public.released_phone_numbers as r (e164, business_id) values (new.e164, new.business_id)
    on conflict (e164) do update set business_id = r.business_id
    returning r.business_id into v_from;
    -- D-89: another business gets a released number only through an approved number move
    if v_from <> new.business_id then
      raise exception 'NUMBER_RELEASED_ELSEWHERE' using errcode = 'check_violation',
        hint = 'Assign it back to the business it was released from, then move it with a number move.';
    end if;
    delete from public.released_phone_numbers where e164 = new.e164;   -- back with the business it left (or never released), as today
  end if;
  -- the voice provider phone ID, on a new row or a first voice link: calls are routed by it alone
  -- (zella_business_for_number), so a released one goes to another business only through a number move too (tenant
  -- review of #266, P1). The same lock and write as for the number.
  if new.vapi_phone_number_id is not null and (tg_op = 'INSERT' or new.vapi_phone_number_id is distinct from old.vapi_phone_number_id) then
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_id:' || new.vapi_phone_number_id, 0));
    insert into public.released_phone_ids as r (vapi_phone_number_id, business_id) values (new.vapi_phone_number_id, new.business_id)
    on conflict (vapi_phone_number_id) do update set business_id = r.business_id
    returning r.business_id into v_from;
    -- its own code (CodeAnt on #266): the number on this row may never have been released; it is the voice line ID
    if v_from <> new.business_id then
      raise exception 'PHONE_ID_RELEASED_ELSEWHERE' using errcode = 'check_violation',
        hint = 'This voice line ID belongs to a number another business released. Give that number back to that business, then move it with a number move.';
    end if;
    delete from public.released_phone_ids where vapi_phone_number_id = new.vapi_phone_number_id;
  end if;
  return new;
end $$;
create or replace function public.zella_released_number_record_all() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- TRUNCATE removes every number without the row trigger above: record each one the same way (CodeAnt on #263). The
  -- table's exclusive lock already makes any assignment wait until this commits
  insert into public.released_phone_numbers (e164, business_id, released_at)
  select n.e164, n.business_id, now() from public.business_phone_numbers n
   where exists (select 1 from public.businesses b where b.id = n.business_id)
  on conflict (e164) do update set business_id = excluded.business_id, released_at = excluded.released_at;
  insert into public.released_phone_ids (vapi_phone_number_id, business_id, released_at)
  select n.vapi_phone_number_id, n.business_id, now() from public.business_phone_numbers n
   where n.vapi_phone_number_id is not null and exists (select 1 from public.businesses b where b.id = n.business_id)
  on conflict (vapi_phone_number_id) do update set business_id = excluded.business_id, released_at = excluded.released_at;
  return null;
end $$;
revoke all on function public.zella_released_number_record(), public.zella_released_number_record_all(), public.zella_released_number_guard() from public, anon, authenticated, service_role;

do $$ begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_released_number_record') then
    create trigger zella_released_number_record before delete on public.business_phone_numbers
      for each row execute function public.zella_released_number_record();
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_released_number_guard') then
    create trigger zella_released_number_guard before insert or update of vapi_phone_number_id on public.business_phone_numbers
      for each row execute function public.zella_released_number_guard();
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_released_number_record_all') then
    create trigger zella_released_number_record_all before truncate on public.business_phone_numbers
      for each statement execute function public.zella_released_number_record_all();
  end if;
end $$;
commit;
