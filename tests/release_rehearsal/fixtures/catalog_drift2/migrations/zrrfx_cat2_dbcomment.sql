-- Fixture (release rehearsal): a comment on this run's own database.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin execute format('comment on database %I is ''changed by a fixture''', current_database()); end $a$;
commit;
