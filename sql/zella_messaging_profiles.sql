-- Zella Voice: each business has its own Telnyx messaging profile, made from the admin dashboard (owner decisions,
-- 14 Dec 2026: "each business gets its own Telnyx messaging profile, created by the dashboard"; "everything for external
-- software should be controlled from our dashboard"). Telnyx keeps opt-outs per messaging profile, so a STOP to one
-- business must never block another's texts (NN-8, COM-11). Nothing here calls Telnyx: owner-provision-business
-- (providers.ts, messaging_profile_create) does, between the claim and the finish.
--   1. business_messaging_profiles: one row per business (business_id is the key, TEN-1, TEN-10), the provider's profile
--      id, ready / creating / failed, the last error and the claim. Server only: row security on, no policies, no grants.
--   2. zella_messaging_profile_claim(actor, business) (server only): telephony.manage (NOT_ALLOWED), an open business
--      (BUSINESS_NOT_FOUND, BUSINESS_CLOSED). A ready profile answers { state: ready } and is never made again; a claim
--      running for less than 5 minutes is PROFILE_BUSY; otherwise { state: claimed, claim, business_name, profile_id }
--      (the profile id made so far, so a retry finishes it instead of making a second profile).
--   3. zella_messaging_profile_finish(actor, business, claim, outcome, profile id, error) (server only): only that claim
--      (NOT_CLAIMED); ready or failed (INVALID_OUTCOME); audited telephony.messaging_profile_ready / _failed with the
--      error words, never the provider id (DB-13).
--   4. zella_messaging_profile_get(actor, business) (server only): businesses.view; { status, error, updated_at } or
--      null. The provider id is never returned to a screen.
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
      ('public.zella_messaging_profile_claim(uuid,uuid)', '2c6440afb443910c18e244a464ebe64d'),
      ('public.zella_messaging_profile_finish(uuid,uuid,uuid,text,text,text)', 'fcdd6bbeeebbc5de13d2188357b681aa'),
      ('public.zella_messaging_profile_get(uuid,uuid)', '0bf0818369866e7122a4dc0b5b7cd607')) v(sig, want) loop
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
  select id, name, cancelled_at, is_active into b from public.businesses where id = p_business for share;
  if b.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if b.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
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
  return (select jsonb_build_object('status', status, 'error', error, 'updated_at', updated_at)
            from public.business_messaging_profiles where business_id = p_business);
end $function$;

revoke all on function public.zella_messaging_profile_claim(uuid, uuid), public.zella_messaging_profile_finish(uuid, uuid, uuid, text, text, text),
  public.zella_messaging_profile_get(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_messaging_profile_claim(uuid, uuid), public.zella_messaging_profile_finish(uuid, uuid, uuid, text, text, text),
  public.zella_messaging_profile_get(uuid, uuid) to service_role;

commit;
