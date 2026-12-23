-- Zella Voice: self sign-up on the web, part 5 (the admin approval): ARCHITECTURE §10.21.13 build step 5, §10.21.5,
-- §10.21.8 (D-320, D-323, D-334, D-336, D-337). Rules NN-3 (live switches: self_signup_live, email_live), NN-4, TEN-2,
-- PRV-6 (masked contact details), SEC-3 (a fresh authenticator code for a money or go-live decision).
-- Purpose: a Zella Voice owner reviews each submitted sign-up in the admin's New sign-ups page and decides:
--   - Approve: needs the AI model for this business (D-337), chosen from the approved list (on ai_model_choices with a
--     passing evaluation, or the platform default); records it, moves the application to approved and writes ONE
--     provisioning job with every step "waiting" (nothing runs here: the runner is build step 6, D-336);
--   - Ask for changes: one or more items picked from the server's list (zella_signup_reasons, D-338: never typed), each
--     reopening its place (the ID photo, the phone, the business, Teach Ava, the receptionist), and an optional note; the applicant fixes them and sends the sign-up back
--     (zella_signup_submit, unchanged); the business, Teach Ava and receptionist steps reopen only for the items asked;
--   - Decline: one reason picked from the server's list (a note required only for "Other"); starts the FULL refund of every payment of the sign-up (plan, setup fee and add-ons) as
--     error refunds through billing_refunds and the billing outbox (the existing refund path, one key per payment, so a
--     second click never refunds twice) and cancels the subscription at once (the outbox again, one key).
--   Each decision is audited, tells the applicant in the app (notifications) and by email (platform_emails J1, J2, J3:
--   recorded, sent only while email_live is on), and resolves the "new sign-up" alert. The applicant's Waiting screen
--   reads the result (zella_signup_checklist_status, replaced): the changes asked, the reason and the refund's state.
-- Who: reading needs businesses.view (zella_admin_signup_list, zella_admin_signup_get). Deciding needs a Zella Voice
-- owner (zella_platform_is_approver, D-80, D-320: "a Zella Voice owner approves") AND an authenticator code entered in
-- the last 5 minutes (aal2 with a totp amr no older than 300 seconds, as mfa_gate.ts), else FRESH_CODE_REQUIRED.
-- What it adds: the table signup_provision_jobs; zella_signup_reasons() (the reasons an admin picks, D-338), zella_signup_fresh_code(), zella_signup_mask_email(text),
-- zella_signup_html(text), zella_signup_risk_words(jsonb), zella_signup_refund_state(uuid),
-- zella_admin_signup_row(public.signup_applications), zella_admin_signup_list(text,text,integer),
-- zella_admin_signup_get(uuid), zella_admin_signup_decide(uuid,text,text,jsonb,text), and a trigger on billing_refunds
-- that moves a declined application to refunded once every refund of its decline is processed.
-- Replaces (archived in zella_function_archive, restored by the rollback): zella_signup_checklist_status() (the
-- Waiting screen's answer gains the changes, the reason and the refund), zella_signup_gate(text,integer) (the three
-- draft steps reopen while their change is asked) and zella_signup_checklist_gate(text) (the ID photo, phone and test
-- call rows reopen only while their change is asked).
-- Version guard (DB-3): every function this file owns is absent or exactly this file's version, each replaced one is
-- the version it was written against or this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed
-- only, under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_self_signup.sql, sql/zella_signup_checkout.sql, sql/zella_signup_checklist.sql (the
-- versions after the audit fixes, D-339).
-- Verify: tests/signup_approval/run.sh and load.sh (isolated database only).
-- Rollback: sql/rollback/zella_signup_approval_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4); nothing here turns a switch on.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare d text; f record;
  owned constant jsonb := '{
    "public.zella_signup_reasons()": "3b50109c9f75ac974e2df8e6bfc7d1ff",
    "public.zella_signup_fresh_code()": "b904baf0bd9085d361291e0ed67e3e55",
    "public.zella_signup_mask_email(text)": "669d412a6304516a3fb750955f1e7e32",
    "public.zella_signup_html(text)": "afcdb7826c85e5e53c2537fe7487b3d4",
    "public.zella_signup_risk_words(jsonb)": "d042f1c0fff93b0d24fb2bd93498cbc1",
    "public.zella_signup_refund_state(uuid)": "2fa218769d1aae2da12016d6bfe33067",
    "public.zella_admin_signup_row(public.signup_applications)": "53161c6eb2b1b38d6f1a36ef7e2573f1",
    "public.zella_admin_signup_list(text,text,integer)": "00ab27694c21da0bb450cca0e07a1dc3",
    "public.zella_admin_signup_get(uuid)": "87e50d47bbfd5b028ce9e99a872c970d",
    "public.zella_admin_signup_decide(uuid,text,text,jsonb,text)": "893dd55539685aed1df4195811ebbcef",
    "public.zella_signup_refund_settled_trg()": "3b3bb571c66afcffd6389ab1e0c7b034"
  }';
  -- replaced: the version this file was written against, or this file's
  replaced constant jsonb := '{
    "public.zella_signup_checklist_status()": ["266e39bdea3fe54e5f9d3ba008fbdb1b", "539063eb78fdbeb76d20dfa0edc12f13"],
    "public.zella_signup_gate(text,integer)": ["2c8d42ada78cc2955a78d48db2d6c756", "6961ee2f725ea82c55b91b5e02946598"],
    "public.zella_signup_checklist_gate(text)": ["76a3dec751fb1bf0bba5fc362f79922a", "12ae65f90bfbdac4cc18e35f2e065ffd"]
  }';
begin
  foreach d in array array['public.zella_signup_open_states()', 'public.zella_signup_audit(public.signup_applications,text,jsonb)',
      'public.zella_signup_rank(text)', 'public.zella_signup_checklist_items(public.signup_applications)', 'public.zella_signup_submit()',
      'public.zella_admin_can(text)', 'public.zella_platform_is_approver(uuid)', 'public.zella_setting(text,jsonb)',
      'public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)', 'public.zella_refund_reserved(uuid)',
      'public.zella_billing_outbox_add(uuid,text,text,text,text,jsonb,text,uuid)',
      'public.zella_queue_platform_email(uuid,text,text,text,text,text,text,boolean,uuid,text[])',
      'public.zella_resolve_platform_alerts(text,uuid,text,text)',
      'public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)'] loop
    if to_regprocedure(d) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_self_signup.sql, zella_signup_checkout.sql and zella_signup_checklist.sql first)', d;
    end if;
  end loop;
  if to_regclass('public.signup_applications') is null or to_regclass('public.billing_refunds') is null
     or to_regclass('public.business_ai_models') is null or to_regclass('public.ai_model_choices') is null
     or to_regclass('public.ai_model_eval_runs') is null or to_regclass('public.signup_checkouts') is null
     or to_regclass('public.zella_function_archive') is null or to_regclass('public.business_verification_documents') is null then
    raise exception 'VERSION_MISMATCH: a table this file needs is missing';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is null or not (f.value ? md5(pg_get_functiondef(f.key::regprocedure))) then
      raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
  end loop;
  if to_regclass('public.signup_provision_jobs') is not null and to_regprocedure('public.zella_admin_signup_decide(uuid,text,text,jsonb,text)') is null then
    raise exception 'VERSION_MISMATCH: signup_provision_jobs exists before this file';
  end if;
end $$;

-- 0. the replaced functions, kept as they were (only the version this file was written against)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_signup_approval', s, pg_get_functiondef(s::regprocedure), md5(pg_get_functiondef(s::regprocedure))
  from unnest(array['public.zella_signup_checklist_status()', 'public.zella_signup_gate(text,integer)', 'public.zella_signup_checklist_gate(text)']) s
 where md5(pg_get_functiondef(s::regprocedure)) in ('266e39bdea3fe54e5f9d3ba008fbdb1b', '2c8d42ada78cc2955a78d48db2d6c756', '76a3dec751fb1bf0bba5fc362f79922a')
on conflict (migration, signature) do nothing;

-- 1. the provisioning job an approval writes (one per application). Its steps all wait here: the runner is build step 6.
create table if not exists public.signup_provision_jobs (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null unique references public.signup_applications (id) on delete restrict,
  business_id uuid not null unique references public.businesses (id) on delete restrict,
  status text not null default 'waiting' check (status in ('waiting', 'running', 'done', 'failed')),
  steps jsonb not null check (jsonb_typeof(steps) = 'array' and pg_column_size(steps) <= 16384),
  ai_model text check (ai_model is null or ai_model ~ '^[A-Za-z0-9][A-Za-z0-9.:_/-]{1,79}$'),   -- null: the platform default
  approved_by uuid not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
comment on table public.signup_provision_jobs is
  'Zella Voice self sign-up: the one provisioning job a Zella Voice owner''s approval writes, its steps and their state (ARCHITECTURE §10.21.6, sql/zella_signup_approval.sql): server only';
alter table public.signup_provision_jobs enable row level security;
revoke all on table public.signup_provision_jobs from public, anon, authenticated;
grant select, update on table public.signup_provision_jobs to service_role;

-- 2. helpers
-- an authenticator code entered in the last 5 minutes in this session (aal2 and a totp sign-in no older than 300 s)
create or replace function public.zella_signup_fresh_code() returns boolean
language sql stable set search_path = public as $$
  select coalesce(auth.jwt() ->> 'aal', '') = 'aal2' and exists (
    select 1 from jsonb_array_elements(case when jsonb_typeof(auth.jwt() -> 'amr') = 'array' then auth.jwt() -> 'amr' else '[]'::jsonb end) m
     where m ->> 'method' = 'totp' and coalesce(m ->> 'timestamp', '') ~ '^[0-9]{1,12}$'
       and (m ->> 'timestamp')::bigint between extract(epoch from now())::bigint - 300 and extract(epoch from now())::bigint + 60)
$$;

-- an email as admins see it: a•••@example.com
create or replace function public.zella_signup_mask_email(p text) returns text
language sql immutable set search_path = public as $$
  select case when p ~ '^[^@\s]+@[^@\s]+$' then left(p, 1) || '•••@' || split_part(p, '@', 2) end
$$;

-- text made safe inside an email's HTML
create or replace function public.zella_signup_html(p text) returns text
language sql immutable set search_path = public as $$
  select replace(replace(replace(replace(replace(coalesce(p, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;')
$$;

-- the risk flags in words, for the reviewer only (never shown to the applicant)
create or replace function public.zella_signup_risk_words(p jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select to_jsonb(array_remove(array[
    case when coalesce((p ->> 'strong')::boolean, false) then 'Looks like an existing business' end,
    case when not coalesce((p ->> 'strong')::boolean, false)
              and exists (select 1 from jsonb_array_elements(case when jsonb_typeof(p -> 'matches') = 'array' then p -> 'matches' else '[]'::jsonb end) m
                           where m ->> 'level' = 'medium') then 'Similar to another business or signup' end,
    case when coalesce((p ->> 'free_email')::boolean, false) then 'Free email address' end,
    case when jsonb_typeof(p -> 'existing_owner_of') = 'array' and jsonb_array_length(p -> 'existing_owner_of') > 0 then 'Already owns a Zella Voice business' end,
    case when jsonb_typeof(p -> 'staff_at') = 'array' and jsonb_array_length(p -> 'staff_at') > 0 then 'Staff at another Zella Voice business' end
  ], null))
$$;

-- the refund of a declined sign-up: none, sending, processed or failed, with the amount. Its own refunds first; when
-- earlier refunds already covered everything paid (nothing left to refund, #928 review), those refunds: processed once
-- the application is refunded, on their way until then
create or replace function public.zella_signup_refund_state(p_application uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case
    when count(r.id) > 0 then jsonb_build_object(
      'state', case when a.status = 'refunded' then 'processed' when bool_or(r.status in ('failed', 'rejected')) then 'failed'
                    when bool_and(r.status = 'processed') then 'processed' else 'sending' end,
      'amount_minor', sum(r.amount_minor))
    when a.status in ('declined', 'refunded') and e.amount_minor > 0 then jsonb_build_object(
      'state', case when a.status = 'refunded' then 'processed' else 'sending' end, 'amount_minor', e.amount_minor)
    else jsonb_build_object('state', 'none', 'amount_minor', 0) end
    from public.signup_applications a
    left join public.billing_refunds r on r.business_id = a.business_id and r.idempotency_key like 'signup_decline:%'
    cross join lateral (select coalesce(sum(x.amount_minor), 0) as amount_minor from public.billing_refunds x
                          join public.payments p on p.id = x.payment_id
                         where p.business_id = a.business_id and p.provider = 'stripe' and p.status = 'succeeded'
                           and x.status not in ('failed', 'rejected')) e
   where a.id = p_application
   group by a.id, a.status, e.amount_minor
$$;

-- 2a. the reasons an admin picks from (owner, 21 Dec 2026, D-338): never typed. Each change reopens one place (a step or
-- a checklist row) and carries the words the business reads; each decline reason the words the business reads. The
-- audit keeps the codes; the business's screens and emails show only the words.
create or replace function public.zella_signup_reasons() returns jsonb
language sql immutable set search_path = public as $$
  select jsonb_build_object(
    'changes', jsonb_build_array(
      jsonb_build_object('code', 'id_photo', 'area', 'id', 'words', 'Your ID photo is hard to read'),
      jsonb_build_object('code', 'business_details', 'area', 'business', 'words', 'Your business details don''t match'),
      jsonb_build_object('code', 'business_name', 'area', 'business', 'words', 'Your website or business name needs checking'),
      jsonb_build_object('code', 'services', 'area', 'teach', 'words', 'Ava needs more about your services or prices'),
      jsonb_build_object('code', 'emergency', 'area', 'teach', 'words', 'Check what counts as an emergency'),
      jsonb_build_object('code', 'transfer', 'area', 'teach', 'words', 'Who to transfer calls to is missing'),
      jsonb_build_object('code', 'greeting', 'area', 'voice', 'words', 'Your greeting needs a change'),
      jsonb_build_object('code', 'phone', 'area', 'phone', 'words', 'Your phone choice needs a change')),
    'decline', jsonb_build_array(
      jsonb_build_object('code', 'identity', 'words', 'We couldn''t verify your identity', 'note_required', false),
      jsonb_build_object('code', 'industry', 'words', 'Your industry needs our team to set it up', 'note_required', false),
      jsonb_build_object('code', 'duplicate', 'words', 'This business already uses Zella Voice', 'note_required', false),
      jsonb_build_object('code', 'incomplete', 'words', 'The details look incomplete or not genuine', 'note_required', false),
      jsonb_build_object('code', 'unsupported', 'words', 'We can''t support this type of business yet', 'note_required', false),
      jsonb_build_object('code', 'other', 'words', 'Other', 'note_required', true)),
    'note_max', 500)
$$;

-- 3. one row of the New sign-ups queue (masked contact details, risk flags in words)
create or replace function public.zella_admin_signup_row(a public.signup_applications) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', a.id, 'business_id', a.business_id, 'business_name', b.name, 'industry', i.name,
    'plan', jsonb_build_object('tier', a.draft #>> '{plan,tier}', 'interval', a.draft #>> '{plan,interval}'),
    'submitted_at', a.submitted_at, 'status', a.status, 'decided_at', a.decided_at,
    'waiting_minutes', case when a.status = 'submitted' then floor(extract(epoch from now() - a.submitted_at) / 60)::int end,
    'risk', public.zella_signup_risk_words(a.risk_flags), 'strong', coalesce((a.risk_flags ->> 'strong')::boolean, false),
    'email_masked', public.zella_signup_mask_email(u.email),
    'phone_masked', case when b.phone is not null and length(regexp_replace(b.phone, '\D', '', 'g')) >= 4
                         then '•••' || right(regexp_replace(b.phone, '\D', '', 'g'), 4) end)
    from (select 1) one
    left join public.businesses b on b.id = a.business_id
    left join public.industries i on i.id = b.industry_id
    left join auth.users u on u.id = a.user_id
$$;

-- 4. the queue: one page at a time (keyset), newest decisions first; waiting ones oldest first, strong matches first
--    p_filter: waiting | changes | approved | declined | all    p_after: the "next" of the page before
create or replace function public.zella_admin_signup_list(p_filter text default 'waiting', p_after text default null, p_limit integer default 25)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_states text[]; v_limit int := greatest(1, least(coalesce(p_limit, 25), 100)); k int; ts timestamptz; cid uuid;
        v_rows jsonb; v_next text; n int;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  v_states := case coalesce(p_filter, 'waiting')
    when 'waiting' then array['submitted'] when 'changes' then array['changes_requested']
    when 'approved' then array['approved', 'live'] when 'declined' then array['declined', 'refunded']
    when 'all' then array['submitted', 'changes_requested', 'approved', 'live', 'declined', 'refunded'] end;
  if v_states is null then raise exception 'INVALID_INPUT'; end if;
  if p_after is not null then
    if p_after !~ '^[01]\|[0-9]{4}-[0-9T:.+ -]{10,40}\|[0-9a-f-]{36}$' then raise exception 'INVALID_INPUT'; end if;
    k := split_part(p_after, '|', 1)::int; ts := split_part(p_after, '|', 2)::timestamptz; cid := split_part(p_after, '|', 3)::uuid;
  end if;
  if p_filter is null or p_filter = 'waiting' then
    select coalesce(jsonb_agg(public.zella_admin_signup_row(s.a) order by s.rn) filter (where s.rn <= v_limit), '[]'::jsonb),
           max(case when s.rn = v_limit then s.k || '|' || to_char(s.submitted_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"+00"') || '|' || s.id end),
           count(*)
      into v_rows, v_next, n
      from (select x.*, row_number() over (order by x.k, x.submitted_at, x.id) rn from (
              select case when coalesce((a.risk_flags ->> 'strong')::boolean, false) then 0 else 1 end k, a.submitted_at, a.id, a
                from public.signup_applications a
               where a.status = 'submitted' and a.submitted_at is not null
                 and (p_after is null or (case when coalesce((a.risk_flags ->> 'strong')::boolean, false) then 0 else 1 end, a.submitted_at, a.id) > (k, ts, cid))
               order by 1, 2, 3 limit v_limit + 1) x) s;
  else
    select coalesce(jsonb_agg(public.zella_admin_signup_row(s.a) order by s.rn) filter (where s.rn <= v_limit), '[]'::jsonb),
           max(case when s.rn = v_limit then '0|' || to_char(s.submitted_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"+00"') || '|' || s.id end),
           count(*)
      into v_rows, v_next, n
      from (select x.*, row_number() over (order by x.submitted_at desc, x.id desc) rn from (
              select a.submitted_at, a.id, a from public.signup_applications a
               where a.status = any (v_states) and a.submitted_at is not null
                 and (p_after is null or (a.submitted_at, a.id) < (ts, cid))
               order by a.submitted_at desc, a.id desc limit v_limit + 1) x) s;
  end if;
  if n <= v_limit then v_next := null; end if;
  return jsonb_build_object('filter', coalesce(p_filter, 'waiting'), 'rows', v_rows, 'next', v_next,
    'can_decide', coalesce(public.zella_platform_is_approver(auth.uid()), false),
    'counts', (select jsonb_build_object(
        'waiting', count(*) filter (where status = 'submitted'),
        'longest_wait_minutes', floor(extract(epoch from now() - min(submitted_at) filter (where status = 'submitted')) / 60)::int,
        'changes', count(*) filter (where status = 'changes_requested'),
        'approved_this_month', count(*) filter (where status in ('approved', 'live') and decided_at >= date_trunc('month', now())))
      from public.signup_applications where status in ('submitted', 'changes_requested', 'approved', 'live')));
end $$;

-- 5. one sign-up's review: everything the owner checks, contact details masked, the ID photo's record (its picture
--    opens through the Verification desk's one minute link, document_view), the AI models to choose from
create or replace function public.zella_admin_signup_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; b public.businesses; d record; q jsonb; v_paid bigint; v_paid_at timestamptz; j public.signup_provision_jobs;
        v_default text; v_email text; v_card text;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into a from public.signup_applications where id = p_id;
  if a.id is null or a.submitted_at is null then raise exception 'NOT_FOUND'; end if;   -- only sign-ups sent for review
  select * into b from public.businesses where id = a.business_id;
  select email into v_email from auth.users where id = a.user_id;
  select id, status, kind, mime_type, created_at, review_note into d from public.business_verification_documents
   where business_id = a.business_id and kind = 'owner_identity' and status <> 'replaced' order by created_at desc limit 1;
  select x.quote into q from public.signup_checkouts x join public.billing_checkouts k on k.id = x.checkout_id
   where x.application_id = a.id and k.status = 'paid' order by k.created_at desc limit 1;
  select sum(amount_minor), max(paid_at) into v_paid, v_paid_at from public.payments
   where business_id = a.business_id and provider = 'stripe' and status = 'succeeded';
  select payment_method into v_card from public.payments
   where business_id = a.business_id and provider = 'stripe' and status = 'succeeded' order by paid_at desc nulls last limit 1;
  select * into j from public.signup_provision_jobs where application_id = a.id;
  v_default := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');
  return jsonb_build_object(
    'row', public.zella_admin_signup_row(a),
    'business', jsonb_build_object('name', b.name, 'website', b.website, 'timezone', b.timezone,
      'address', nullif(concat_ws(', ', b.address_line_1, b.city, nullif(concat_ws(' ', b.state, b.postal_code), '')), ''),
      'locations', a.draft ->> 'locations'),
    'owner', jsonb_build_object('email_masked', public.zella_signup_mask_email(v_email),
      'consents', (select coalesce(jsonb_object_agg(key, value -> 'at'), '{}'::jsonb) from jsonb_each(coalesce(a.consents, '{}'::jsonb)))),
    'receptionist', jsonb_build_object('name', a.draft #>> '{voice,receptionist_name}', 'voice', a.draft #>> '{voice,name}',
      'languages', a.draft #> '{voice,languages}', 'greeting', a.draft #>> '{voice,greeting}'),
    'teach', (select coalesce(jsonb_object_agg(key, jsonb_build_object('confirmed', coalesce((value ->> 'confirmed')::boolean, false),
        'items', case when jsonb_typeof(value #> '{content,items}') = 'array' then jsonb_array_length(value #> '{content,items}') end,
        'content', value -> 'content')), '{}'::jsonb) from jsonb_each(coalesce(a.draft -> 'teach', '{}'::jsonb))),
    'plan', jsonb_build_object('tier', coalesce(q ->> 'tier', a.draft #>> '{plan,tier}'), 'interval', coalesce(q ->> 'interval', a.draft #>> '{plan,interval}'),
      'plan_minor', q -> 'plan_minor', 'setup_minor', q -> 'setup_minor', 'addons', coalesce(q -> 'addons', '[]'::jsonb),
      'total_minor', q -> 'total_minor', 'currency', coalesce(q ->> 'currency', 'usd')),
    'payment', jsonb_build_object('paid_minor', coalesce(v_paid, 0), 'paid_at', v_paid_at,
      'card_last4', case when v_card ~ '[0-9]{4}$' then right(v_card, 4) end,
      'autopay_agreed_at', (select x.agreed_at from public.signup_checkouts x where x.application_id = a.id and x.agreed_at is not null order by x.agreed_at desc limit 1)),
    'id_document', case when d.id is not null then jsonb_build_object('id', d.id, 'status', d.status, 'mime_type', d.mime_type,
      'uploaded_at', d.created_at, 'note', d.review_note) end,
    'phone', jsonb_build_object('choice', a.phone_choice, 'area_code', a.reserved_area_code,
      'number_masked', case when a.forward_number_e164 is not null then '•••' || right(a.forward_number_e164, 4) end,
      'carrier', a.forward_carrier),
    'test_call', jsonb_build_object('state', coalesce(a.draft #>> '{checklist,test_call,state}', 'todo'), 'at', a.test_call_at),
    'risk', public.zella_signup_risk_words(a.risk_flags),
    'decision', case when a.decision is not null then jsonb_build_object('decision', a.decision, 'reason', a.decision_reason,
      'changes', a.changes_requested, 'decided_at', a.decided_at, 'by_me', a.decided_by = auth.uid()) end,
    'refund', public.zella_signup_refund_state(a.id),
    'job', case when j.id is not null then jsonb_build_object('id', j.id, 'status', j.status, 'steps', j.steps,
      'ai_model', j.ai_model, 'ai_model_default', j.ai_model is null, 'created_at', j.created_at) end,
    'can_decide', coalesce(public.zella_platform_is_approver(auth.uid()), false),
    'reasons', public.zella_signup_reasons(),
    -- the photo opens through the Verification desk's document_view, which needs businesses.manage
    'can_open_id', coalesce(public.zella_admin_can('businesses.manage'), false),
    'models', jsonb_build_object('default', v_default,
      'choices', coalesce((select jsonb_agg(jsonb_build_object('value', c.value, 'is_default', c.value is not distinct from v_default,
          'eval_state', coalesce((select case when e.passed then 'passed' else 'failed' end from public.ai_model_eval_runs e
                                   where e.setting_key = c.setting_key and e.value = c.value order by e.seq desc limit 1), 'none'),
          'eval_at', (select max(e.recorded_at) from public.ai_model_eval_runs e where e.setting_key = c.setting_key and e.value = c.value))
        order by c.added_at, c.value) from public.ai_model_choices c where c.setting_key = 'voice_llm_model'), '[]'::jsonb)));
end $$;

-- 6. the decision. p_decision: approve | changes_requested | decline.
--    approve: p_ai_model 'default' (the platform default) or an approved model; p_reason an optional note
--    changes_requested: p_changes the codes picked from zella_signup_reasons() changes (1 or more, each once), p_reason an
--      optional note (up to 500 characters) shown to the business under the list
--    decline: p_changes {"reason": <a code from zella_signup_reasons() decline>}, p_reason a note (up to 500 characters;
--      required for "other")
-- From submitted every decision; from changes_requested only decline. The same decision again answers changed false.
create or replace function public.zella_admin_signup_decide(p_id uuid, p_decision text, p_reason text, p_changes jsonb, p_ai_model text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid := auth.uid(); a public.signup_applications; v_before text; v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
        v_model text := nullif(btrim(coalesce(p_ai_model, '')), ''); v_default text; v_items jsonb; v_job uuid; v_name text; v_email text;
        p record; s record; r public.billing_refunds; v_free bigint; v_refunds int := 0; v_total bigint := 0; v_words text;
        v_subject text; v_text text; v_html text; v_code text; v_key text; v_pick jsonb; v_codes jsonb;
begin
  if v_actor is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not coalesce(public.zella_platform_is_approver(v_actor), false) then raise exception 'OWNER_REQUIRED'; end if;
  if not public.zella_signup_fresh_code() then raise exception 'FRESH_CODE_REQUIRED'; end if;
  if p_decision is null or p_decision not in ('approve', 'changes_requested', 'decline') then raise exception 'INVALID_INPUT'; end if;
  select * into a from public.signup_applications where id = p_id for update;
  if a.id is null or a.submitted_at is null then raise exception 'NOT_FOUND'; end if;
  -- the same decision again (a second click, a second tab): nothing changes, nothing is sent or refunded twice
  if (p_decision = 'approve' and a.status in ('approved', 'live'))
     or (p_decision = 'decline' and a.status in ('declined', 'refunded'))
     or (p_decision = 'changes_requested' and a.status = 'changes_requested') then
    return jsonb_build_object('status', a.status, 'decision', a.decision, 'changed', false, 'refund', public.zella_signup_refund_state(a.id));
  end if;
  if a.status in ('approved', 'live', 'declined', 'refunded') then raise exception 'ALREADY_DECIDED'; end if;
  if a.status = 'changes_requested' and p_decision <> 'decline' then raise exception 'WAITING_FOR_CHANGES'; end if;
  if a.status not in ('submitted', 'changes_requested') then raise exception 'NOT_SUBMITTED'; end if;
  v_before := a.status;
  select name into v_name from public.businesses where id = a.business_id;
  select email into v_email from auth.users where id = a.user_id;

  if p_decision = 'approve' then
    if v_model is null then raise exception 'MODEL_REQUIRED'; end if;
    v_default := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');
    if v_model = 'default' then
      if v_default is null then raise exception 'MODEL_REQUIRED'; end if;   -- no platform default to fall back on
      v_model := null;
    else
      if not exists (select 1 from public.ai_model_choices where setting_key = 'voice_llm_model' and value = v_model) then raise exception 'NOT_IN_ALLOWED_LIST'; end if;
      if not coalesce((select e.passed from public.ai_model_eval_runs e where e.setting_key = 'voice_llm_model' and e.value = v_model
                        order by e.seq desc limit 1), false) then raise exception 'NEEDS_PASSING_EVAL'; end if;
    end if;
    if v_reason is not null and length(v_reason) > 1000 then raise exception 'REASON_TOO_LONG'; end if;
    if v_model is not null then
      insert into public.business_ai_models (business_id, model, reason, set_by, set_at)
      values (a.business_id, v_model, 'Chosen at signup approval', v_actor, now())
      on conflict (business_id) do update set model = excluded.model, reason = excluded.reason, set_by = excluded.set_by, set_at = excluded.set_at;
      perform public.zella_actor_audit(v_actor, 'business.ai_model_set', 'business', a.business_id, a.business_id,
        '{}'::jsonb, jsonb_build_object('model', v_model, 'reason', 'Chosen at signup approval'));
    end if;
    update public.signup_applications set status = 'approved', decision = 'approved', decision_reason = v_reason,
           decided_at = now(), decided_by = v_actor, updated_at = now() where id = a.id returning * into a;
    insert into public.signup_provision_jobs (application_id, business_id, steps, ai_model, approved_by)
    values (a.id, a.business_id, (select jsonb_agg(jsonb_build_object('key', k, 'state', case when k = 'two_step_offer' then 'optional' else 'waiting' end) order by o)
        from unnest(array['draft', 'number', 'receptionist', 'number_link', 'texting', 'automations', 'payment', 'welcome_email',
                          'go_live_checks', 'two_step_offer']) with ordinality t(k, o)), v_model, v_actor)
    on conflict (application_id) do nothing returning id into v_job;
    v_code := 'J1'; v_key := 'email:J1:' || a.id;
    v_subject := 'Your Zella Voice signup is approved';
    v_text := 'Good news: Zella Voice approved ' || coalesce(v_name, 'your business') || '. Ava is getting ready: we''re connecting your number and Ava now. We''ll tell you when Ava is live.';
  elsif p_decision = 'changes_requested' then
    -- picked from the server's list (D-338): codes only, each once, at least one; the note is optional
    if p_changes is null or jsonb_typeof(p_changes) <> 'array' or jsonb_array_length(p_changes) = 0 then raise exception 'CHANGES_REQUIRED'; end if;
    if exists (select 1 from jsonb_array_elements(p_changes) x where jsonb_typeof(x) <> 'string'
                  or not exists (select 1 from jsonb_array_elements(public.zella_signup_reasons() -> 'changes') c where c ->> 'code' = x #>> '{}'))
       or (select count(*) from jsonb_array_elements_text(p_changes)) <> (select count(distinct x) from jsonb_array_elements_text(p_changes) x) then
      raise exception 'INVALID_INPUT';
    end if;
    if v_reason is not null and length(v_reason) > 500 then raise exception 'NOTE_TOO_LONG'; end if;
    v_codes := p_changes;
    v_items := (select jsonb_agg(c order by o) from jsonb_array_elements(public.zella_signup_reasons() -> 'changes') with ordinality t(c, o)
                 where p_changes ? (c ->> 'code'));
    update public.signup_applications set status = 'changes_requested', decision = 'changes_requested', decision_reason = v_reason,
           changes_requested = jsonb_strip_nulls(jsonb_build_object('items', v_items, 'note', v_reason, 'message', v_reason, 'at', now())),
           decided_at = now(), decided_by = v_actor, updated_at = now() where id = a.id returning * into a;
    select string_agg('- ' || (x ->> 'words'), E'\n' order by o) into v_words from jsonb_array_elements(v_items) with ordinality t(x, o);
    v_code := 'J2'; v_key := 'email:J2:' || a.id || ':' || floor(extract(epoch from a.decided_at))::bigint;
    v_subject := 'Zella Voice needs a few changes';
    v_text := 'Zella Voice looked over ' || coalesce(v_name, 'your business') || E' and needs a few changes:\n' || v_words
      || coalesce(E'\n\n' || v_reason, '') || E'\n\nSign in to fix them, then send your signup back for review.';
  else
    -- one reason picked from the server's list (D-338); the note is optional, required for "other"
    select c into v_pick from jsonb_array_elements(public.zella_signup_reasons() -> 'decline') c
     where p_changes is not null and jsonb_typeof(p_changes) = 'object' and c ->> 'code' = p_changes ->> 'reason';
    if v_pick is null then raise exception 'REASON_REQUIRED'; end if;
    if v_reason is not null and length(v_reason) > 500 then raise exception 'NOTE_TOO_LONG'; end if;
    if (v_pick ->> 'note_required')::boolean and (v_reason is null or length(v_reason) < 10) then raise exception 'NOTE_REQUIRED'; end if;
    v_codes := jsonb_build_object('reason', v_pick ->> 'code');
    -- what the business reads: the reason's words, then the note ("Other" shows the note alone)
    v_reason := case when v_pick ->> 'code' = 'other' then v_reason else (v_pick ->> 'words') || coalesce(E'\n\n' || v_reason, '') end;
    update public.signup_applications set status = 'declined', decision = 'declined', decision_reason = v_reason,
           decided_at = now(), decided_by = v_actor, updated_at = now() where id = a.id returning * into a;
    -- the full refund: every payment of the sign-up, what it still has free, one refund per payment (its own key)
    for p in select * from public.payments
              where business_id = a.business_id and provider = 'stripe' and status = 'succeeded'
                and external_payment_id is not null and coalesce(amount_minor, 0) > 0 order by created_at for update loop
      v_free := p.amount_minor - public.zella_refund_reserved(p.id);
      continue when v_free <= 0;
      r := null;
      insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, reason, idempotency_key,
                                          requested_by, decided_by, decision_reason, decided_at)
      values (a.business_id, p.id, 'error', v_free, 'sending', 'Signup declined', 'signup_decline:' || p.id,
              v_actor, v_actor, left(v_reason, 500), now())
      on conflict (business_id, idempotency_key) do nothing returning * into r;
      continue when r.id is null;
      perform public.zella_billing_outbox_add(r.business_id, 'refund', 'refund:' || r.id, 'POST', '/v1/refunds',
        jsonb_build_object('payment_intent', p.external_payment_id, 'amount', r.amount_minor,
          'metadata', jsonb_build_object('refund_id', r.id, 'business_id', r.business_id)), 'refund', r.id);
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (r.business_id, v_actor, 'billing.refund_approved', 'billing_refund', r.id, jsonb_build_object('status', 'requested'),
              jsonb_build_object('status', r.status, 'amount_minor', r.amount_minor, 'reason', 'Signup declined'));
      v_refunds := v_refunds + 1; v_total := v_total + r.amount_minor;
    end loop;
    -- the subscription ends at once (nothing more is charged)
    for s in select * from public.subscriptions where business_id = a.business_id and provider = 'stripe'
              and external_subscription_id is not null and status not in ('cancelled', 'expired') for update loop
      perform public.zella_billing_outbox_add(a.business_id, 'cancel', 'signup_decline:' || s.id, 'DELETE',
        '/v1/subscriptions/' || s.external_subscription_id, '{}'::jsonb, 'subscription', s.id);
    end loop;
    -- nothing left to refund (earlier refunds already cover every payment, #928 review): settled here, as the trigger would
    update public.signup_applications sa set status = 'refunded', updated_at = now()
     where sa.business_id = a.business_id and sa.status = 'declined'
       and exists (select 1 from public.payments py where py.business_id = a.business_id and py.provider = 'stripe' and py.status = 'succeeded'
                     and py.external_payment_id is not null and coalesce(py.amount_minor, 0) > 0)
       and not exists (select 1 from public.payments py where py.business_id = a.business_id and py.provider = 'stripe' and py.status = 'succeeded'
                         and py.external_payment_id is not null and coalesce(py.amount_minor, 0) > 0
                         and (select coalesce(sum(rx.amount_minor), 0) from public.billing_refunds rx
                               where rx.payment_id = py.id and rx.status = 'processed') < py.amount_minor)
       and not exists (select 1 from public.billing_refunds rx where rx.business_id = a.business_id
                         and rx.idempotency_key like 'signup_decline:%' and rx.status not in ('processed', 'failed', 'rejected'));
    select * into a from public.signup_applications where id = a.id;
    v_total := coalesce((select sum(x.amount_minor) from public.billing_refunds x where x.business_id = a.business_id
                          and x.idempotency_key like 'signup_decline:%'), 0);
    v_code := 'J3'; v_key := 'email:J3:' || a.id;
    v_subject := 'About your Zella Voice signup';
    v_text := 'Zella Voice couldn''t approve ' || coalesce(v_name, 'your business') || E'.\n\n' || v_reason
      || case when v_total > 0 then E'\n\nWe started a full refund of $' || to_char(v_total / 100.0, 'FM999,999,990.00')
           || ', the setup fee included. It usually shows on your card in 5 to 10 business days.'
              when (public.zella_signup_refund_state(a.id) ->> 'amount_minor')::bigint > 0
           then case when a.status = 'refunded' then E'\n\nYour payments were already refunded in full, so nothing more is charged or refunded.'
                     else E'\n\nYour payments are already being refunded in full, so nothing more is charged.' end else '' end;
  end if;

  -- the applicant: in the app and by email (recorded; sent only while email_live is on)
  insert into public.notifications (business_id, user_id, type, title, message, action_url, metadata)
  values (a.business_id, a.user_id, 'signup_decision', v_subject, left(v_text, 1000), '/signup/status',
          jsonb_build_object('application_id', a.id, 'decision', a.decision));
  if v_email is not null then
    v_html := '<p>' || replace(public.zella_signup_html(v_text), E'\n', '<br>') || '</p>';
    perform public.zella_queue_platform_email(a.business_id, v_code, v_key, v_email, v_subject, v_html, v_text, true, a.user_id, '{}');
  end if;
  perform public.zella_resolve_platform_alerts('signup_submitted', a.business_id, a.id::text, a.decision);
  perform public.zella_actor_audit(v_actor, 'signup.' || a.decision, 'signup_application', a.id, a.business_id,
    jsonb_build_object('status', v_before),
    jsonb_strip_nulls(jsonb_build_object('status', a.status, 'reason', a.decision_reason, 'codes', v_codes, 'ai_model', v_model,
      'ai_model_default', case when p_decision = 'approve' then v_model is null end, 'job_id', v_job,
      'refunds', case when p_decision = 'decline' then v_refunds end, 'refund_minor', case when p_decision = 'decline' then v_total end,
      'fresh_code', true)));
  return jsonb_build_object('status', a.status, 'decision', a.decision, 'changed', true, 'job_id', v_job,
    'refund', public.zella_signup_refund_state(a.id));
end $$;

-- 7. a declined sign-up becomes refunded once everything it paid is refunded by processed refunds (its own and earlier
-- ones). An earlier refund the decline left alone (it reserved that part) that then fails or is rejected frees its
-- amount: the freed amount gets its own decline refund, one per failed refund (its key names the failed refund, so a
-- second worker or a repeated event never makes two), serialized on the payment row. A decline refund that fails is
-- never retried here (no loop): the Zella Voice owners get one urgent alert and the application stays declined until
-- processed refunds cover everything paid (#928 review).
create or replace function public.zella_signup_refund_settled_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; p public.payments; r public.billing_refunds; v_free bigint;
begin
  -- any refund of the business (its own or an earlier one) processed: refunded once every paid payment is refunded in
  -- full by processed refunds and none of its own is still on its way
  if new.status = 'processed' and old.status is distinct from 'processed' then
    update public.signup_applications sa set status = 'refunded', updated_at = now()
     where sa.business_id = new.business_id and sa.status = 'declined'
       and exists (select 1 from public.payments py where py.business_id = new.business_id and py.provider = 'stripe' and py.status = 'succeeded'
                     and py.external_payment_id is not null and coalesce(py.amount_minor, 0) > 0)
       and not exists (select 1 from public.payments py where py.business_id = new.business_id and py.provider = 'stripe' and py.status = 'succeeded'
                         and py.external_payment_id is not null and coalesce(py.amount_minor, 0) > 0
                         and (select coalesce(sum(rx.amount_minor), 0) from public.billing_refunds rx
                               where rx.payment_id = py.id and rx.status = 'processed') < py.amount_minor)
       and not exists (select 1 from public.billing_refunds rx where rx.business_id = new.business_id
                         and rx.idempotency_key like 'signup_decline:%' and rx.status not in ('processed', 'failed', 'rejected'));
  elsif new.status in ('failed', 'rejected') and old.status not in ('failed', 'rejected', 'processed') then
    select * into a from public.signup_applications where business_id = new.business_id and status = 'declined' for update;
    if a.id is null then return null; end if;
    if new.idempotency_key like 'signup_decline:%' then
      perform public.zella_platform_alert('signup_refund_failed', 'A declined signup''s refund failed',
        'A refund of $' || to_char(new.amount_minor / 100.0, 'FM999,999,990.00') || ' for a declined signup did not go through. Refund it again from Billing.',
        'urgent', new.business_id, 'signup_refund_failed:' || new.id);
      return null;
    end if;
    select * into p from public.payments where id = new.payment_id and business_id = new.business_id for update;
    if p.id is null or p.provider <> 'stripe' or p.external_payment_id is null or coalesce(p.amount_minor, 0) <= 0
       or p.status not in ('succeeded', 'refunded') then return null; end if;
    v_free := p.amount_minor - public.zella_refund_reserved(p.id);
    if v_free <= 0 then return null; end if;
    insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, reason, idempotency_key,
                                        requested_by, decided_by, decision_reason, decided_at)
    values (a.business_id, p.id, 'error', v_free, 'sending', 'Signup declined', 'signup_decline:' || p.id || ':after:' || new.id,
            a.decided_by, a.decided_by, left(a.decision_reason, 500), now())
    on conflict (business_id, idempotency_key) do nothing returning * into r;
    if r.id is null then return null; end if;
    perform public.zella_billing_outbox_add(r.business_id, 'refund', 'refund:' || r.id, 'POST', '/v1/refunds',
      jsonb_build_object('payment_intent', p.external_payment_id, 'amount', r.amount_minor,
        'metadata', jsonb_build_object('refund_id', r.id, 'business_id', r.business_id)), 'refund', r.id);
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (r.business_id, a.decided_by, 'billing.refund_approved', 'billing_refund', r.id, jsonb_build_object('status', 'requested'),
            jsonb_build_object('status', r.status, 'amount_minor', r.amount_minor, 'reason', 'Signup declined', 'replaces', new.id));
  end if;
  return null;
end $$;
drop trigger if exists zella_signup_refund_settled on public.billing_refunds;
create trigger zella_signup_refund_settled after update of status on public.billing_refunds
  for each row execute function public.zella_signup_refund_settled_trg();

-- 8. replaced (from sql/zella_signup_checklist.sql after D-339): the applicant's checklist answer keeps the changes
-- asked on the application (changes_requested, changes_message) and adds them at the top (changes: items and message),
-- and a decline's reason and refund on the Waiting screen
create or replace function public.zella_signup_checklist_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; v_on boolean;
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  v_on := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false);
  select * into a from public.signup_applications
   where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then
    -- the Waiting screen's answer once Zella Voice decides: the latest decision of the last 30 days (zella_signup_approval:
    -- a decline's reason and its refund too; never who decided or the review's notes)
    select * into a from public.signup_applications
     where user_id = auth.uid() and status in ('approved', 'live', 'declined', 'refunded') and updated_at > now() - interval '30 days'
     order by updated_at desc limit 1;
    return jsonb_build_object('available', v_on, 'application', null,
      'decided', case when a.id is null then null
                      when a.status in ('declined', 'refunded') then jsonb_build_object('status', a.status, 'reason', a.decision_reason,
                        'refund', public.zella_signup_refund_state(a.id))
                      else jsonb_build_object('status', a.status) end);
  end if;
  -- changes asked: what Zella Voice asked the owner to change, shown on the checklist and Waiting screens
  return jsonb_build_object('available', v_on, 'application', jsonb_build_object('id', a.id, 'status', a.status,
      'business_id', a.business_id, 'submitted_at', a.submitted_at,
      'changes_requested', case when a.status = 'changes_requested' then a.changes_requested end,
      'changes_message', case when a.status = 'changes_requested' then a.decision_reason end),
    'items', case when a.status in ('paid', 'checklist_done', 'changes_requested', 'submitted') then public.zella_signup_checklist_items(a) end,
    'changes', case when a.status = 'changes_requested' then jsonb_build_object('items', a.changes_requested -> 'items',
      'message', coalesce(a.changes_requested ->> 'message', a.decision_reason), 'at', a.changes_requested ->> 'at') end,
    'number_search_open', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false),
    'test_calls_open', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_live'), false),
    'review_minutes', 10);
end $$;

-- 9. replaced (from sql/zella_self_signup.sql after D-339): after payment the owner still edits the consent, business,
-- Teach Ava and voice steps until Submit (D-339); under review nothing changes; while Zella Voice asks for changes
-- (D-338) only the business, Teach Ava and receptionist steps named in the request reopen. The plan and review stay closed.
create or replace function public.zella_signup_gate(p_action text, p_need integer) returns public.signup_applications
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v_ip text;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'SELF_SIGNUP_OFF';
  end if;
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  -- per user: 30 actions a minute and 600 a day (one row per key and window, never a global counter)
  if not public.zella_rate_limit('signup:u:' || v_uid, 30, 60) or not public.zella_rate_limit('signup:ud:' || v_uid, 600, 86400) then
    raise exception 'RATE_LIMITED';
  end if;
  -- per IP, when the request carries one (PostgREST passes the headers): 300 a minute
  v_ip := nullif(btrim(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1)), '');
  if v_ip is not null and not public.zella_rate_limit('signup:ip:' || v_ip, 300, 60) then
    raise exception 'RATE_LIMITED';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_signup_user:' || v_uid::text, 0));
  select * into a from public.signup_applications
   where user_id = v_uid and status = any (public.zella_signup_open_states()) for update;
  if a.id is null then
    if p_need > 0 then raise exception 'NO_APPLICATION'; end if;
    return null;
  end if;
  -- under review: nothing changes until Zella Voice decides (or asks for changes)
  if a.status = 'submitted' and p_action not in ('start', 'status') then raise exception 'UNDER_REVIEW'; end if;
  -- changes asked (D-338): only the steps named in the request reopen
  if a.status = 'changes_requested' then
    if p_action in ('start', 'status') then return a; end if;
    if p_action in ('business', 'teach', 'voice')
       and exists (select 1 from jsonb_array_elements(case when jsonb_typeof(a.changes_requested -> 'items') = 'array'
                                                           then a.changes_requested -> 'items' else '[]'::jsonb end) x
                    where x ->> 'area' = p_action) then
      return a;
    end if;
    raise exception 'STEP_CLOSED';
  end if;
  -- after payment (owner, 21 Dec 2026, D-339): the owner may still edit the consent, business, Teach Ava and voice
  -- steps until approval; the plan and the review are paid for and stay closed (plan changes go through Billing)
  if a.status in ('paid', 'checklist_done') then
    if p_action in ('start', 'status', 'consent', 'business', 'teach', 'voice') then return a; end if;
    raise exception 'STEP_CLOSED';
  end if;
  if p_need > 0 and coalesce(public.zella_signup_rank(a.status), 0) < p_need then
    raise exception 'STEP_NOT_READY';
  end if;
  return a;
end $$;

-- 10. replaced (from sql/zella_signup_checklist.sql after D-339): while changes are asked, a checklist row reopens only
-- when its area was asked (D-338, the #928 review): the ID photo for an "id" item, the phone for a "phone" item, the
-- test call for a Teach Ava or receptionist item (what Ava says changed); notifications are never a reason, so they stay
-- as they are. Submit and the status stay open so the owner can send it back.
create or replace function public.zella_signup_checklist_gate(p_action text) returns public.signup_applications
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v_areas text[];
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'SELF_SIGNUP_OFF';
  end if;
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_rate_limit('signup:u:' || v_uid, 30, 60) or not public.zella_rate_limit('signup:ud:' || v_uid, 600, 86400) then
    raise exception 'RATE_LIMITED';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_signup_user:' || v_uid::text, 0));
  select * into a from public.signup_applications
   where user_id = v_uid and status = any (public.zella_signup_open_states()) for update;
  if a.id is null then raise exception 'NO_APPLICATION'; end if;
  if a.status = 'submitted' then raise exception 'ALREADY_SUBMITTED'; end if;
  if a.status not in ('paid', 'checklist_done', 'changes_requested') then raise exception 'STEP_NOT_READY'; end if;
  if a.status = 'changes_requested' and p_action is distinct from 'submit' then
    v_areas := case p_action when 'identity_upload' then array['id'] when 'number' then array['phone']
                             when 'test_call' then array['teach', 'voice'] else '{}'::text[] end;
    if not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(a.changes_requested -> 'items') = 'array'
                                                          then a.changes_requested -> 'items' else '[]'::jsonb end) x
                    where x ->> 'area' = any (v_areas)) then
      raise exception 'STEP_CLOSED';
    end if;
  end if;
  return a;
end $$;

-- grants: the admin's three functions for signed in users (each checks the caller); everything else server only
do $$
declare f text;
begin
  foreach f in array array['zella_signup_reasons()', 'zella_signup_fresh_code()', 'zella_signup_mask_email(text)', 'zella_signup_html(text)',
      'zella_signup_risk_words(jsonb)', 'zella_signup_refund_state(uuid)', 'zella_admin_signup_row(public.signup_applications)',
      'zella_admin_signup_list(text,text,integer)', 'zella_admin_signup_get(uuid)', 'zella_admin_signup_decide(uuid,text,text,jsonb,text)',
      'zella_signup_refund_settled_trg()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_admin_signup_list(text,text,integer)', 'zella_admin_signup_get(uuid)',
      'zella_admin_signup_decide(uuid,text,text,jsonb,text)'] loop
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- after: every function is this file's version
do $$
declare f record;
  mine constant jsonb := '{
    "public.zella_signup_reasons()": "3b50109c9f75ac974e2df8e6bfc7d1ff",
    "public.zella_signup_fresh_code()": "b904baf0bd9085d361291e0ed67e3e55",
    "public.zella_signup_mask_email(text)": "669d412a6304516a3fb750955f1e7e32",
    "public.zella_signup_html(text)": "afcdb7826c85e5e53c2537fe7487b3d4",
    "public.zella_signup_risk_words(jsonb)": "d042f1c0fff93b0d24fb2bd93498cbc1",
    "public.zella_signup_refund_state(uuid)": "2fa218769d1aae2da12016d6bfe33067",
    "public.zella_admin_signup_row(public.signup_applications)": "53161c6eb2b1b38d6f1a36ef7e2573f1",
    "public.zella_admin_signup_list(text,text,integer)": "00ab27694c21da0bb450cca0e07a1dc3",
    "public.zella_admin_signup_get(uuid)": "87e50d47bbfd5b028ce9e99a872c970d",
    "public.zella_admin_signup_decide(uuid,text,text,jsonb,text)": "893dd55539685aed1df4195811ebbcef",
    "public.zella_signup_refund_settled_trg()": "3b3bb571c66afcffd6389ab1e0c7b034",
    "public.zella_signup_checklist_status()": "539063eb78fdbeb76d20dfa0edc12f13",
    "public.zella_signup_gate(text,integer)": "6961ee2f725ea82c55b91b5e02946598",
    "public.zella_signup_checklist_gate(text)": "12ae65f90bfbdac4cc18e35f2e065ffd"
  }';
begin
  for f in select key, value from jsonb_each_text(mine) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
  end loop;
end $$;
commit;
