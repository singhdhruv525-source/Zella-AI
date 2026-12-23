-- Fixture (release rehearsal): NOT safe to run twice on purpose: each run flips the sequence between setval(s, 1, true)
-- and setval(s, 1, false); its last value stays 1, only is_called changes.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create sequence if not exists public.zrrfx_seq_toggle;
select setval('public.zrrfx_seq_toggle', 1, not is_called) from public.zrrfx_seq_toggle;
commit;
