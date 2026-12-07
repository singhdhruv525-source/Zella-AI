-- Fixture (release rehearsal): drops what the file made, exactly.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop index if exists public.zrrki_k_idx;
drop index if exists public.zrrki_never_other_idx;
commit;
