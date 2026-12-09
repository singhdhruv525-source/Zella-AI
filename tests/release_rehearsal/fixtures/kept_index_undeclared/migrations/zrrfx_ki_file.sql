-- Fixture (release rehearsal): the same index left by the rollback, not declared: reported
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create index if not exists zrrki_k_idx on public.zrrki_t (k);
comment on index public.zrrki_k_idx is 'zrrfx_ki_file';
commit;
