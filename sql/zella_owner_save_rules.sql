-- Zella Voice: Create Business step 2 checks the owner's email and phone in the database (D-299; ARC-2/NN-6: the
-- checks were in the screen and the edge function only; BIZ-8 United States only at launch).
--   zella_setup_save_owner (replaced): before anything is written,
--     - the owner's email must be an email address (OWNER_EMAIL_INVALID): the invitation goes there;
--     - the owner's phone must be empty or a US number, +1 and ten digits (OWNER_PHONE_NOT_US). A phone saved before
--       this rule is kept while it isn't changed, so opening and saving an older business never breaks.
--     The phone is saved trimmed. A refusal saves nothing: no invitation, no phone. Everything else is unchanged.
-- Who can do what after it: unchanged (the save is still server only, for an admin with businesses.manage).
-- The replaced function must be exactly the version this file was written against, or already this file's; otherwise
-- VERSION_MISMATCH. It is archived first (zella_function_archive). Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4), together with the owner-provision-business deploy that
-- puts the new refusals in words. No data is changed. Verify: tests/owner_save_rules/run.sh.
-- Rollback: sql/rollback/zella_owner_save_rules_rollback.sql (exact; ROLLBACK_DRIFT if the save changed after this file).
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
  if to_regprocedure('public.zella_us_destination_problem(text)') is null then raise exception 'VERSION_MISMATCH: zella_us_destination_problem is missing'; end if;
  if to_regprocedure('public.zella_setup_save_owner(uuid, uuid, jsonb, jsonb)') is null
     or md5(pg_get_functiondef('public.zella_setup_save_owner(uuid, uuid, jsonb, jsonb)'::regprocedure)) not in ('ef9ba5645acc3187c2e822596075fca3', 'bae7c21e1931b1cef97c80b2ce557b77') then
    raise exception 'VERSION_MISMATCH: zella_setup_save_owner is missing or not the version this file was written against';
  end if;
end $$;

-- archive the replaced save (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_owner_save_rules', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_setup_save_owner(uuid, uuid, jsonb, jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = 'ef9ba5645acc3187c2e822596075fca3'
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_setup_save_owner(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_inv record;
  v_name text := nullif(btrim(coalesce(p_input ->> 'name', '')), ''); v_email text := lower(nullif(btrim(coalesce(p_input ->> 'email', '')), ''));
  v_phone text := btrim(coalesce(p_input ->> 'phone', ''));
begin
  if v_name is null or v_email is null then raise exception 'INVALID_INPUT'; end if;
  -- the owner's email must be an email address: the invitation goes there and they sign in with it (D-299)
  -- every dot separated part, before and after the @, has something in it: no leading, trailing or double dot
  -- (CodeAnt on #833, as the screen's checkEmail); the part before the @ uses only the characters the screen allows, and
  -- each domain part is letters, digits and inner hyphens, ending in two or more characters that aren't all digits
  -- (CodeAnt on #835)
  if v_email !~ '^[a-z0-9!#$%&''*+/=?^_`{|}~-]+(\.[a-z0-9!#$%&''*+/=?^_`{|}~-]+)*@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]*[a-z0-9])?$'
     or v_email ~ '\.([0-9]+|.)$' or length(v_email) > 254 or length(split_part(v_email, '@', 1)) > 64
     or exists (select 1 from regexp_split_to_table(split_part(v_email, '@', 2), '\.') l where length(l) > 63)
  then raise exception 'OWNER_EMAIL_INVALID'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  -- the owner's phone is a US number or none (BIZ-8, D-299); a phone saved before the rule is kept while it isn't changed
  -- stored as +1 and ten digits, and a US number by the one rule every US check uses (zella_us_destination_problem:
  -- not Canada or the Caribbean, not premium, not N11; ARC-7)
  if v_phone <> '' and v_phone is distinct from coalesce(b.setup_data #>> '{owner,phone}', '')
     and (v_phone !~ '^\+1[0-9]{10}$' or public.zella_us_destination_problem(v_phone) is not null) then
    raise exception 'OWNER_PHONE_NOT_US';
  end if;
  -- a revoked invitation is left as it is: the save then makes a new pending one
  select id, email, status into v_inv from public.business_invitations
   where business_id = p_business_id and role = 'owner' and status <> 'revoked' order by created_at desc limit 1 for update;
  if found and v_inv.status in ('sent', 'accepted') and v_inv.email is distinct from v_email then raise exception 'INVITE_EMAIL_LOCKED'; end if;
  -- one owner email at a time across businesses: a second save for the same email waits here, then sees the first
  perform pg_advisory_xact_lock(hashtextextended('zella_owner_invite:' || v_email, 0));
  if exists (select 1 from public.business_invitations i where i.email = v_email and i.role = 'owner' and i.business_id <> p_business_id
               and i.status in ('pending', 'sent')) then
    raise exception 'INVITE_ELSEWHERE';
  end if;
  if v_inv.id is not null and v_inv.status not in ('sent', 'accepted') then
    update public.business_invitations set email = v_email, owner_name = v_name, status = 'pending', last_error = null, updated_at = now() where id = v_inv.id;
  elsif v_inv.id is not null then
    update public.business_invitations set owner_name = v_name, updated_at = now() where id = v_inv.id;
  else
    insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role) values (p_business_id, v_email, v_name, v_actor, 'pending', 'owner');
  end if;
  update public.businesses set setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('owner', jsonb_build_object('phone', v_phone)),
         updated_at = now() where id = p_business_id;
  perform public.zella_setup_save_done(p_business_id, 'owner', b.onboarding_status, 'owner_setup', v_actor, 'owner.saved',
    jsonb_build_object('entity_type', 'business_invitation',
      'old_data', jsonb_build_object('email', public.zella_admin_mask(v_inv.email), 'invitation_status', v_inv.status),
      'new_data', jsonb_build_object('name', v_name, 'email', public.zella_admin_mask(v_email), 'email_changed', v_inv.email is distinct from v_email)), p_context, 'owner');
  return jsonb_build_object('businessId', p_business_id);
end $function$;

-- the save is now exactly this file's (grants are unchanged: CREATE OR REPLACE keeps them)
do $$ begin
  if md5(pg_get_functiondef('public.zella_setup_save_owner(uuid, uuid, jsonb, jsonb)'::regprocedure)) <> 'bae7c21e1931b1cef97c80b2ce557b77' then
    raise exception 'VERSION_MISMATCH: zella_setup_save_owner is not this file''s version after applying it';
  end if;
end $$;
commit;
