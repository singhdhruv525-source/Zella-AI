-- Fixture (release rehearsal): NOT exact on purpose: keeps its table but weakens it (the rollback turns it off).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_kwrls disable row level security;
commit;
