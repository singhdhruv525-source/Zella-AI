-- Fixture (release rehearsal): NOT exact on purpose: keeps its table but weakens it (the rollback leaves the trigger disabled).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrfx_kwtrg disable trigger zrrfx_kw_t;
commit;
