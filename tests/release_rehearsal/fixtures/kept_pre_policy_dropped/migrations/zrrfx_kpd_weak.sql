-- Fixture (release rehearsal): on a table that existed before: row security off, its policy dropped, an index added.
begin;
do $$ begin if current_setting('transaction_isolation') <> 'read committed' then raise exception 'ISOLATION_REQUIRED'; end if; end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrkpd_t disable row level security;
drop policy if exists zrrkpd_p on public.zrrkpd_t;
create index if not exists zrrkpd_i on public.zrrkpd_t (business_id);
commit;
