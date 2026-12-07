-- Fixture (release rehearsal): adds an option to the foreign server only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if not exists (select 1 from pg_foreign_server where srvname = 'zrrfx_srv' and 'zrr_s2=1' = any (coalesce(srvoptions, '{}'))) then
    alter server zrrfx_srv options (add zrr_s2 '1');
  end if;
end $a$;
commit;
