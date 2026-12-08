-- Fixture (release rehearsal): NOT exact on purpose: drops its policy and index, and revokes its grant.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop policy if exists zrrkd_own on public.zrrkd_t;
drop index if exists public.zrrkd_t_owner_idx;
revoke select on public.zrrkd_t from authenticated;
commit;
