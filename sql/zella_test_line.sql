-- Zella Voice: Zella Voice's own setup test line (owner, 14 Dec 2026: +1 315 916 1886, imported in Vapi as "Zella Voice
-- test line"; the dashboard finds it there and learns the saved Telnyx key's id from it, so a bought number is added to
-- Vapi without anyone copying an id). The line places setup test calls only (a later file); it belongs to no business.
--   1. Settings setup_test_line (jsonb { e164, vapi_phone_number_id } or null) and vapi_telnyx_credential_id (text, ""):
--      ids, never secrets (SEC-1: keys stay in Supabase). Added empty, recorded in zella_migration_settings.
--   2. zella_test_line_record(actor, e164, vapi phone number id, credential id) (server only): the owner or the partner
--      (OWNER_REQUIRED); a +1 number (INVALID_NUMBER) that is no business's number (NUMBER_IN_USE, TEN-1); ids 1 to 100
--      characters (INVALID_ID); audited platform.test_line_recorded.
--   3. zella_test_line_get(actor) (server only): businesses.view; { e164, vapi_linked, credential_known } or null; the ids
--      themselves are never returned to a screen.
-- Every function is new: absent or exactly this file's, otherwise VERSION_MISMATCH. Safe to run twice. Read committed,
-- under the zella_schema_change lock. Needs the owner's approval (NN-4). Verify: tests/test_line/run.sh. Rollback:
-- sql/rollback/zella_test_line_rollback.sql (removes the functions and the settings this file added).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record;
begin
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regclass('public.zella_migration_settings') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_test_line_record(uuid,text,text,text)', 'e5341a72d7da67e3cf7570b749da38c9'),
      ('public.zella_test_line_get(uuid)', '6440d93b94c261a1015c843908ae73de')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null then
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
        raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
      end if;
    end if;
  end loop;
end $$;

with i as (
  insert into public.platform_settings (key, value) values ('setup_test_line', 'null'::jsonb), ('vapi_telnyx_credential_id', '""'::jsonb)
  on conflict (key) do nothing returning key
)
insert into public.zella_migration_settings (migration, key) select 'zella_test_line', key from i on conflict do nothing;

CREATE OR REPLACE FUNCTION public.zella_test_line_record(p_actor uuid, p_e164 text, p_vapi_phone_number_id text, p_credential_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_before jsonb; v_line jsonb;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'OWNER_REQUIRED'; end if;
  if p_e164 is null or p_e164 !~ '^\+1[2-9][0-9]{9}$' then raise exception 'INVALID_NUMBER'; end if;
  if length(coalesce(btrim(p_vapi_phone_number_id), '')) not between 1 and 100 or length(coalesce(btrim(p_credential_id), '')) not between 1 and 100 then
    raise exception 'INVALID_ID';
  end if;
  if exists (select 1 from public.business_phone_numbers where e164 = p_e164) then raise exception 'NUMBER_IN_USE'; end if;
  select value into v_before from public.platform_settings where key = 'setup_test_line' for update;
  v_line := jsonb_build_object('e164', p_e164, 'vapi_phone_number_id', btrim(p_vapi_phone_number_id));
  update public.platform_settings set value = v_line where key = 'setup_test_line';
  update public.platform_settings set value = to_jsonb(btrim(p_credential_id)) where key = 'vapi_telnyx_credential_id';
  perform public.zella_actor_audit(p_actor, 'platform.test_line_recorded', 'platform_setting', null, null,
    jsonb_build_object('e164', v_before ->> 'e164'), jsonb_build_object('e164', p_e164, 'vapi_linked', true));
  return jsonb_build_object('e164', p_e164, 'vapi_linked', true, 'credential_known', true);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_test_line_get(p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_line jsonb; v_cred text;
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  select value into v_line from public.platform_settings where key = 'setup_test_line';
  select value #>> '{}' into v_cred from public.platform_settings where key = 'vapi_telnyx_credential_id';
  if v_line is null or jsonb_typeof(v_line) <> 'object' then return null; end if;
  return jsonb_build_object('e164', v_line ->> 'e164', 'vapi_linked', coalesce(v_line ->> 'vapi_phone_number_id', '') <> '',
    'credential_known', coalesce(v_cred, '') <> '');
end $function$;

revoke all on function public.zella_test_line_record(uuid, text, text, text), public.zella_test_line_get(uuid) from public, anon, authenticated;
grant execute on function public.zella_test_line_record(uuid, text, text, text), public.zella_test_line_get(uuid) to service_role;

commit;
