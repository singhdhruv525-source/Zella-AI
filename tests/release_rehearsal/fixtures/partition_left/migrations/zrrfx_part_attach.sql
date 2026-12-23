-- Fixture (release rehearsal): attaches the plain table as a partition (once).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin
  if not exists (select 1 from pg_inherits where inhrelid = 'public.zrrfx_child'::regclass) then
    alter table public.zrrfx_parent attach partition public.zrrfx_child for values from (1) to (100);
  end if;
end $a$;
commit;
