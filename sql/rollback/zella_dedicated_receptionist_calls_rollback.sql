-- Zella Voice: rollback of sql/zella_dedicated_receptionist_calls.sql. Puts back production's zella_assistant_for_call
-- (c53f11fc) and part 2's zella_assistant_desired (85bf30f4) from zella_function_archive, each only when it is this
-- file's version now and its archived text is exactly the original (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE_MISSING otherwise),
-- and removes zella_assistant_parts, zella_assistant_raw and zella_assistant_saved_answer. assistant_deliveries'
-- delivery_mode and assistant_row (and the check) are dropped only while no row holds a value: once calls recorded
-- them they are kept, with their evidence (a rollback never deletes data; applying the file again reuses them).
-- Turning dedicated_receptionist_live off is the instant way back (every call is built again); this file is the slow
-- one. Read committed only, under the zella_schema_change lock; 2 second lock wait. Safe to run twice.
-- Verify: tests/dedicated_receptionist_calls/run.sh.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare f record; d text; a record; v_used boolean := false;
begin
  for f in select * from (values
      ('public.zella_assistant_parts(uuid)', '91417402545cbc258cf9c3dcbb992056'),
      ('public.zella_assistant_raw(text)', 'd7ac0c20b98ac6e092a68e392b779361'),
      ('public.zella_assistant_saved_answer(uuid,text)', 'a06d55f71cfccf769efbe37adcc1127f')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not sql/zella_dedicated_receptionist_calls.sql''s version; nothing was rolled back', f.sig;
    end if;
  end loop;
  -- every check first, then the restores
  for f in select * from (values
      ('public.zella_assistant_desired(uuid)', '85bf30f415748d011f2934dbcb5c3a49', '23980fb8a6b6d84399ef06cb1d43f940'),
      ('public.zella_assistant_for_call(text,text,text)', 'c53f11fc73208b85bde7d9bc35ae0b87', '957aceb4fca711201dcf5842f934770a')) v(sig, base, mine) loop
    d := md5(pg_get_functiondef(f.sig::regprocedure));
    if d = f.mine then
      select * into a from public.zella_function_archive z where z.migration = 'zella_dedicated_receptionist_calls' and z.signature = f.sig;
      if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived original; nothing was rolled back', f.sig; end if;
      if a.definition_md5 <> f.base or md5(a.definition) <> f.base then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the original; nothing was rolled back', f.sig;
      end if;
    elsif d <> f.base then
      raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_assistant_desired(uuid)', '23980fb8a6b6d84399ef06cb1d43f940'),
      ('public.zella_assistant_for_call(text,text,text)', '957aceb4fca711201dcf5842f934770a')) v(sig, mine) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) = f.mine then
      execute (select z.definition from public.zella_function_archive z where z.migration = 'zella_dedicated_receptionist_calls' and z.signature = f.sig);
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_dedicated_receptionist_calls';
  if exists (select 1 from pg_attribute where attrelid = 'public.assistant_deliveries'::regclass and attname = 'delivery_mode' and not attisdropped) then
    execute 'select exists (select 1 from public.assistant_deliveries where delivery_mode is not null or assistant_row is not null)' into v_used;
    if not v_used then
      alter table public.assistant_deliveries drop constraint if exists assistant_deliveries_delivery_mode_check;
      alter table public.assistant_deliveries drop column if exists delivery_mode;
      alter table public.assistant_deliveries drop column if exists assistant_row;
    end if;
  end if;
end $$;
drop function if exists public.zella_assistant_saved_answer(uuid, text);
drop function if exists public.zella_assistant_parts(uuid);
drop function if exists public.zella_assistant_raw(text);
commit;
