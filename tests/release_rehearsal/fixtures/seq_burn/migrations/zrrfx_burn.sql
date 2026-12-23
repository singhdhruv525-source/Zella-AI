-- Fixture (release rehearsal): NOT safe to run twice on purpose: each run takes the sequence's next value.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create sequence if not exists public.zrrfx_burn;
select nextval('public.zrrfx_burn');
commit;
