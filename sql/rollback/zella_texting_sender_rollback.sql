-- Undoes sql/zella_texting_sender.sql exactly: restores production's zella_prepare_sms and zella_log_outbound_sms
-- (from zella_function_archive) and drops zella_text_sender and zella_text_item_finish. Customer texts then go from
-- the platform setting sms_from_number again. Refuses (ROLLBACK_DRIFT) if any function isn't exactly that file's
-- version (or production's): roll back sql/zella_texting_range_guard.sql first. Skipped texts stay skipped with
-- their reason. Safe to run twice.
begin;
do $$
declare f record; p regprocedure; a record;
begin
  for f in select * from (values
      ('public.zella_text_sender(uuid)', '17b86c9c2803653f762215b0d507de75', ''),
      ('public.zella_text_item_finish(uuid,jsonb,boolean,text)', '0b4ae2948a8595d31741dc8d467c844e', ''),
      ('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)', 'e1ea44e8e141a5bddc23075d4de67b3d', '8d7704f5f3400e7242fe00caede48b90'),
      ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', 'a82822b2f8a9c2e76391c59a84e95a3f', 'cd8574c3645cfd3137b0641806a3ae2c')) v(sig, mine, prod) loop
    p := to_regprocedure(f.sig);
    if p is not null and md5(pg_get_functiondef(p)) not in (f.mine, f.prod) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  if to_regprocedure('public.zella_sms_range_check(text)') is not null then
    raise exception 'ROLLBACK_DRIFT: sql/zella_texting_range_guard.sql is still applied; roll it back first';
  end if;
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
