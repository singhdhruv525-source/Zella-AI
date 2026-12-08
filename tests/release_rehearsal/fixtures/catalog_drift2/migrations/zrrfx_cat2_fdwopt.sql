-- Fixture (release rehearsal): adds an option to the foreign data wrapper only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if not exists (select 1 from pg_foreign_data_wrapper where fdwname = 'zrrfx_fdw' and 'zrr_w2=1' = any (coalesce(fdwoptions, '{}'))) then
    alter foreign data wrapper zrrfx_fdw options (add zrr_w2 '1');
  end if;
end $a$;
commit;
