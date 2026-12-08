-- Fixture (release rehearsal): one transaction whose dollar-quoted text has a line "commit;": quoted text, never a
-- transaction statement, so it applies.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_body (note text);
create or replace function public.zrrfx_body_note() returns text language sql as $b$ select 'begin;
commit;'::text $b$;
commit;
