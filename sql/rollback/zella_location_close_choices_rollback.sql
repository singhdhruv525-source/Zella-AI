-- Rollback of sql/zella_location_close_choices.sql: drops the three functions and location_close_moves.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since); ROLLBACK_BLOCKED (bookings were already moved or
-- cancelled through it: that record stays, DB-4). Bookings, callbacks, drafts and queued messages are never touched.
-- Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; v boolean;
  owned constant jsonb := '{
    "public.zella_location_fit(uuid,uuid)": "ea4f71644065f22fcafc30d1788e8578",
    "public.zella_location_close_preview(uuid,uuid)": "6c180fc189a2e74e63955e45bc99480e",
    "public.zella_location_close_move(uuid,uuid,boolean,text,uuid[])": "c22d3ac0c072df193f865ddc2be33968"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_close_choices.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.location_close_moves') is not null then
    lock table public.location_close_moves in access exclusive mode;   -- held to commit: a move waits, then fails and rolls back whole
    execute 'select exists (select 1 from public.location_close_moves)' into v;
    if v then raise exception 'ROLLBACK_BLOCKED: bookings were moved or cancelled for a closing location'; end if;
  end if;
end $$;
drop function if exists public.zella_location_close_move(uuid, uuid, boolean, text, uuid[]);
drop function if exists public.zella_location_close_preview(uuid, uuid);
drop function if exists public.zella_location_fit(uuid, uuid);
drop table if exists public.location_close_moves;
commit;
