-- Zella Voice: Create Business step 3, Texting registration (D-303; owner, 14 Dec 2026: "you build 10dlc in step 3",
-- approved mock-up create-texting). US phone networks register every business that texts customers (10DLC; COM-10).
--   1. texting_registration_details (new, private): what the registration needs beyond step 1 (business type, tax ID,
--      the kinds of texts, how customers agree, a sample text) and the request to submit it: draft, waiting for
--      approval, approved to submit, declined. Row security on, nothing granted to signed in people or the public; only
--      the functions below read and write it (TEN-2, SEC-8). The tax ID is business confidential: never in an audit row.
--   2. zella_setup_save_texting(actor, business, input, context) (new, server only): saves the details with checks (a
--      business type and kinds of text the screen offers; a 9 digit tax ID, kept as NN-NNNNNNN; offers and promotions
--      refused at launch, MARKETING_NOT_AVAILABLE; a sample text that names the business and says STOP). With
--      ask_to_submit it needs every detail (TEXTING_DETAILS_INCOMPLETE) and then locks them until a decision
--      (TEXTING_REQUEST_OPEN). Marks step 3's Texting registration part saved ("texting"). The saved tax ID is kept, in
--      the same locked save, when the input has no tax_id key or keep_tax_id is true (a yes or no, INVALID_INPUT
--      otherwise); an explicit empty tax_id clears it, and so does keep_tax_id false with no tax_id. Owner, 15 Dec 2026
--      (D-304): a new tax ID must be 9 digits whose first two the IRS issues (irs_ein_prefixes, new, private, seeded from
--      the IRS's list; TAX_ID_INVALID) and needs ein_confirmed true (TAX_ID_CONFIRMATION_REQUIRED), saved as
--      ein_confirmed_at and ein_confirmed_by; a kept one keeps its confirmation; a sole proprietor gives or keeps none
--      (TAX_ID_NOT_FOR_SOLE_PROPRIETOR) and is never asked for one.
--   3. zella_admin_texting_request_decide(business, approve, reason) (new, signed in admins with comms.manage who may
--      approve): a second Zella Voice owner approves or declines (a reason needed); never the one who asked
--      (SECOND_PERSON_REQUIRED). Approval means "send it to Telnyx"; until the submission is built behind its switch, the
--      Zella Voice team submits by hand and records it with zella_admin_set_texting_registration, as today.
-- Nothing is sent to Telnyx or anyone. No existing function or row changes. Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4), with the owner-provision-business deploy. Verify:
-- tests/texting_details/run.sh. Rollback: sql/rollback/zella_texting_details_rollback.sql (refuses while details are kept).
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
  if to_regprocedure('public.zella_setup_save_authorize(uuid)') is null or to_regprocedure('public.zella_setup_save_done(uuid, text, text, text, uuid, text, jsonb, jsonb, text)') is null
     or to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_can_approve(uuid)') is null
     or to_regclass('public.texting_registrations') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
end $$;

create table if not exists public.texting_registration_details (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  business_type text check (business_type is null or business_type in ('sole_proprietor', 'llc', 'corporation', 'partnership', 'nonprofit')),
  tax_id text check (tax_id is null or tax_id ~ '^[0-9]{2}-[0-9]{7}$'),
  use_cases text[] not null default '{}' check (use_cases <@ array['appointments', 'replies', 'missed_calls']::text[]),
  opt_in text check (opt_in is null or length(opt_in) between 1 and 500),
  sample_text text check (sample_text is null or length(sample_text) between 1 and 320),
  request_status text not null default 'draft' check (request_status in ('draft', 'waiting_approval', 'approved_to_submit', 'declined')),
  requested_by uuid, requested_at timestamptz,
  decided_by uuid, decided_at timestamptz,
  decline_reason text check (decline_reason is null or length(decline_reason) between 5 and 300),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  constraint texting_details_asked check (request_status = 'draft' or (requested_by is not null and requested_at is not null)),
  constraint texting_details_decided check (request_status not in ('approved_to_submit', 'declined') or (decided_by is not null and decided_at is not null)),
  constraint texting_details_declined check (request_status <> 'declined' or decline_reason is not null)
);
-- who confirmed the tax ID is the business's own EIN, and when (owner, 15 Dec 2026, D-304)
alter table public.texting_registration_details add column if not exists ein_confirmed_at timestamptz;
alter table public.texting_registration_details add column if not exists ein_confirmed_by uuid;
alter table public.texting_registration_details enable row level security;
revoke all on table public.texting_registration_details from public, anon, authenticated;

-- 1b. the EIN prefixes the IRS issues (owner, 15 Dec 2026, D-304): the one list a new tax ID's first two digits are
-- checked against. Source: IRS, "How EINs are assigned and valid EIN prefixes"
-- (https://www.irs.gov/businesses/small-businesses-self-employed/how-eins-are-assigned-and-valid-ein-prefixes).
-- The same list as web/src/wizard/einPrefixes.js. Private: only the save reads it
create table if not exists public.irs_ein_prefixes (prefix char(2) primary key check (prefix ~ '^[0-9]{2}$'));
alter table public.irs_ein_prefixes enable row level security;
revoke all on table public.irs_ein_prefixes from public, anon, authenticated;
insert into public.irs_ein_prefixes (prefix)
select lpad(n::text, 2, '0') from (
  select generate_series(1, 6) union all select generate_series(10, 16) union all select generate_series(20, 27)
  union all select generate_series(30, 48) union all select generate_series(50, 68) union all select generate_series(71, 77)
  union all select generate_series(80, 88) union all select generate_series(90, 95) union all select 98 union all select 99) x(n)
on conflict (prefix) do nothing;

-- 2. the save (server only: the edge function, after it checked the admin)
CREATE OR REPLACE FUNCTION public.zella_setup_save_texting(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; d public.texting_registration_details;
  v_type text := nullif(btrim(coalesce(p_input ->> 'business_type', '')), '');
  v_tax text := regexp_replace(coalesce(p_input ->> 'tax_id', ''), '[\s-]', '', 'g');
  v_uses text[]; v_optin text := nullif(btrim(coalesce(p_input ->> 'opt_in', '')), '');
  v_sample text := nullif(btrim(coalesce(p_input ->> 'sample_text', '')), '');
  v_ask boolean := coalesce((p_input ->> 'ask_to_submit')::boolean, false); v_missing text[] := '{}'; v_status text;
  v_keep boolean; v_conf_at timestamptz; v_conf_by uuid;
begin
  if jsonb_typeof(p_input) is distinct from 'object' or jsonb_typeof(coalesce(p_input -> 'use_cases', '[]'::jsonb)) <> 'array' then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into d from public.texting_registration_details where business_id = p_business_id for update;
  if d.request_status in ('waiting_approval', 'approved_to_submit') then raise exception 'TEXTING_REQUEST_OPEN'; end if;
  -- the saved tax ID is kept here, under the row lock above, when the input has no tax_id or says keep_tax_id (the
  -- screen shows only its last 4 digits): no read and send back, so a replace saved meanwhile is never undone. An
  -- explicit empty tax_id clears it
  if (p_input ? 'keep_tax_id') and jsonb_typeof(p_input -> 'keep_tax_id') <> 'boolean' then raise exception 'INVALID_INPUT'; end if;
  -- (D-304) an explicit keep_tax_id false with no tax_id clears it too: a sole proprietor is never asked for one
  v_keep := coalesce((p_input ->> 'keep_tax_id')::boolean, false) or not (p_input ? 'tax_id' or p_input ? 'keep_tax_id');
  if v_keep then
    v_tax := replace(coalesce(d.tax_id, ''), '-', '');
    v_conf_at := d.ein_confirmed_at; v_conf_by := d.ein_confirmed_by;   -- a kept tax ID keeps its confirmation
  end if;
  if v_type is not null and v_type not in ('sole_proprietor', 'llc', 'corporation', 'partnership', 'nonprofit') then raise exception 'TEXTING_DETAILS_INVALID'; end if;
  -- (owner, 15 Dec 2026, D-304) a sole proprietor registers without an EIN: none given, none kept
  if v_type = 'sole_proprietor' and v_tax <> '' then raise exception 'TAX_ID_NOT_FOR_SOLE_PROPRIETOR'; end if;
  if v_tax <> '' and not v_keep then
    -- a new tax ID: 9 digits whose first two the IRS issues (irs_ein_prefixes), confirmed as the business's own EIN
    if v_tax !~ '^[0-9]{9}$' or not exists (select 1 from public.irs_ein_prefixes x where x.prefix = left(v_tax, 2)) then
      raise exception 'TAX_ID_INVALID';
    end if;
    if p_input -> 'ein_confirmed' is distinct from 'true'::jsonb then raise exception 'TAX_ID_CONFIRMATION_REQUIRED'; end if;
    v_conf_at := now(); v_conf_by := v_actor;
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_uses from jsonb_array_elements_text(coalesce(p_input -> 'use_cases', '[]'::jsonb)) x;
  -- offers and promotions need each customer's own yes and a separate registration: off at launch (COM-2)
  if 'marketing' = any (v_uses) then raise exception 'MARKETING_NOT_AVAILABLE'; end if;
  if not (v_uses <@ array['appointments', 'replies', 'missed_calls']::text[]) then raise exception 'TEXTING_DETAILS_INVALID'; end if;
  if (v_optin is not null and length(v_optin) > 500) then raise exception 'TEXTING_DETAILS_INVALID'; end if;
  -- the phone networks want each sample to name the business and say how to stop (COM-7)
  if v_sample is not null and (length(v_sample) > 320 or position(lower(btrim(b.name)) in lower(v_sample)) = 0 or v_sample !~ '\mSTOP\M') then
    raise exception 'SAMPLE_TEXT_INVALID';
  end if;
  if v_ask then
    -- a business whose answer to "Will this business text its customers?" is no doesn't register (owner, 14 Dec 2026)
    if b.setup_data #> '{integrations,texts_customers}' = 'false'::jsonb then raise exception 'TEXTING_NOT_CHOSEN'; end if;
    if nullif(btrim(coalesce(b.legal_name, '')), '') is null then v_missing := array_append(v_missing, 'legal_name'); end if;
    if nullif(btrim(coalesce(b.address_line_1, '')), '') is null or nullif(btrim(coalesce(b.city, '')), '') is null
       or nullif(btrim(coalesce(b.state, '')), '') is null or nullif(btrim(coalesce(b.postal_code, '')), '') is null then v_missing := array_append(v_missing, 'address'); end if;
    if v_type is null then v_missing := array_append(v_missing, 'business_type'); end if;
    if v_type is distinct from 'sole_proprietor' and v_tax = '' then v_missing := array_append(v_missing, 'tax_id'); end if;
    if cardinality(v_uses) = 0 then v_missing := array_append(v_missing, 'use_cases'); end if;
    if v_optin is null then v_missing := array_append(v_missing, 'opt_in'); end if;
    if v_sample is null then v_missing := array_append(v_missing, 'sample_text'); end if;
    if cardinality(v_missing) > 0 then raise exception 'TEXTING_DETAILS_INCOMPLETE' using detail = to_jsonb(v_missing)::text; end if;
  end if;
  v_status := case when v_ask then 'waiting_approval' else 'draft' end;
  if v_tax = '' then v_conf_at := null; v_conf_by := null; end if;
  insert into public.texting_registration_details as t (business_id, business_type, tax_id, use_cases, opt_in, sample_text, request_status,
         requested_by, requested_at, decided_by, decided_at, decline_reason, updated_by, updated_at, ein_confirmed_at, ein_confirmed_by)
  values (p_business_id, v_type, case when v_tax = '' then null else substr(v_tax, 1, 2) || '-' || substr(v_tax, 3) end, v_uses, v_optin, v_sample,
          v_status, case when v_ask then v_actor end, case when v_ask then now() end, null, null, null, v_actor, now(), v_conf_at, v_conf_by)
  on conflict (business_id) do update set business_type = excluded.business_type, tax_id = excluded.tax_id, use_cases = excluded.use_cases,
         ein_confirmed_at = excluded.ein_confirmed_at, ein_confirmed_by = excluded.ein_confirmed_by,
         opt_in = excluded.opt_in, sample_text = excluded.sample_text, request_status = excluded.request_status,
         requested_by = excluded.requested_by, requested_at = excluded.requested_at, decided_by = null, decided_at = null,
         decline_reason = null, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  -- the audit names the fields; the tax ID only as changed or not (DB-13, PRV-2)
  perform public.zella_setup_save_done(p_business_id, 'texting', b.onboarding_status, null, v_actor,
    case when v_ask then 'texting.submit_requested' else 'texting.details_saved' end,
    jsonb_build_object('entity_type', 'business', 'entity_id', p_business_id,
      'old_data', jsonb_build_object('request_status', d.request_status, 'business_type', d.business_type, 'use_cases', to_jsonb(d.use_cases)),
      'new_data', jsonb_build_object('request_status', v_status, 'business_type', v_type, 'use_cases', to_jsonb(v_uses),
        'tax_id_changed', d.tax_id is distinct from (case when v_tax = '' then null else substr(v_tax, 1, 2) || '-' || substr(v_tax, 3) end))), p_context);
  return jsonb_build_object('businessId', p_business_id, 'requestStatus', v_status);
end $function$;
revoke all on function public.zella_setup_save_texting(uuid, uuid, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.zella_setup_save_texting(uuid, uuid, jsonb, jsonb) to service_role;

-- 3. the second Zella Voice owner's decision
CREATE OR REPLACE FUNCTION public.zella_admin_texting_request_decide(p_business uuid, p_approve boolean, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := public.zella_admin_require('comms.manage'); d public.texting_registration_details;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), ''); v_status text;
begin
  if not public.zella_can_approve(v_uid) then raise exception 'NOT_ALLOWED'; end if;
  if p_approve is null then raise exception 'INVALID_INPUT'; end if;
  select * into d from public.texting_registration_details where business_id = p_business for update;
  if not found or d.request_status <> 'waiting_approval' then raise exception 'NOTHING_TO_DECIDE'; end if;
  if d.requested_by = v_uid then raise exception 'SECOND_PERSON_REQUIRED'; end if;
  if not p_approve and (v_reason is null or length(v_reason) < 5 or length(v_reason) > 300) then raise exception 'REASON_REQUIRED'; end if;
  v_status := case when p_approve then 'approved_to_submit' else 'declined' end;
  update public.texting_registration_details
     set request_status = v_status, decided_by = v_uid, decided_at = now(), decline_reason = case when p_approve then null else v_reason end
   where business_id = p_business;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business, v_uid, case when p_approve then 'texting.submit_approved' else 'texting.submit_declined' end, 'business', p_business,
          jsonb_build_object('request_status', d.request_status), jsonb_build_object('request_status', v_status, 'reason', case when p_approve then null else v_reason end));
  return jsonb_build_object('businessId', p_business, 'requestStatus', v_status);
end $function$;
revoke all on function public.zella_admin_texting_request_decide(uuid, boolean, text) from public, anon;
grant execute on function public.zella_admin_texting_request_decide(uuid, boolean, text) to authenticated, service_role;
commit;
