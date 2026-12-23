-- Fixture (release rehearsal): marks the run's own database as a template (its base rollback clears the mark, so the run can drop it).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin execute format('alter database %I is_template true', current_database()); end $a$;
commit;
