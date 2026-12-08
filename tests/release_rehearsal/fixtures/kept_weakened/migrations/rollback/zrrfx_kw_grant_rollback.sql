-- Fixture (release rehearsal): NOT exact on purpose: keeps its table but weakens it (the rollback grants it, and one of its columns, to anon).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
grant select on public.zrrfx_kwgrant to anon;
grant update (note) on public.zrrfx_kwgrant to anon;
commit;
