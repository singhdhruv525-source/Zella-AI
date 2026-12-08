-- Fixture rollback: keeps the column and its rows, but also turns row security on (the change to catch)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_notes enable row level security;
commit;
