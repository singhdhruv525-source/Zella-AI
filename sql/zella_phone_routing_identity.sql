-- Zella Voice: a registered number's routing identifiers never change in place (TEN-11, NN-6; owner decision: a number
-- changes business only through an approved number move).
-- WHY (CodeRabbit Deep Scan, medium, PR #243): owner-provision-business number_assign rewrote a registered number's
-- E.164 number and its saved voice provider phone ID on edit, and nothing in the database stopped it. Calls are bound to
-- a business by those two identifiers (zella_business_for_number), so an admin with telephony.manage could re-point a
-- business's row at another number, or free one row's number and put it on another business's row, without the number
-- move's consent, owner approval and 24 hour hold (sql/zella_number_moves.sql), or clear a working voice link.
-- WHAT: a BEFORE UPDATE trigger on business_phone_numbers refuses (PHONE_ROUTING_ID_IMMUTABLE, check_violation) a
-- changed e164, and a changed or cleared vapi_phone_number_id once one is saved. It also refuses
-- (PHONE_NUMBER_MOVE_REQUIRED) a changed business_id written directly by the server key or a signed-in session
-- (current_user anon, authenticated or service_role; CodeAnt, PR #263): a number changes business only inside a
-- database function, the approved number move (sql/zella_number_moves.sql, security definer). Still allowed: the first
-- voice link, label and status edits, number moves (they change business_id only), new numbers, and releasing a paused
-- number (zella_admin_number_release deletes the row). To correct a wrong number: pause it, release it, assign the right one.
-- WHO CAN DO WHAT AFTER: nobody changes a saved routing identifier in place, server code included; the server key and
-- signed-in people can't move a number to another business except through the number move's functions.
-- No existing rows change. Apply before deploying the matching owner-provision-business (it answers the refusal with a
-- plain 409); the function already deployed still works for everything else.
-- VERSION GUARD (DB-3): the function and trigger must be absent or exactly this file's (md5 below); otherwise
-- VERSION_MISMATCH (function c65bb7d1ee170217a6c6a45e946dcc06, trigger 3538d8f46f5ea4b559fa3412d6cdbf7d). Safe to run
-- twice (DB-2). Run at read committed under the zella_schema_change lock.
-- VERIFY: tests/phone_routing_identity/run.sh on an isolated database; in production
--   select tgname from pg_trigger where tgname = 'zella_phone_routing_identity_guard';
-- ROLLBACK: sql/rollback/zella_phone_routing_identity_rollback.sql (drops the trigger and its function).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f regprocedure := to_regprocedure('public.zella_phone_routing_identity_guard()');
begin
  if to_regclass('public.business_phone_numbers') is null then
    raise exception 'VERSION_MISMATCH: business_phone_numbers is missing';
  end if;
  if f is not null and md5(pg_get_functiondef(f)) <> 'c65bb7d1ee170217a6c6a45e946dcc06' then
    raise exception 'VERSION_MISMATCH: zella_phone_routing_identity_guard() is not this file''s version';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_routing_identity_guard'
               and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> '3538d8f46f5ea4b559fa3412d6cdbf7d')) then
    raise exception 'VERSION_MISMATCH: the zella_phone_routing_identity_guard trigger is not this file''s version';
  end if;
end $$;

create or replace function public.zella_phone_routing_identity_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  -- a number moves business only through an approved number move, which changes business_id and keeps both identifiers
  if new.e164 is distinct from old.e164
     or (old.vapi_phone_number_id is not null and new.vapi_phone_number_id is distinct from old.vapi_phone_number_id) then
    raise exception 'PHONE_ROUTING_ID_IMMUTABLE' using errcode = 'check_violation',
      hint = 'Pause and release the number, then assign the right one.';
  end if;
  -- the business changes only inside a database function (the approved number move runs as its owner), never by a
  -- direct write with the server key or a signed-in session
  if new.business_id is distinct from old.business_id and current_user in ('anon', 'authenticated', 'service_role') then
    raise exception 'PHONE_NUMBER_MOVE_REQUIRED' using errcode = 'check_violation',
      hint = 'Move a number to another business with a number move.';
  end if;
  return new;
end $$;
revoke all on function public.zella_phone_routing_identity_guard() from public, anon, authenticated, service_role;

do $$ begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_routing_identity_guard') then
    create trigger zella_phone_routing_identity_guard before update of e164, vapi_phone_number_id, business_id on public.business_phone_numbers
      for each row execute function public.zella_phone_routing_identity_guard();
  end if;
end $$;
commit;
