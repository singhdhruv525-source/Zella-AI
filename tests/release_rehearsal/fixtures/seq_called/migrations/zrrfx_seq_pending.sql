-- Fixture (release rehearsal): NOT safe to run twice on purpose: each run moves the value the sequence hands out next,
-- with is_called false every time (setval(s, n + 1, false)): pg_sequences shows null for both runs.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create sequence if not exists public.zrrfx_seq_pending;
select setval('public.zrrfx_seq_pending', last_value + 1, false) from public.zrrfx_seq_pending;
commit;
