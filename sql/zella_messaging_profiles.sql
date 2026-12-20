-- Zella Voice: each business has its own Telnyx messaging profile, made from the admin dashboard (owner decisions,
-- 14 Dec 2026: "each business gets its own Telnyx messaging profile, created by the dashboard"; "everything for external
-- software should be controlled from our dashboard"). Telnyx keeps opt-outs per messaging profile, so a STOP to one
-- business must never block another's texts (NN-8, COM-11). Nothing here calls Telnyx: owner-provision-business
-- (providers.ts, messaging_profile_create) does, between the claim and the finish.
--   1. business_messaging_profiles: one row per business (business_id is the key, TEN-1, TEN-10), the provider's profile
--      id, ready / creating / failed, the last error and the claim. Server only: row security on, no policies, no grants.
--   2. zella_messaging_profile_claim(actor, business) (server only): telephony.manage (NOT_ALLOWED), an open business
--      (BUSINESS_NOT_FOUND, BUSINESS_CLOSED, and BUSINESS_NOT_AVAILABLE while it is suspended). A ready profile answers { state: ready } and is never made again; a claim
--      running for less than 5 minutes is PROFILE_BUSY; otherwise { state: claimed, claim, business_name, profile_id }
--      (the profile id made so far, so a retry finishes it instead of making a second profile).
--   3. zella_messaging_profile_finish(actor, business, claim, outcome, profile id, error) (server only): only that claim
--      (NOT_CLAIMED); ready or failed (INVALID_OUTCOME); audited telephony.messaging_profile_ready / _failed with the
--      error words, never the provider id (DB-13).
--   4. zella_messaging_profile_get(actor, business) (server only): businesses.view; { status, error, updated_at,
--      numbers_on_profile, numbers_active } or null. The provider id is never returned to a screen.
--   5. zella_messaging_profile_numbers(actor, business) (server only): telephony.manage; the ready profile's id and the
--      business's own active numbers not on it yet (to_attach), for owner-provision-business to put on it at Telnyx.
--   6. zella_messaging_profile_attached(actor, business, numbers) (server only): telephony.manage; records the numbers
--      Telnyx put on the profile, only the business's own active ones (TEN-5), read with their rows FOR SHARE so a move or
--      pause in flight is waited for; the others are named back (numbers_left_out); the numbers recorded come off every
--      other business's list (a number sits on one profile at Telnyx); one record at a time (a transaction advisory lock
--      taken before any profile row, so two records never lock rows in reverse order); audited
--      telephony.messaging_numbers_attached.
-- Every function is new: absent or exactly this file's, otherwise VERSION_MISMATCH. Safe to run twice. Read committed,
-- under the zella_schema_change lock. Needs the owner's approval (NN-4). Verify: tests/messaging_profiles/run.sh.
-- Rollback: sql/rollback/zella_messaging_profiles_rollback.sql (refuses while a profile is recorded, DB-4).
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
  if to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_messaging_profile_claim(uuid,uuid)', 'a4c9f80babbb17902021e6523e9892cf'),
      ('public.zella_messaging_profile_finish(uuid,uuid,uuid,text,text,text)', 'fcdd6bbeeebbc5de13d2188357b681aa'),
      ('public.zella_messaging_profile_get(uuid,uuid)', '291e9acb652a96695b91e8a2378e3893'),
      ('public.zella_messaging_profile_numbers(uuid,uuid)', 'a8347618ec8becd013b2953d6cbc561d'),
      ('public.zella_messaging_profile_attached(uuid,uuid,text[])', '78fcc33e5937bf0aa19bd95ae40b41ba')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null then
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
        raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
      end if;
    end if;
  end loop;
end $$;

create table if not exists public.business_messaging_profiles (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  provider text not null default 'telnyx' check (provider = 'telnyx'),
  profile_id text check (profile_id is null or length(profile_id) between 1 and 100),
  status text not null default 'creating' check (status in ('creating', 'ready', 'failed')),
  error text check (error is null or length(error) <= 500),
  attached_numbers text[] not null default '{}',
  claim_token uuid,
  claimed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
comment on table public.business_messaging_profiles is 'Each business''s own Telnyx messaging profile (sql/zella_messaging_profiles.sql): server only';
alter table public.business_messaging_profiles enable row level security;
revoke all on table public.business_messaging_profiles from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.zella_messaging_profile_claim(p_actor uuid, p_business uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b record; r public.business_messaging_profiles; v_claim uuid := gen_random_uuid();
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  select id, name, cancelled_at, suspended_at, is_active into b from public.businesses where id = p_business for share;
  if b.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if b.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  if b.suspended_at is not null then raise exception 'BUSINESS_NOT_AVAILABLE'; end if;
  insert into public.business_messaging_profiles (business_id) values (p_business) on conflict (business_id) do nothing;
  select * into r from public.business_messaging_profiles where business_id = p_business for update;
  if r.status = 'ready' then return jsonb_build_object('state', 'ready'); end if;
  if r.claim_token is not null and r.claimed_at > now() - interval '5 minutes' then raise exception 'PROFILE_BUSY'; end if;
  update public.business_messaging_profiles set status = 'creating', claim_token = v_claim, claimed_at = now(), updated_at = now()
   where business_id = p_business;
  return jsonb_build_object('state', 'claimed', 'claim', v_claim, 'business_name', b.name, 'profile_id', r.profile_id);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_messaging_profile_finish(p_actor uuid, p_business uuid, p_claim uuid, p_outcome text, p_profile_id text, p_error text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_messaging_profiles;
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  if p_outcome is null or p_outcome not in ('ready', 'failed') then raise exception 'INVALID_OUTCOME'; end if;
  update public.business_messaging_profiles
     set status = p_outcome, profile_id = coalesce(left(nullif(btrim(coalesce(p_profile_id, '')), ''), 100), profile_id),
         error = case when p_outcome = 'failed' then left(coalesce(p_error, 'Not recorded'), 500) end,
         claim_token = null, claimed_at = null, updated_at = now()
   where business_id = p_business and claim_token = p_claim
  returning * into r;
  if r.business_id is null then raise exception 'NOT_CLAIMED'; end if;
  perform public.zella_actor_audit(p_actor, 'telephony.messaging_profile_' || p_outcome, 'business_messaging_profile', null, p_business,
    jsonb_build_object('status', 'creating'), jsonb_build_object('status', r.status, 'error', r.error));
  return jsonb_build_object('status', r.status, 'error', r.error);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_messaging_profile_get(p_actor uuid, p_business uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return (select jsonb_build_object('status', m.status, 'error', m.error, 'updated_at', m.updated_at,
            'numbers_on_profile', (select count(*) from public.business_phone_numbers n where n.business_id = p_business and n.status = 'active' and n.e164 = any (m.attached_numbers)),
            'numbers_active', (select count(*) from public.business_phone_numbers n where n.business_id = p_business and n.status = 'active'))
            from public.business_messaging_profiles m where m.business_id = p_business);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_messaging_profile_numbers(p_actor uuid, p_business uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m public.business_messaging_profiles;
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  select * into m from public.business_messaging_profiles where business_id = p_business;
  if m.business_id is null or m.status <> 'ready' or m.profile_id is null then return jsonb_build_object('ready', false); end if;
  return jsonb_build_object('ready', true, 'profile_id', m.profile_id,
    'to_attach', coalesce((select jsonb_agg(n.e164 order by n.e164) from public.business_phone_numbers n
                             where n.business_id = p_business and n.status = 'active' and not (n.e164 = any (m.attached_numbers))), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_messaging_profile_attached(p_actor uuid, p_business uuid, p_numbers text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_new text[]; v_before text[]; v_left text[];
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  -- one record at a time, before any profile row is locked: each record locks its own row and then other businesses'
  -- rows, so two at once could lock them in reverse order and deadlock (CodeAnt on #823). Held until commit
  perform pg_advisory_xact_lock(hashtextextended('zella_messaging_profile_attached', 0));
  select attached_numbers into v_before from public.business_messaging_profiles where business_id = p_business and status = 'ready' for update;
  if v_before is null then raise exception 'NOT_READY'; end if;
  -- only this business's own active numbers (TEN-5), their rows held FOR SHARE until commit, in id order: a move
  -- (zella_number_move_complete), an assignment or a pause in flight locks the number's row FOR UPDATE, so this waits
  -- for it and reads the number as it is now; one that starts later waits for this record (CodeAnt on #823)
  select coalesce(array_agg(distinct s.e164 order by s.e164), '{}') into v_new from (
    select n.e164 from public.business_phone_numbers n
     where n.business_id = p_business and n.status = 'active' and (n.e164 = any (p_numbers) or n.e164 = any (v_before))
     order by n.id for share of n) s;
  -- what Telnyx put on this profile but is no longer this business's active number (moved, paused or released
  -- meanwhile): never recorded here, and named back, since at Telnyx it now sits on this business's profile
  select coalesce(array_agg(distinct x order by x), '{}') into v_left from unnest(coalesce(p_numbers, '{}')) x where not (x = any (v_new));
  update public.business_messaging_profiles set attached_numbers = v_new, updated_at = now() where business_id = p_business;
  -- at Telnyx a number sits on one profile: those on this one now are off every other business's list, so a number
  -- that comes back to a business it left is put on that business's profile again (CodeAnt on #823)
  update public.business_messaging_profiles o set attached_numbers = array(select x from unnest(o.attached_numbers) x where not (x = any (v_new))), updated_at = now()
   where o.business_id <> p_business and o.attached_numbers && v_new;
  perform public.zella_actor_audit(p_actor, 'telephony.messaging_numbers_attached', 'business_messaging_profile', null, p_business,
    jsonb_build_object('numbers', cardinality(v_before)), jsonb_build_object('numbers', cardinality(v_new), 'left_out', cardinality(v_left)));
  return jsonb_build_object('numbers_on_profile', cardinality(v_new), 'numbers_left_out', to_jsonb(v_left));
end $function$;

revoke all on function public.zella_messaging_profile_claim(uuid, uuid), public.zella_messaging_profile_finish(uuid, uuid, uuid, text, text, text),
  public.zella_messaging_profile_get(uuid, uuid), public.zella_messaging_profile_numbers(uuid, uuid),
  public.zella_messaging_profile_attached(uuid, uuid, text[]) from public, anon, authenticated;
grant execute on function public.zella_messaging_profile_claim(uuid, uuid), public.zella_messaging_profile_finish(uuid, uuid, uuid, text, text, text),
  public.zella_messaging_profile_get(uuid, uuid), public.zella_messaging_profile_numbers(uuid, uuid),
  public.zella_messaging_profile_attached(uuid, uuid, text[]) to service_role;

commit;
