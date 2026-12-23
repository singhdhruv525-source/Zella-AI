-- Fixture (release rehearsal): adds an option to the foreign table only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if not exists (select 1 from pg_foreign_table where ftrelid = 'public.zrrfx_ft'::regclass and 'zrr_t2=1' = any (coalesce(ftoptions, '{}'))) then
    alter foreign table public.zrrfx_ft options (add zrr_t2 '1');
  end if;
end $a$;
commit;
