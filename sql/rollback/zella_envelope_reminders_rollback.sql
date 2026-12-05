-- Rollback of sql/zella_envelope_reminders.sql. Exact: puts back the two old completions as they were (baseline
-- version), gives the old claim back to the service role, and drops only what that file added. Refuses
-- (ROLLBACK_DRIFT) if any function differs from that file's version, and (ROWS_CLAIMED) while any reminder is in
-- 'sending' with a claim token hash, so a rollback can never strand a live claim. Switch the SMS Sender and Email
-- Sender off first and import their previous versions after it (docs/admin/DEPLOY_ORDER.md). Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_complete_reminder(uuid,boolean,text)', 'aa9c84b9bac91b2aad5b67e666c5e9cb', 'd94c4eaa8b17c5d9320d98a8711efd98'),
      ('public.zella_skip_reminder(uuid,text)', '13e6c52c2a8e62e2061db7e32a0faa7e', '1145a569071c989b66c511dbd0593016'),
      ('public.zella_claim_reminders_enveloped(integer,text)', '2261fb574636ffe3333481f16bde07e9', null),
      ('public.zella_complete_reminder(uuid,uuid,text,boolean,text)', '2e2ebb809de474f6d3a08eb94311081d', null),
      ('public.zella_skip_reminder(uuid,uuid,text,text)', 'ef93d2c74c612839bb307a73be9225bc', null)) v(sig, mine, was) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) not in (f.mine, coalesce(f.was, '')) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_envelope_reminders.sql made', f.sig;
    end if;
  end loop;
end $$;
do $$
declare v boolean := false;
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'appointment_reminders' and column_name = 'claim_token_hash') then
    execute 'select exists (select 1 from public.appointment_reminders where status = ''sending'' and claim_token_hash is not null)' into v;
  end if;
  if v then raise exception 'ROWS_CLAIMED: a reminder is being sent with a work envelope; switch the senders off and let it finish first'; end if;
end $$;

drop function if exists public.zella_claim_reminders_enveloped(integer,text);
drop function if exists public.zella_complete_reminder(uuid,uuid,text,boolean,text);
drop function if exists public.zella_skip_reminder(uuid,uuid,text,text);

CREATE OR REPLACE FUNCTION public.zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text DEFAULT NULL::text)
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
;
CREATE OR REPLACE FUNCTION public.zella_skip_reminder(p_reminder_id uuid, p_reason text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update public.appointment_reminders set status = 'skipped', error = left(coalesce(p_reason, 'skipped'), 300)
   where id = p_reminder_id and status = 'sending';
  if not found then return 'not_sending'; end if;
  return 'skipped';
end $function$
;

grant execute on function public.zella_claim_reminders(integer,text) to service_role;

alter table public.appointment_reminders drop constraint if exists appointment_reminders_claim_token_hash_check;
alter table public.appointment_reminders drop column if exists claim_expires_at;
alter table public.appointment_reminders drop column if exists claimed_at;
alter table public.appointment_reminders drop column if exists claim_token_hash;

commit;
