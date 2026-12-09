-- Fixture (release rehearsal): puts the draft version back.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_greeting() returns text language sql as $b$ select 'draft'::text $b$;
commit;
