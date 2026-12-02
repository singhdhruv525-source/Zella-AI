-- Rollback of sql/zella_location_close_choices.sql: drops the three functions and location_close_moves.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since); ROLLBACK_BLOCKED (bookings were already moved or
-- cancelled through it: that record stays, DB-4). Bookings, callbacks, drafts and queued messages are never touched.
-- Safe to run twice.
begin;
do $$
declare f record; v boolean;
  owned constant jsonb := '{
    "public.zella_location_fit(uuid,uuid)": "4aa4402e4106f8dbdb96186ab214a76e",
    "public.zella_location_close_preview(uuid,uuid)": "7de8a3f9b3c2eb421a70b9a1cff1de7a",
    "public.zella_location_close_move(uuid,uuid,boolean,text)": "172d1c4c39d0091e4a175eca72a3d21e"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_close_choices.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.location_close_moves') is not null then
    execute 'select exists (select 1 from public.location_close_moves)' into v;
    if v then raise exception 'ROLLBACK_BLOCKED: bookings were moved or cancelled for a closing location'; end if;
  end if;
end $$;
drop function if exists public.zella_location_close_move(uuid, uuid, boolean, text);
drop function if exists public.zella_location_close_preview(uuid, uuid);
drop function if exists public.zella_location_fit(uuid, uuid);
drop table if exists public.location_close_moves;
commit;
