-- Fixture (release rehearsal): locked, but NOT safe to run twice on purpose (a real failure).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table public.zrrfx_once2 (id int primary key);
commit;
