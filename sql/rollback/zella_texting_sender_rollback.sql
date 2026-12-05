-- Undoes sql/zella_texting_sender.sql exactly: restores zella_prepare_sms and zella_log_outbound_sms as that file found
-- them (from zella_function_archive: production's, or for zella_prepare_sms sql/zella_live_switches.sql's) and drops
-- zella_text_sender and zella_text_item_finish. Customer texts then go from
-- the platform setting sms_from_number again. Refuses (ROLLBACK_DRIFT) if any function isn't exactly that file's
-- version (or the version it found): roll back sql/zella_texting_range_guard.sql first. Also refuses, changing nothing, if a
-- function still on this file's version has no archived original. Skipped texts stay skipped with their reason. Safe
-- to run twice.
begin;
do $$
declare f record; p regprocedure; a record;
  -- each function: this file's md5 -> the md5 it was applied to (for zella_prepare_sms production's, or
  -- sql/zella_live_switches.sql's); the new functions have no earlier version
  versions constant jsonb := '{
    "public.zella_text_sender(uuid)": {"17b86c9c2803653f762215b0d507de75": ""},
    "public.zella_text_item_finish(uuid,jsonb,boolean,text)": {"0b4ae2948a8595d31741dc8d467c844e": ""},
    "public.zella_prepare_sms(uuid,uuid,text,jsonb,text)": {"e1ea44e8e141a5bddc23075d4de67b3d": "8d7704f5f3400e7242fe00caede48b90",
                                                           "217d514d46d9fddda1f1bb7aef9cd16f": "d4d29b8c4ae326b01873024e20180de1"},
    "public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)": {"d4822732a8572cb7b921278f3398c90f": "cd8574c3645cfd3137b0641806a3ae2c"}}';
begin
  for f in select key as sig, value as map from jsonb_each(versions) loop
    p := to_regprocedure(f.sig);
    if p is not null and not (f.map ? md5(pg_get_functiondef(p)))
       and not exists (select 1 from jsonb_each_text(f.map) b where b.value = md5(pg_get_functiondef(p))) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  if to_regprocedure('public.zella_sms_range_check(text)') is not null then
    raise exception 'ROLLBACK_DRIFT: sql/zella_texting_range_guard.sql is still applied; roll it back first';
  end if;
  -- every function still on this file's version needs the version it was applied to in the archive before anything changes
  for f in select key as sig, value as map from jsonb_each(versions) where key in
      ('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)', 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)') loop
    p := to_regprocedure(f.sig);
    if p is not null and f.map ? md5(pg_get_functiondef(p)) then
      if to_regclass('public.zella_function_archive') is null then
        raise exception 'ROLLBACK_DRIFT: zella_function_archive is missing, so % can''t be restored; nothing changed', f.sig;
      end if;
      if not exists (select 1 from public.zella_function_archive where migration = 'zella_texting_sender' and signature = f.sig
                       and definition_md5 = f.map ->> md5(pg_get_functiondef(p)) and md5(definition) = definition_md5) then
        raise exception 'ROLLBACK_DRIFT: the original % is missing from zella_function_archive; nothing changed', f.sig;
      end if;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is not null then
    for a in select definition from public.zella_function_archive where migration = 'zella_texting_sender' loop
      execute a.definition;
    end loop;
    delete from public.zella_function_archive where migration = 'zella_texting_sender';
  end if;
  drop function if exists public.zella_text_item_finish(uuid, jsonb, boolean, text);
  drop function if exists public.zella_text_sender(uuid);
end $$;
commit;
