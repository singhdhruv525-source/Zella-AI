-- Undoes sql/zella_reminder_retry_wait.sql exactly: zella_complete_reminder(uuid, boolean, text) goes back to
-- production's version (md5(pg_get_functiondef) d94c4eaa8b17c5d9320d98a8711efd98, sql/zella_workflows.sql) with its
-- grants, and zella_complete_reminder(uuid, boolean, text, integer) is dropped. No rows change. Every failed reminder
-- then waits 10 minutes again.
-- Roll the Email Sender and SMS Sender workflows back first (to the versions without p_retry_in_minutes): after this
-- file, a request
-- that sends it would find no function.
-- Both functions must be exactly the migration's versions, or already production's, otherwise ROLLBACK_DRIFT and
-- nothing changes. Runs at read committed under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s3 constant text := 'public.zella_complete_reminder(uuid,boolean,text)'; s4 constant text := 'public.zella_complete_reminder(uuid,boolean,text,integer)'; h text;
begin
  if to_regprocedure(s3) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s3; end if;
  h := md5(pg_get_functiondef(s3::regprocedure));
  if h = 'd94c4eaa8b17c5d9320d98a8711efd98' and to_regprocedure(s4) is null then return; end if;   -- not applied, or already rolled back
  if h not in ('6aeaa464d1351c74f6cf00435a55c37c', 'd94c4eaa8b17c5d9320d98a8711efd98') then
    raise exception 'ROLLBACK_DRIFT: % has changed since this migration (%)', s3, h;
  end if;
  if to_regprocedure(s4) is not null and md5(pg_get_functiondef(s4::regprocedure)) <> 'dda141c1d4bfb40999cd76f2c818f100' then
    raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s4;
  end if;
  execute $def$CREATE OR REPLACE FUNCTION public.zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  select * into r from public.appointment_reminders where id = p_reminder_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if r.status <> 'sending' then return r.status; end if;
  if p_ok then update public.appointment_reminders set status = 'sent', sent_at = now(), error = null where id = p_reminder_id; return 'sent'; end if;
  if r.attempts < 2 then
    update public.appointment_reminders set status = 'pending', due_at = now() + interval '10 minutes', error = left(p_error, 300) where id = p_reminder_id; return 'retry';
  end if;
  update public.appointment_reminders set status = 'failed', error = left(p_error, 300) where id = p_reminder_id;
  perform public.zella_notify(r.business_id, 'reminder_failed', 'A customer message was not delivered', 'A ' || r.kind || ' could not be sent. Contact them another way.', 'warning', 'calendar', r.appointment_id);
  return 'failed';
end $function$
$def$;
  if md5(pg_get_functiondef(s3::regprocedure)) <> 'd94c4eaa8b17c5d9320d98a8711efd98' then
    raise exception 'ROLLBACK_DRIFT: % was not restored exactly', s3;
  end if;
  drop function if exists public.zella_complete_reminder(uuid, boolean, text, integer);
  revoke all on function public.zella_complete_reminder(uuid, boolean, text) from public, anon, authenticated;
  grant execute on function public.zella_complete_reminder(uuid, boolean, text) to service_role;
end $$;
commit;
