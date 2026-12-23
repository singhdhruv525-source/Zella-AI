-- Fixture (release rehearsal): marks a sequence's first value as handed out (is_called; the same on every run).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select setval('public.zrrfx_seqhost_n_seq', 1, true);
commit;
