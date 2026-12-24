-- Zella Voice: a location's own fallback number is never a Zella Voice number (owner decision D-273, 9 Dec 2026, "Same
-- number cant use"; NN-6, ARC-7, P1).
-- WHY: sql/zella_fallback_number_required.sql enforces D-273 on every receptionist, but a location can keep its own transfer
--   settings (location_settings, key 'transfers'), and the check of them (zella_location_setting_check) only asks for a US
--   number. A call sent to such a fallback would come straight back to Zella Voice.
-- WHAT (two triggers, checked on write only):
--   zella_location_fallback_guard on location_settings: a fallback number saved or changed in a location's transfers is
--     refused (FALLBACK_LOOPS) when it is a Zella Voice number of any business, in any state, a paused number too: the same
--     direct read of business_phone_numbers as the receptionist's guard. In setup too. One saved before this file and left
--     unchanged never blocks another edit (a new transfer number).
--   zella_location_fallback_number_guard on business_phone_numbers: a number that is the fallback of a live business's location
--     (not closed) can't be added, re-numbered to or switched on as a Zella Voice number (FALLBACK_NUMBER_REQUIRED), as for
--     the receptionist's.
--   Both take the number's lock ('zella_fallback_number:' and the number, shared with the receptionist's guard) before they
--   read, so a save and a registration of the same number at the same moment can't both pass.
-- NO ROW IS CHANGED: docs/admin/deploy-steps/202612230135-location-fallback-number.md has the read only query that lists
--   locations already holding one.
-- NEEDS: sql/zella_fallback_number_required.sql (its zella_fallback_number at that file's version), else VERSION_MISMATCH.
-- VERSION GUARD (DB-3): both functions and triggers absent or exactly this file's, else VERSION_MISMATCH, nothing changes.
-- LOCKS: read committed only (ISOLATION_REQUIRED), the zella_schema_change lock, at most 2 seconds for each table (AI-12).
-- Safe to run twice (DB-2). WHO CAN DO WHAT AFTER: no grant changes; nobody can call the trigger functions.
-- VERIFY: tests/location_fallback_number/run.sh. ROLLBACK: sql/rollback/zella_location_fallback_number_rollback.sql, before
--   sql/zella_fallback_number_required.sql's.
-- Needs the owner's approval before it is applied to production (NN-4).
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
  if to_regprocedure('public.zella_fallback_number(uuid,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_fallback_number(uuid,text)'))) <> '2a6a5a660dde0e3347a6be53efd3ce16' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_fallback_number_required.sql first';
  end if;
  if to_regclass('public.location_settings') is null then raise exception 'VERSION_MISMATCH: location_settings is missing (sql/zella_locations.sql)'; end if;
  for f in select * from (values
      ('public.zella_location_fallback_guard()', 'daacd65e2d5f90fde63131ddec5eb458', 'public.location_settings', 'zella_location_fallback_guard', '6a13bc9301e7c051424faccc0ac45374'),
      ('public.zella_location_fallback_number_guard()', '8721bbefdfc71d638217967df686cf67', 'public.business_phone_numbers', 'zella_location_fallback_number_guard', '54a8cf91a0af628d0b4ecdd3a8417f38')) v(sig, want, tbl, trg, tdef) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
    if exists (select 1 from pg_trigger g where g.tgrelid = f.tbl::regclass and g.tgname = f.trg
                 and (md5(pg_get_triggerdef(g.oid)) <> f.tdef or g.tgenabled <> 'O')) then
      raise exception 'VERSION_MISMATCH: the % trigger exists and is not this file''s', f.trg;
    end if;
  end loop;
end $$;

create or replace function public.zella_location_fallback_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_new text; v_old text;
begin
  if new.setting_key <> 'transfers' then return new; end if;
  v_new := public.zella_strict_e164(new.value ->> 'fallback_number');
  if v_new is null then return new; end if;
  -- unchanged for this location: one saved before this file never blocks another edit. Read from the saved row for an
  -- insert too: the app saves with insert ... on conflict do update, which fires this as an insert first
  if tg_op = 'UPDATE' and old.setting_key = 'transfers' and old.location_id = new.location_id then
    v_old := public.zella_strict_e164(old.value ->> 'fallback_number');
  elsif tg_op = 'INSERT' then
    select public.zella_strict_e164(s.value ->> 'fallback_number') into v_old from public.location_settings s
     where s.location_id = new.location_id and s.setting_key = 'transfers';
  end if;
  if v_old = v_new then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0));
  if exists (select 1 from public.business_phone_numbers n where n.e164 = v_new or public.zella_strict_e164(n.e164) = v_new) then
    raise exception 'FALLBACK_LOOPS' using detail = 'That number is a Zella Voice number, so calls sent there would come straight back. Use a phone a person answers.';
  end if;
  return new;
end $$;
revoke all on function public.zella_location_fallback_guard() from public, anon, authenticated, service_role;

create or replace function public.zella_location_fallback_number_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_new text := public.zella_strict_e164(new.e164);
begin
  if v_new is null or not (tg_op = 'INSERT' or new.e164 is distinct from old.e164
                           or (new.status = 'active' and old.status is distinct from 'active')) then
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0));
  if exists (select 1 from public.location_settings s
               join public.locations l on l.id = s.location_id and l.business_id = s.business_id
               join public.businesses b on b.id = s.business_id
              where s.setting_key = 'transfers' and l.status <> 'closed' and b.onboarding_status = 'active'
                and public.zella_strict_e164(s.value ->> 'fallback_number') = v_new) then
    raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'This number is the fallback number of a live business''s location.';
  end if;
  return new;
end $$;
revoke all on function public.zella_location_fallback_number_guard() from public, anon, authenticated, service_role;

set local lock_timeout = '2s';
create or replace trigger zella_location_fallback_guard before insert or update on public.location_settings
  for each row execute function public.zella_location_fallback_guard();
create or replace trigger zella_location_fallback_number_guard before insert or update of e164, status on public.business_phone_numbers
  for each row execute function public.zella_location_fallback_number_guard();
commit;
