-- Zella Voice: the platform's sender number and sender address change only by a Zella Voice owner, with a reason, and
-- the change is recorded with the value before and after (owner, 20 Dec 2026: "Reason, recorded"; the Messaging page in
-- the UI Kit moves these two settings to the Providers page; rules NN-3, NN-6, ARC-2, DB-12, DB-13, SEC-18).
-- Before: owner-provision-business (platform_setting_save) wrote platform_settings.sms_from_number and
-- email_from_address directly for an owner, with no reason and no rule in the database: any writer with the service role
-- could change where every business's texts and emails come from.
-- Now:
--   zella_admin_sender_setting_save(p_actor, p_key, p_value, p_reason) -> { key, value, previous, changed }
--     a Zella Voice owner only (zella_platform_is_approver: the owner or the partner, D-80; OWNER_REQUIRED otherwise);
--     p_key sms_from_number or email_from_address only (INVALID_SETTING); a reason of 10 to 500 characters
--     (REASON_REQUIRED); a number in E.164 (+15551234567, INVALID_SENDER_NUMBER) or an email address (lowercased, up to
--     254 characters, INVALID_SENDER_ADDRESS); an empty value clears it. The setting row is locked; one audit row
--     (platform.sender_setting_set) with the value before and after and the reason, in the same transaction. The same
--     value as stored changes nothing and writes no audit row.
--   zella_sender_setting_guard, a trigger on platform_settings: any other insert, update or delete of those two keys
--     (the key before or after, so a rename away from or into one counts) is refused (SENDER_CHANGE_NEEDS_REASON). Every other setting saves exactly as before.
-- Grants: zella_admin_sender_setting_save for service_role only (the edge function calls it with the signed in admin as
-- p_actor, after its sign in and two step checks); the trigger function for nobody.
-- Version guard: both functions absent or exactly this file's (VERSION_MISMATCH otherwise); needs
-- zella_platform_is_approver and zella_actor_audit. Safe to run twice. Replaces no function and changes no data.
-- Verify: select md5(pg_get_functiondef('public.zella_admin_sender_setting_save(uuid,text,text,text)'::regprocedure));
--   -> ad6c7efdb3cf7cba784fac5a6d8be754
-- Tests: tests/sender_setting_rules/run.sh. Rollback: sql/rollback/zella_sender_setting_rules_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_platform_approvers.sql first)';
  end if;
  if to_regprocedure('public.zella_sender_setting_guard()') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sender_setting_guard()'))) <> '882e936f8f07b08ec587c58f74343428' then
    raise exception 'VERSION_MISMATCH: zella_sender_setting_guard exists and is not this file''s';
  end if;
  if to_regprocedure('public.zella_admin_sender_setting_save(uuid,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_admin_sender_setting_save(uuid,text,text,text)'))) <> 'ad6c7efdb3cf7cba784fac5a6d8be754' then
    raise exception 'VERSION_MISMATCH: zella_admin_sender_setting_save exists and is not this file''s';
  end if;
end $$;

create or replace function public.zella_sender_setting_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  -- both keys: a rename away from a sender key, or into one, is a change of that setting too
  if ((tg_op <> 'INSERT' and old.key in ('sms_from_number', 'email_from_address'))
      or (tg_op <> 'DELETE' and new.key in ('sms_from_number', 'email_from_address')))
     and coalesce(current_setting('zella.sender_setting', true), '') <> 'on' then
    raise exception 'SENDER_CHANGE_NEEDS_REASON: only a Zella Voice owner changes the sender number or address, with a reason (zella_admin_sender_setting_save)';
  end if;
  return coalesce(new, old);
end $$;

create or replace function public.zella_admin_sender_setting_save(p_actor uuid, p_key text, p_value text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_value text := btrim(coalesce(p_value, '')); v_reason text := btrim(coalesce(p_reason, '')); v_before jsonb;
begin
  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;
  if p_key is null or p_key not in ('sms_from_number', 'email_from_address') then raise exception 'INVALID_SETTING'; end if;
  if char_length(v_reason) < 10 or char_length(v_reason) > 500 then raise exception 'REASON_REQUIRED'; end if;
  if p_key = 'sms_from_number' then
    v_value := regexp_replace(v_value, '[\s()-]', '', 'g');
    if v_value <> '' and v_value !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'INVALID_SENDER_NUMBER'; end if;
  else
    v_value := lower(v_value);
    if v_value <> '' and (char_length(v_value) > 254 or v_value !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then raise exception 'INVALID_SENDER_ADDRESS'; end if;
  end if;
  select s.value into v_before from public.platform_settings s where s.key = p_key for update;
  if v_before is not distinct from to_jsonb(v_value) then
    return jsonb_build_object('key', p_key, 'value', v_value, 'changed', false);
  end if;
  perform set_config('zella.sender_setting', 'on', true);
  insert into public.platform_settings (key, value, updated_at) values (p_key, to_jsonb(v_value), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  perform set_config('zella.sender_setting', '', true);
  perform public.zella_actor_audit(p_actor, 'platform.sender_setting_set', 'platform_setting', null, null,
    jsonb_build_object('key', p_key, 'value', v_before), jsonb_build_object('key', p_key, 'value', v_value, 'reason', v_reason));
  return jsonb_build_object('key', p_key, 'value', v_value, 'previous', v_before, 'changed', true);
end $$;

revoke all on function public.zella_sender_setting_guard() from public, anon, authenticated;
revoke all on function public.zella_admin_sender_setting_save(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.zella_admin_sender_setting_save(uuid, text, text, text) to service_role;

drop trigger if exists zella_sender_setting_guard on public.platform_settings;
create trigger zella_sender_setting_guard before insert or update or delete on public.platform_settings
  for each row execute function public.zella_sender_setting_guard();

do $$ begin
  if md5(pg_get_functiondef('public.zella_sender_setting_guard()'::regprocedure)) <> '882e936f8f07b08ec587c58f74343428'
     or md5(pg_get_functiondef('public.zella_admin_sender_setting_save(uuid,text,text,text)'::regprocedure)) <> 'ad6c7efdb3cf7cba784fac5a6d8be754'
     or not exists (select 1 from pg_trigger where tgname = 'zella_sender_setting_guard' and tgrelid = 'public.platform_settings'::regclass and tgenabled = 'O') then
    raise exception 'VERSION_MISMATCH: the sender rules are not this file''s after applying it';
  end if;
end $$;
commit;
