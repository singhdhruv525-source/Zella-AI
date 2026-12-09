-- Fixture rollback: puts nothing back, on purpose. zrrfx_trim's apply deletes business B's customer so that the
-- rehearsal must report the loss at that apply (test.sh case 30 expects "FAIL zrrfx_trim: apply lost sample data"); a
-- rollback that restored the row would not change that result. A real rollback never loses data (DB-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
