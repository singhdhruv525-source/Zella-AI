-- Rollback of sql/zella_location_book_anyway.sql: puts zella_reservation_sync back exactly as archived, drops the two
-- triggers, the four functions, book_anyway_uses and business_book_anyway.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since, or the archive is missing); ROLLBACK_BLOCKED (a
-- business owner turned "book anyway" on, or a use by a person is recorded: the owner decides first, DB-4). Rows of
-- kind "existing" were derived from the bookings and are dropped with the table. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- appointments carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record; d text; a text;
  owned constant jsonb := '{
    "public.zella_book_anyway_trg()": "51119fcdcd435a253f5c410670f7b496",
    "public.zella_book_anyway_record()": "cc9dc4ee96bce8c3756dafcc09e5357b",
    "public.zella_book_anyway_set(uuid,boolean,text)": "0a25f99aab623b3ccc8918ebedd96dcb",
    "public.zella_book_anyway_uses(uuid,integer)": "6e50b73c275df862c6882ab7c8903949"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_book_anyway.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.book_anyway_uses') is null then return; end if;
  -- held to commit: a setter or a booking waits, then finds the tables gone; nothing is written between the check and the drops
  lock table public.appointments, public.business_book_anyway, public.book_anyway_uses in access exclusive mode;
  if exists (select 1 from public.business_book_anyway) or exists (select 1 from public.book_anyway_uses where kind = 'used') then
    raise exception 'ROLLBACK_BLOCKED: "book anyway" is on for a business or was used';
  end if;
  d := pg_get_functiondef('public.zella_reservation_sync()'::regprocedure);
  if md5(d) <> 'f459d80fa37ca49454d68a8b4b5a59b5' then
    if md5(d) <> 'ace7d7f928ede6c34281ad03f65566a3' then raise exception 'ROLLBACK_DRIFT: zella_reservation_sync is neither version'; end if;
    select definition into a from public.zella_function_archive where migration = 'zella_location_book_anyway' and signature = 'public.zella_reservation_sync()'
       and definition_md5 = 'f459d80fa37ca49454d68a8b4b5a59b5';
    if a is null then raise exception 'ROLLBACK_DRIFT: the archived zella_reservation_sync is missing'; end if;
    execute a;
  end if;
  delete from public.zella_function_archive where migration = 'zella_location_book_anyway';
end $$;

drop trigger if exists zella_book_anyway_record on public.appointments;
drop trigger if exists zella_appointment_book_anyway on public.appointments;
drop function if exists public.zella_book_anyway_uses(uuid, integer);
drop function if exists public.zella_book_anyway_set(uuid, boolean, text);
drop function if exists public.zella_book_anyway_record();
drop function if exists public.zella_book_anyway_trg();
drop table if exists public.book_anyway_uses;
drop table if exists public.business_book_anyway;

commit;
