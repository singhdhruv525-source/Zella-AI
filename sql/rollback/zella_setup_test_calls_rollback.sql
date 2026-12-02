-- Rollback of sql/zella_setup_test_calls.sql: removes the two functions and takes setup_test_calls_live off the switch
-- list. setup_test_calls and every row in it are kept, with the (id, business_id) index its key needs (a rollback never
-- deletes data; applying the file again uses them). Refuses (ROLLBACK_DRIFT) while the switch is on, while a request to
-- switch it on waits, or if a function differs from that file's version. Safe to run twice.
begin;

do $$
declare
  f record; v_busy boolean;
  mine constant jsonb := '{
    "public.zella_setup_test_call_request(uuid,uuid,uuid,text)": "02ebaeebfb65dd85094c466ff9007a34",
    "public.zella_setup_test_calls(uuid,uuid)": "7951d6da60d8e4514ebf67be3fd9b385"
  }';
begin
  if exists (select 1 from public.platform_settings where key = 'setup_test_calls_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_DRIFT: Setup test calls is on; the owner or the partner switches it off first';
  end if;
  if to_regclass('public.live_switch_requests') is not null then
    execute 'select exists (select 1 from public.live_switch_requests where switch_key = ''setup_test_calls_live'' and status = ''requested'' and expires_at >= now())' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a request to switch Setup test calls on is waiting; decide or cancel it first'; end if;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_setup_test_calls.sql', f.sig;
    end if;
  end loop;
end $$;

drop function if exists public.zella_setup_test_calls(uuid, uuid);
drop function if exists public.zella_setup_test_call_request(uuid, uuid, uuid, text);
delete from public.live_switch_catalog where key = 'setup_test_calls_live';
delete from public.platform_settings where key = 'setup_test_calls_live' and value = 'false'::jsonb;

commit;
