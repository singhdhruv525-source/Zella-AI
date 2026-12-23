-- Fixture (release rehearsal): options on the foreign data wrapper, the server and the foreign table.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if not exists (select 1 from pg_foreign_server where srvname = 'zrrfx_srv' and srvoptions is not null) then
    alter foreign data wrapper zrrfx_fdw options (add zrr_w '1');
    alter server zrrfx_srv options (add zrr_s '1');
    alter foreign table public.zrrfx_ft options (add zrr_t '1');
  end if;
end $a$;
commit;
