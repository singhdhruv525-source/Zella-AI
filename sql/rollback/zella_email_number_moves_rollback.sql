-- Rollback of sql/zella_email_number_moves.sql: drops the M8 trigger on number_moves and its function.
-- Queued emails are kept: they are the record of what was (or will be) sent, and the queue holds them without this
-- file. Refuses (ROLLBACK_DRIFT) if a function that file made has changed since. Roll this back before the source
-- migration it needs. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_email_number_move_trg()": "b44d9626b5121b205e43232d6f5b4a0a"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_number_moves.sql made', s;
    end if;
  end loop;
  if to_regclass('public.number_moves') is not null then drop trigger if exists zella_email_number_move on public.number_moves; end if;
end $$;
drop function if exists public.zella_email_number_move_trg();
commit;
