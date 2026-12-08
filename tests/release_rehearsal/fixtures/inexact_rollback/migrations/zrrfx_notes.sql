-- Fixture (release rehearsal): a table and a function, safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_notes (id int primary key, body text not null);
create or replace function public.zrrfx_note_count() returns bigint language sql as $$ select count(*) from public.zrrfx_notes $$;
commit;
