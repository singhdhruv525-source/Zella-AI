-- Fixture (release rehearsal): moves a sequence's last value (the same on every run).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select setval('public.zrrfx_seqhost_id_seq', 500, true);
commit;
