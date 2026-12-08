-- Rollback of sql/zella_number_moves.sql: removes the five functions. number_moves and every row in it are kept (a
-- rollback never deletes data; applying the file again uses them). A completed move is not undone: the number stays
-- with the business it moved to (moving it back is a new move). Refuses (ROLLBACK_DRIFT) while a move is prepared or
-- approved, or if a function differs from that file's version. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record; v_busy boolean;
  mine constant jsonb := '{
    "public.zella_number_move_prepare(uuid,uuid,uuid,text,timestamp with time zone,text)": "de7d699899131b925a2e059fb3d79085",
    "public.zella_number_move_decide(uuid,uuid,boolean,text)": "f0b58a53785cc40253ac91bd7f623bea",
    "public.zella_number_move_complete(uuid,uuid)": "4ab99e2a8595d85c62a4e8b8200205d1",
    "public.zella_number_move_cancel(uuid,uuid,text)": "851e1ab7609fa0667be40da550e68b6e",
    "public.zella_number_moves(uuid,integer)": "fc95c167e36a38cdbd6af19a047074c6"
  }';
begin
  if to_regclass('public.number_moves') is not null then
    execute 'lock table public.number_moves in share row exclusive mode';
    execute 'select exists (select 1 from public.number_moves where status in (''prepared'', ''approved''))' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a number move is waiting or on hold; cancel or complete it first'; end if;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_number_moves.sql', f.sig;
    end if;
  end loop;
end $$;

drop function if exists public.zella_number_moves(uuid, integer);
drop function if exists public.zella_number_move_cancel(uuid, uuid, text);
drop function if exists public.zella_number_move_complete(uuid, uuid);
drop function if exists public.zella_number_move_decide(uuid, uuid, boolean, text);
drop function if exists public.zella_number_move_prepare(uuid, uuid, uuid, text, timestamptz, text);

commit;
