-- Zella Voice: the team's details follow one set of rules, in the database (Create Business, the team step, D-308;
-- owner, 15 Dec 2026: "yes build the team step"; ARC-2, NN-6: the rules were in the edge function only).
--   zella_staff_member_problem (new): the one rule for a person's details, as a stable code (DB-12):
--     STAFF_NAME_REQUIRED (an empty name), STAFF_NAME_TOO_LONG (over 120 characters), STAFF_ROLE_TOO_LONG (a role over
--     80 characters), STAFF_PHONE_NOT_US (a phone that isn't +1 and ten digits of a US number by the one US rule,
--     zella_us_destination_problem: not Canada or the Caribbean, not premium, not N11; BIZ-8), STAFF_EMAIL_INVALID (an
--     email zella_valid_email refuses). Empty role, phone and email are fine.
--   zella_staff_member_rules (new trigger on staff_members, before insert or a change of name, title, phone or email):
--     every writer follows the rule (Create Business, and a business's own team in the CRM, which writes the table
--     through its row policies); a field is checked when it is written new or changed, so a value saved before the rule
--     stays while it isn't changed (production, read only, 15 Dec 2026: 1 staff row, and it passes every rule).
--   zella_setup_save_team (replaced): a refusal from the rule names the entry's place in the list it was given (from 0,
--     in the error's detail) so the screen can mark that person; the whole save rolls back, nothing is saved.
--     It switches off only members the screen knew about (p_input.known, the ids of the active members it loaded):
--     a member left off the list is switched off only when it is in known, so one added in the CRM after the screen
--     loaded stays on (CodeAnt on #840, 4934469599; before, every active member not on the list was switched off).
--     Absent or empty known switches nobody off; a known that isn't a list of at most 1000 UUIDs is INVALID_INPUT
--     (the setup read loads at most 1000 active members; a business can have more than the team list's 50, added in
--     the CRM, and every one the screen loaded must be in known, or one removed past the 50th would stay on).
-- Who can do what after it: unchanged. The save stays server only (an admin with businesses.manage); the rule function
-- is callable by the server only; the trigger function reads only the row being written and writes nothing.
-- The replaced save must be exactly the version this file was written against, or already this file's; otherwise
-- VERSION_MISMATCH. It is archived first (zella_function_archive). Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4), together with the owner-provision-business deploy that
-- puts the refusals in words. No data is changed. Verify: tests/team_save_rules/run.sh.
-- Rollback: sql/rollback/zella_team_save_rules_rollback.sql (exact; ROLLBACK_DRIFT if anything changed after this file).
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
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regclass('public.staff_members') is null then raise exception 'VERSION_MISMATCH: staff_members is missing'; end if;
  if to_regprocedure('public.zella_us_destination_problem(text)') is null then raise exception 'VERSION_MISMATCH: zella_us_destination_problem is missing'; end if;
  if to_regprocedure('public.zella_valid_email(text)') is null then raise exception 'VERSION_MISMATCH: zella_valid_email is missing'; end if;
  if to_regprocedure('public.zella_setup_save_team(uuid, uuid, jsonb, jsonb)') is null
     or md5(pg_get_functiondef('public.zella_setup_save_team(uuid, uuid, jsonb, jsonb)'::regprocedure)) not in ('a35631a984a4d95995a3470b5c9efa78', '91d190239facda7a514730d38f41f12e') then
    raise exception 'VERSION_MISMATCH: zella_setup_save_team is missing or not the version this file was written against';
  end if;
  -- the rule's own two functions are new: either absent, or already this file's
  if to_regprocedure('public.zella_staff_member_problem(text, text, text, text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_staff_member_problem(text, text, text, text)'))) <> '12bf3630888be1db5722447a58f5422a' then
    raise exception 'VERSION_MISMATCH: zella_staff_member_problem exists and is not this file''s';
  end if;
  if to_regprocedure('public.zella_staff_member_rules()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_staff_member_rules()'))) <> 'a6a2d32c565096403a3d24a41cb9a43d' then
    raise exception 'VERSION_MISMATCH: zella_staff_member_rules exists and is not this file''s';
  end if;
end $$;

-- archive the replaced save (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_team_save_rules', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_setup_save_team(uuid, uuid, jsonb, jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = 'a35631a984a4d95995a3470b5c9efa78'
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_staff_member_problem(p_name text, p_title text, p_phone text, p_email text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case
    when nullif(btrim(coalesce(p_name, ''), E' \t\n\r\f\x0b'), '') is null then 'STAFF_NAME_REQUIRED'
    when length(btrim(p_name, E' \t\n\r\f\x0b')) > 120 then 'STAFF_NAME_TOO_LONG'
    when length(coalesce(p_title, '')) > 80 then 'STAFF_ROLE_TOO_LONG'
    when coalesce(p_phone, '') <> '' and (p_phone !~ '^\+1[0-9]{10}$' or public.zella_us_destination_problem(p_phone) is not null) then 'STAFF_PHONE_NOT_US'
    when coalesce(p_email, '') <> '' and not public.zella_valid_email(p_email) then 'STAFF_EMAIL_INVALID'
  end
$function$;
revoke all on function public.zella_staff_member_problem(text, text, text, text) from public, anon, authenticated;
grant execute on function public.zella_staff_member_problem(text, text, text, text) to service_role;

-- security definer so a member's CRM write (row policies) can run the rule; it reads only the row being written
CREATE OR REPLACE FUNCTION public.zella_staff_member_rules()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_problem text;
begin
  -- a field is checked when it is new or changed; a value saved before the rule stays while it isn't changed
  v_problem := public.zella_staff_member_problem(
    case when tg_op = 'INSERT' or new.name is distinct from old.name then new.name else 'kept' end,
    case when tg_op = 'INSERT' or new.title is distinct from old.title then new.title end,
    case when tg_op = 'INSERT' or new.phone is distinct from old.phone then new.phone end,
    case when tg_op = 'INSERT' or new.email is distinct from old.email then new.email end);
  if v_problem is not null then raise exception '%', v_problem; end if;
  return new;
end $function$;
revoke all on function public.zella_staff_member_rules() from public, anon, authenticated;

drop trigger if exists zella_staff_member_rules_trg on public.staff_members;
create trigger zella_staff_member_rules_trg before insert or update of name, title, phone, email on public.staff_members
  for each row execute function public.zella_staff_member_rules();

CREATE OR REPLACE FUNCTION public.zella_setup_save_team(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; m jsonb; n int := 0; v_id uuid;
  v_kept uuid[] := '{}'; v_reserved uuid[] := '{}'; v_named uuid[] := '{}'; v_added int := 0; v_removed int; v_working jsonb := '{}'; v_has_hours boolean;
  d int; v_day text; h record; v_colors jsonb := coalesce(p_input -> 'colors', '[]'::jsonb); v_key text; v_keys jsonb; v_new_keys jsonb := '{}'; v_try uuid;
  v_at int := -1;   -- the entry's place in p_input.team (from 0), named in a refusal so the screen can mark that person
  v_known uuid[] := '{}';   -- p_input.known: the active members the screen loaded, the only ones this save may switch off
begin
  if jsonb_typeof(p_input -> 'team') is distinct from 'array' or jsonb_array_length(p_input -> 'team') > 50
     or jsonb_typeof(p_input -> 'days') is distinct from 'array' or jsonb_array_length(p_input -> 'days') <> 7
     or jsonb_typeof(v_colors) <> 'array' or jsonb_array_length(v_colors) = 0 then
    raise exception 'INVALID_INPUT';
  end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_has_hours := exists (select 1 from public.business_hours where business_id = p_business_id);
  for d in 0..6 loop
    v_day := p_input -> 'days' ->> d;
    select min(opens) as start, max(closes) as finish into h from public.business_hours where business_id = p_business_id and weekday = d;
    v_working := v_working || jsonb_build_object(v_day, case when h.start is null then jsonb_build_object('on', false)
                   else jsonb_build_object('on', true, 'start', to_char(h.start, 'HH24:MI'), 'end', to_char(h.finish, 'HH24:MI')) end);
  end loop;
  -- each entry's id is read once, as a UUID (any letter case): an id named twice is refused; every id that names one of
  -- this business's active members is that entry's own, so no other entry takes that row (4794912719, 4794912724)
  for m in select x from jsonb_array_elements(p_input -> 'team') x loop
    continue when nullif(btrim(coalesce(m ->> 'name', ''), E' \t\n\r\f\x0b'), '') is null;
    v_try := null;
    begin v_try := nullif(m ->> 'id', '')::uuid; exception when others then v_try := null; end;
    if v_try is not null then
      if v_try = any (v_named) then raise exception 'INVALID_INPUT' using detail = 'a team member is named twice'; end if;
      v_named := v_named || v_try;
    end if;
    if nullif(m ->> 'key', '') is not null then
      begin perform (m ->> 'key')::uuid; exception when others then raise exception 'INVALID_INPUT' using detail = 'a team key is not a UUID'; end;
    end if;
  end loop;
  -- "known" is the ids of the active members the screen loaded: only those left off the list are switched off, so a
  -- member added in the CRM after the screen loaded stays on (CodeAnt on #840, 4934469599); absent or empty switches
  -- nobody off
  if p_input ? 'known' and (jsonb_typeof(p_input -> 'known') is distinct from 'array' or jsonb_array_length(p_input -> 'known') > 1000) then
    raise exception 'INVALID_INPUT' using detail = 'the known members are not a list of at most 1000';
  end if;
  for m in select x from jsonb_array_elements(coalesce(p_input -> 'known', '[]'::jsonb)) x loop
    v_try := null;
    if jsonb_typeof(m) = 'string' then
      begin v_try := (m #>> '{}')::uuid; exception when others then v_try := null; end;
    end if;
    if v_try is null then raise exception 'INVALID_INPUT' using detail = 'a known member is not a UUID'; end if;
    v_known := v_known || v_try;
  end loop;
  select coalesce(array_agg(s.id), '{}') into v_reserved from public.staff_members s
   where s.business_id = p_business_id and s.is_active and s.id = any (v_named);
  -- a new member is known again only by the client key it was first saved with (setup_data.team_keys), never by its name
  -- and email: a retry whose first answer was lost finds its row; a different person with the same name is a new member
  v_keys := case when jsonb_typeof(b.setup_data -> 'team_keys') = 'object' then b.setup_data -> 'team_keys' else '{}'::jsonb end;
  for m in select x from jsonb_array_elements(p_input -> 'team') x loop
    v_at := v_at + 1;
    continue when nullif(btrim(coalesce(m ->> 'name', ''), E' \t\n\r\f\x0b'), '') is null;
    v_id := null;
    begin v_id := nullif(m ->> 'id', '')::uuid; exception when others then v_id := null; end;
    v_key := lower(nullif(m ->> 'key', ''));
    if v_id is null or not exists (select 1 from public.staff_members where id = v_id and business_id = p_business_id and is_active) then
      v_id := null;
      if v_key is not null and v_keys ? v_key then
        begin v_try := (v_keys ->> v_key)::uuid; exception when others then v_try := null; end;
        select id into v_id from public.staff_members
         where id = v_try and business_id = p_business_id and is_active and id <> all (v_kept) and id <> all (v_reserved);
      end if;
    end if;
    -- the person's details follow the staff rules (zella_staff_member_rules on the table, D-308); a refusal names this
    -- entry's place in the detail and rolls the whole save back
    begin
      if v_id is not null then
        update public.staff_members set name = m ->> 'name', title = nullif(m ->> 'title', ''), phone = nullif(m ->> 'phone', ''),
               email = nullif(m ->> 'email', ''), sort_order = n, updated_at = now()
         where id = v_id and business_id = p_business_id;
        v_kept := v_kept || v_id;
      else
        insert into public.staff_members (business_id, name, title, phone, email, sort_order, is_active, color, working_hours, updated_at)
        values (p_business_id, m ->> 'name', nullif(m ->> 'title', ''), nullif(m ->> 'phone', ''), nullif(m ->> 'email', ''), n, true,
                v_colors ->> (n % jsonb_array_length(v_colors)), case when v_has_hours then v_working else '{}'::jsonb end, now())
        returning id into v_id;
        v_kept := v_kept || v_id;
        v_added := v_added + 1;
      end if;
    exception when raise_exception then
      if sqlerrm like 'STAFF\_%' then raise exception '%', sqlerrm using detail = v_at::text; end if;
      raise;
    end;
    if v_key is not null then v_new_keys := v_new_keys || jsonb_build_object(v_key, v_id); end if;
    n := n + 1;
  end loop;
  -- the keys of the members still on the team (an earlier key of a member named by id this time stays), for a retry;
  -- a removed member's key goes, so the map stays the size of the team
  v_new_keys := coalesce((select jsonb_object_agg(k.key, k.value) from jsonb_each_text(v_keys) k
                           where k.value ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' and k.value::uuid = any (v_kept)), '{}'::jsonb) || v_new_keys;
  update public.businesses set setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('team_keys', v_new_keys), updated_at = now()
   where id = p_business_id;
  update public.staff_members set is_active = false, updated_at = now()
   where business_id = p_business_id and is_active and id = any (v_known) and id <> all (v_kept);
  get diagnostics v_removed = row_count;
  perform public.zella_setup_save_done(p_business_id, 'team', b.onboarding_status, null, v_actor, 'business.team_updated',
    jsonb_build_object('entity_type', 'staff_member',
      'new_data', jsonb_build_object('team', n, 'added', v_added, 'removed', v_removed)), p_context);
  return jsonb_build_object('businessId', p_business_id, 'team', n, 'added', v_added, 'removed', v_removed);
end $function$;

-- each function is now exactly this file's (the save's grants are unchanged: CREATE OR REPLACE keeps them)
do $$ begin
  if md5(pg_get_functiondef('public.zella_setup_save_team(uuid, uuid, jsonb, jsonb)'::regprocedure)) <> '91d190239facda7a514730d38f41f12e'
     or md5(pg_get_functiondef('public.zella_staff_member_problem(text, text, text, text)'::regprocedure)) <> '12bf3630888be1db5722447a58f5422a'
     or md5(pg_get_functiondef('public.zella_staff_member_rules()'::regprocedure)) <> 'a6a2d32c565096403a3d24a41cb9a43d'
     or not exists (select 1 from pg_trigger where tgname = 'zella_staff_member_rules_trg' and tgrelid = 'public.staff_members'::regclass and tgenabled = 'O') then
    raise exception 'VERSION_MISMATCH: the team rules are not this file''s after applying it';
  end if;
end $$;
commit;
