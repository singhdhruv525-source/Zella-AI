-- Restore the previous membership check exactly. This reopens viewer scheduling.
-- Safe to run twice. Existing callbacks and notifications are kept.

do $$
declare
  target regprocedure := to_regprocedure('public.zella_call_schedule_callback(uuid,timestamptz,text,text)');
  body_hash text;
begin
  select md5(prosrc) into body_hash from pg_proc where oid = target;
  if body_hash = '3f9b624937ba13e0b62b6a7f974e4c58' then return; end if;
  if body_hash is distinct from '816ec745531d76eec23f3444a69fbc29' then
    raise exception 'VERSION_MISMATCH: zella_call_schedule_callback has an unexpected body';
  end if;

  execute replace(pg_get_functiondef(target),
    'auth.uid() is null or not public.zella_can_edit(c.business_id)',
    'not public.zella_is_member(c.business_id)');
  if (select md5(prosrc) from pg_proc where oid = target) is distinct from '3f9b624937ba13e0b62b6a7f974e4c58' then
    raise exception 'VERSION_MISMATCH: zella_call_schedule_callback changed unexpectedly';
  end if;
end $$;
