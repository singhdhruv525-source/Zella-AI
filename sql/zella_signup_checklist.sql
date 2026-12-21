-- Zella Voice: self sign-up on the web, part 4 (the checklist after payment): ARCHITECTURE §10.21 step 9 and
-- §10.21.13 build step 4 (D-320, D-321, D-332, D-334, D-337). Rules NN-3 (live switches: self_signup_live,
-- number_orders_enabled, setup_test_calls_live), TEN-2 (one tenant's data only), PRV-6.
-- Purpose: after a paid sign-up, the applicant finishes four things before Zella Voice reviews the business:
--   1. a photo of a government ID, uploaded privately (the owner-onboarding edge function's upload path, the private
--      business-documents bucket, business_verification_documents) and checked by hand on the admin Verification desk;
--   2. the phone choice: a new local number (only the area code is kept now; nothing is bought until a Zella Voice
--      owner approves, D-320) or keeping their own number by forwarding (the number is stored server only, never shown
--      unmasked to admins; moving the number in comes later, D-332);
--   3. the notifications they want (kept with the application and copied to their preferences at approval);
--   4. one test call of up to 2 minutes, recommended, not required: only the request is recorded here, behind
--      setup_test_calls_live (off); placing the call itself is a later part.
-- Then Submit: the server checks the required items (ID uploaded, phone chosen, notifications saved), moves the
-- application to submitted and alerts the Zella Voice owners at once (a platform alert, so the in-app notice and the
-- admin alert email, which is sent only while email_live is on).
-- What it adds:
--   - signup_applications.reserved_area_code, .forward_number_e164, .forward_carrier (server only columns);
--   - zella_signup_checklist_gate(action): the one door for these steps (the switch, a signed in user, the per user
--     limits and lock, the caller's own application in paid, checklist_done or changes_requested);
--   - zella_signup_checklist_items(application): each item's state, from the server only;
--   - zella_signup_checklist_advance(application): paid <-> checklist_done as the required items are done;
--   - for the signed in applicant: zella_signup_checklist_status(), zella_signup_identity_upload_check(business, kind),
--     zella_signup_number_reserve(choice, details), zella_signup_notifications_save(prefs),
--     zella_signup_test_call_request(phone), zella_signup_submit();
--   - server only: zella_signup_identity_document_add(...) (from the owner-onboarding edge function).
-- Replaces no existing function. Version guard (DB-3): every function this file owns is absent or exactly this file's
-- version, the new columns absent or this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed only,
-- under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_self_signup.sql and sql/zella_signup_checkout.sql.
-- Verify: tests/signup_checklist/run.sh (isolated database only). Rollback: sql/rollback/zella_signup_checklist_rollback.sql.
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
    "public.zella_signup_checklist_gate(text)": "76a3dec751fb1bf0bba5fc362f79922a",
    "public.zella_signup_checklist_items(public.signup_applications)": "e7557dcaa71f93a3d4602a8d434617df",
    "public.zella_signup_checklist_advance(uuid)": "9945690a7df81b3ae6cb3fcc225155e8",
    "public.zella_signup_checklist_status()": "266e39bdea3fe54e5f9d3ba008fbdb1b",
    "public.zella_signup_identity_upload_check(uuid,text)": "c755455cb6d0884bb593d44821ad580e",
    "public.zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer)": "f3c30c4cd2c2beeafcacaabd263c9f85",
    "public.zella_signup_number_reserve(text,jsonb)": "c97e822440380176e08c64ac67bddd65",
    "public.zella_signup_notifications_save(jsonb)": "be21b9999fb63ccab7b8289d7b19b9b4",
    "public.zella_signup_test_call_request()": "cd3ced3f45c760f7fa86086dfd57acd3",
    "public.zella_signup_submit()": "19364814a1c23863e7eb34192d0d2e0b"
  }';
begin
  foreach d in array array['public.zella_signup_rank(text)', 'public.zella_signup_open_states()',
      'public.zella_signup_audit(public.signup_applications,text,jsonb)', 'public.zella_signup_norm_phone(text)',
      'public.zella_rate_limit(text,integer,integer)', 'public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)',
      'public.zella_signup_checkout_status()'] loop
    if to_regprocedure(d) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_self_signup.sql and sql/zella_signup_checkout.sql first)', d;
    end if;
  end loop;
  if to_regclass('public.signup_applications') is null or to_regclass('public.business_verification_documents') is null then
    raise exception 'VERSION_MISMATCH: signup_applications or business_verification_documents is missing';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  -- the new columns: absent, or added by this file (then this file's functions are there too)
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'signup_applications'
              and column_name in ('reserved_area_code', 'forward_number_e164', 'forward_carrier'))
     and to_regprocedure('public.zella_signup_submit()') is null then
    raise exception 'VERSION_MISMATCH: a checklist column exists before this file';
  end if;
end $$;

-- 1. server only columns: the area code asked for, and the business's own number when it is kept by forwarding
alter table public.signup_applications add column if not exists reserved_area_code text
  check (reserved_area_code is null or reserved_area_code ~ '^[2-9][0-9]{2}$');
alter table public.signup_applications add column if not exists forward_number_e164 text
  check (forward_number_e164 is null or forward_number_e164 ~ '^\+1[2-9][0-9]{9}$');
alter table public.signup_applications add column if not exists forward_carrier text
  check (forward_carrier is null or forward_carrier in ('verizon', 'att', 'tmobile', 'other'));
-- (app users never get these: the column grants of sql/zella_self_signup.sql list the readable columns)

-- 2. the door for the checklist steps
create or replace function public.zella_signup_checklist_gate(p_action text) returns public.signup_applications
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications;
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
  return a;
end $$;

-- 3. each item's state, from the server only
create or replace function public.zella_signup_checklist_items(a public.signup_applications) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d record; v_id text; c jsonb := coalesce(a.draft -> 'checklist', '{}'::jsonb); v_phone text;
begin
  select status, review_note into d from public.business_verification_documents
   where business_id = a.business_id and kind = 'owner_identity' and status <> 'replaced'
   order by created_at desc limit 1;
  v_id := case d.status when 'verified' then 'done' when 'pending_review' then 'in_review' when 'rejected' then 'needs_new' else 'todo' end;
  v_phone := case when a.phone_choice = 'new' and a.reserved_area_code is not null then 'done'
                  when a.phone_choice = 'keep' and a.forward_number_e164 is not null then 'done' else 'todo' end;
  return jsonb_build_object(
    'id', jsonb_build_object('state', v_id, 'note', case when d.status = 'rejected' then d.review_note end),
    'phone', jsonb_build_object('state', v_phone, 'choice', a.phone_choice, 'area_code', a.reserved_area_code,
      'number_masked', case when a.forward_number_e164 is not null then '•••' || right(a.forward_number_e164, 4) end,
      'carrier', a.forward_carrier, 'forward_when', c #>> '{phone,forward_when}'),
    'notifications', jsonb_build_object('state', case when c ? 'notifications' then 'done' else 'todo' end,
      'prefs', c -> 'notifications'),
    'test_call', jsonb_build_object('state', coalesce(c #>> '{test_call,state}', 'todo'), 'requested_at', a.test_call_at,
      'max_seconds', 120),
    'ready', v_id in ('in_review', 'done') and v_phone = 'done' and c ? 'notifications');
end $$;

-- 4. paid <-> checklist_done as the required items are done (never past submitted)
create or replace function public.zella_signup_checklist_advance(p_app uuid) returns text
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_ready boolean;
begin
  select * into a from public.signup_applications where id = p_app for update;
  if a.id is null or a.status not in ('paid', 'checklist_done') then return a.status; end if;
  v_ready := (public.zella_signup_checklist_items(a) ->> 'ready')::boolean;
  if v_ready and a.status = 'paid' then
    update public.signup_applications set status = 'checklist_done', updated_at = now() where id = a.id;
    return 'checklist_done';
  elsif not v_ready and a.status = 'checklist_done' then
    update public.signup_applications set status = 'paid', updated_at = now() where id = a.id;
    return 'paid';
  end if;
  return a.status;
end $$;

-- 5. the applicant's checklist (readable while the switch is off: it answers available false)
create or replace function public.zella_signup_checklist_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; v_on boolean;
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  v_on := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false);
  select * into a from public.signup_applications
   where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then
    -- the Waiting screen's answer once Zella Voice decides: the latest decision of the last 30 days, its status only
    select * into a from public.signup_applications
     where user_id = auth.uid() and status in ('approved', 'live', 'declined', 'refunded') and updated_at > now() - interval '30 days'
     order by updated_at desc limit 1;
    return jsonb_build_object('available', v_on, 'application', null,
      'decided', case when a.id is not null then jsonb_build_object('status', a.status) end);
  end if;
  -- changes asked: what Zella Voice asked the owner to change, shown on the checklist and Waiting screens
  return jsonb_build_object('available', v_on, 'application', jsonb_build_object('id', a.id, 'status', a.status,
      'business_id', a.business_id, 'submitted_at', a.submitted_at,
      'changes_requested', case when a.status = 'changes_requested' then a.changes_requested end,
      'changes_message', case when a.status = 'changes_requested' then a.decision_reason end),
    'items', case when a.status in ('paid', 'checklist_done', 'changes_requested', 'submitted') then public.zella_signup_checklist_items(a) end,
    'number_search_open', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false),
    'test_calls_open', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_live'), false),
    'review_minutes', 10);
end $$;

-- 6. the ID photo: may this applicant upload now (asked with their own session by the owner-onboarding function)?
create or replace function public.zella_signup_identity_upload_check(p_business_id uuid, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_state text;
begin
  a := public.zella_signup_checklist_gate('identity_upload');
  if p_kind is distinct from 'owner_identity' then raise exception 'INVALID_INPUT'; end if;
  if p_business_id is distinct from a.business_id then raise exception 'NOT_ALLOWED'; end if;   -- never another tenant's
  if not public.zella_rate_limit('signup:idup:' || a.user_id, 10, 86400) then raise exception 'RATE_LIMITED'; end if;
  v_state := public.zella_signup_checklist_items(a) #>> '{id,state}';
  if v_state = 'done' then raise exception 'UPLOAD_NOT_ALLOWED'; end if;   -- already verified
  return jsonb_build_object('ok', true, 'user_id', a.user_id);
end $$;

-- 7. server only: record the uploaded ID photo (the edge function has checked the file's size, type and first bytes)
create or replace function public.zella_signup_identity_document_add(p_business_id uuid, p_user uuid, p_kind text, p_path text,
  p_file_name text, p_mime text, p_size integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; d record;
begin
  select * into a from public.signup_applications
   where user_id = p_user and business_id = p_business_id and status in ('paid', 'checklist_done', 'changes_requested') for update;
  if a.id is null then raise exception 'NOT_ALLOWED'; end if;
  if p_kind is distinct from 'owner_identity'
     or p_path is null or p_path !~ ('^' || p_business_id::text || '/owner_identity/[0-9a-f-]{36}\.(pdf|jpg|png|webp|heic)$')
     or p_mime is null or p_mime not in ('application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic')
     or p_size is null or p_size not between 1 and 10485760
     or p_file_name is null or length(p_file_name) not between 1 and 200 then
    raise exception 'INVALID_INPUT';
  end if;
  if exists (select 1 from public.business_verification_documents where file_path = p_path) then raise exception 'INVALID_INPUT'; end if;
  if exists (select 1 from public.business_verification_documents where business_id = p_business_id and kind = 'owner_identity' and status = 'verified') then
    raise exception 'UPLOAD_NOT_ALLOWED';
  end if;
  update public.business_verification_documents set status = 'replaced', updated_at = now()
   where business_id = p_business_id and kind = 'owner_identity' and status <> 'replaced';
  insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, uploaded_by)
  values (p_business_id, 'owner_identity', p_path, p_file_name, p_mime, p_size, p_user)
  returning id, status, created_at into d;
  perform public.zella_signup_audit(a, 'identity_uploaded', jsonb_build_object('document_id', d.id, 'file_name', p_file_name));
  perform public.zella_signup_checklist_advance(a.id);
  select * into a from public.signup_applications where id = a.id;
  return jsonb_build_object('document', jsonb_build_object('status', d.status, 'uploaded_at', d.created_at),
                            'items', public.zella_signup_checklist_items(a), 'status', a.status);
end $$;

-- 8. the phone choice: a new local number (the area code only; bought at approval, D-320) or the own number by forwarding
create or replace function public.zella_signup_number_reserve(p_choice text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_area text; v_num text; v_carrier text; v_when text;
begin
  a := public.zella_signup_checklist_gate('number');
  if p is null or jsonb_typeof(p) <> 'object' or pg_column_size(p) > 2048 then raise exception 'TOO_LARGE'; end if;
  if p_choice = 'new' then
    v_area := btrim(coalesce(p ->> 'area_code', ''));
    if v_area !~ '^[2-9][0-9]{2}$' then raise exception 'BAD_AREA_CODE'; end if;
    update public.signup_applications set phone_choice = 'new', reserved_area_code = v_area, reserved_number_masked = null,
           forward_number_e164 = null, forward_carrier = null, draft = draft #- '{checklist,phone}', updated_at = now()
     where id = a.id;
  elsif p_choice = 'keep' then
    -- keep_number: the phone company or the forwarding choice changes and the number stored before stays (the
    -- applicant never gets it back, so they can't send it again); a typed number always replaces it
    if coalesce(p ->> 'keep_number', '') = 'true' and btrim(coalesce(p ->> 'number', '')) = ''
       and a.phone_choice = 'keep' and a.forward_number_e164 is not null then
      v_num := a.forward_number_e164;
    else
      v_num := public.zella_signup_norm_phone(p ->> 'number');   -- the last 10 digits
      if v_num is null or v_num !~ '^[2-9][0-9]{9}$' then raise exception 'BAD_PHONE'; end if;
      v_num := '+1' || v_num;
    end if;
    v_carrier := coalesce(p ->> 'carrier', 'other');
    if v_carrier not in ('verizon', 'att', 'tmobile', 'other') then raise exception 'BAD_CARRIER'; end if;
    v_when := coalesce(p ->> 'forward_when', 'always');
    if v_when not in ('always', 'no_answer', 'busy_or_no_answer') then raise exception 'BAD_FORWARD_WHEN'; end if;
    update public.signup_applications set phone_choice = 'keep', forward_number_e164 = v_num, forward_carrier = v_carrier,
           reserved_area_code = null, reserved_number_masked = null,
           draft = jsonb_set(draft, '{checklist}', coalesce(draft -> 'checklist', '{}'::jsonb)
                     || jsonb_build_object('phone', jsonb_build_object('forward_when', v_when))), updated_at = now()
     where id = a.id;
  else
    raise exception 'BAD_CHOICE';
  end if;
  perform public.zella_signup_audit(a, 'phone_chosen', jsonb_build_object('choice', p_choice));   -- never the number itself
  perform public.zella_signup_checklist_advance(a.id);
  select * into a from public.signup_applications where id = a.id;
  return jsonb_build_object('items', public.zella_signup_checklist_items(a), 'status', a.status);
end $$;

-- 9. notifications: where and which (texts later); kept with the application, copied to the preferences at approval
create or replace function public.zella_signup_notifications_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_events text[]; v_bad text; v_email boolean; v_app boolean;
  allowed constant text[] := array['new_call', 'missed_call', 'new_booking', 'new_message', 'urgent_call', 'daily_summary'];
begin
  a := public.zella_signup_checklist_gate('notifications');
  if p is null or jsonb_typeof(p) <> 'object' or pg_column_size(p) > 2048 then raise exception 'TOO_LARGE'; end if;
  if coalesce((p ->> 'texts')::boolean, false) then raise exception 'TEXTS_NOT_AVAILABLE'; end if;   -- coming soon
  v_email := coalesce((p ->> 'email')::boolean, false); v_app := coalesce((p ->> 'app')::boolean, false);
  if not (v_email or v_app) then raise exception 'CHANNEL_REQUIRED'; end if;
  if jsonb_typeof(p -> 'events') is distinct from 'array' then raise exception 'EVENTS_REQUIRED'; end if;
  select array_agg(distinct e order by e) into v_events from jsonb_array_elements_text(p -> 'events') e;
  if coalesce(cardinality(v_events), 0) = 0 then raise exception 'EVENTS_REQUIRED'; end if;
  select e into v_bad from unnest(v_events) e where not (e = any (allowed)) limit 1;
  if v_bad is not null then raise exception 'BAD_EVENT'; end if;
  update public.signup_applications
     set draft = jsonb_set(draft, '{checklist}', coalesce(draft -> 'checklist', '{}'::jsonb)
                   || jsonb_build_object('notifications', jsonb_build_object('email', v_email, 'app', v_app, 'texts', false,
                        'events', to_jsonb(v_events)))), updated_at = now()
   where id = a.id;
  perform public.zella_signup_audit(a, 'notifications_saved', jsonb_build_object('events', to_jsonb(v_events)));
  perform public.zella_signup_checklist_advance(a.id);
  select * into a from public.signup_applications where id = a.id;
  return jsonb_build_object('items', public.zella_signup_checklist_items(a), 'status', a.status);
end $$;

-- 10. one test call of up to 2 minutes, recommended: the request only, behind setup_test_calls_live (3 a day)
-- the OWNER calls Ava from their own phone (owner, 21 Dec 2026; ARCHITECTURE §10.21 step 10): no owner number is asked
-- for or stored; this records the intent only, until the test line is connected
create or replace function public.zella_signup_test_call_request() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications;
begin
  a := public.zella_signup_checklist_gate('test_call');
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_live'), false) then
    raise exception 'TEST_CALLS_OFF';
  end if;
  if not public.zella_rate_limit('signup:testcall:' || a.user_id, 3, 86400) then raise exception 'TEST_CALL_LIMIT'; end if;
  update public.signup_applications
     set test_call_at = now(),
         draft = jsonb_set(draft, '{checklist}', coalesce(draft -> 'checklist', '{}'::jsonb)
                   || jsonb_build_object('test_call', jsonb_build_object('state', 'requested', 'max_seconds', 120,
                        'requested_at', now()))), updated_at = now()
   where id = a.id;
  perform public.zella_signup_audit(a, 'test_call_requested', '{}'::jsonb);
  select * into a from public.signup_applications where id = a.id;
  return jsonb_build_object('items', public.zella_signup_checklist_items(a), 'status', a.status);
end $$;

-- 11. Submit: the required items done, then submitted, and the Zella Voice owners alerted at once
create or replace function public.zella_signup_submit() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v jsonb; v_missing text[] := '{}'; v_name text;
begin
  a := public.zella_signup_checklist_gate('submit');
  v := public.zella_signup_checklist_items(a);
  if (v #>> '{id,state}') not in ('in_review', 'done') then v_missing := v_missing || 'id'::text; end if;
  if (v #>> '{phone,state}') <> 'done' then v_missing := v_missing || 'phone'::text; end if;
  if (v #>> '{notifications,state}') <> 'done' then v_missing := v_missing || 'notifications'::text; end if;
  if cardinality(v_missing) > 0 then raise exception 'CHECKLIST_INCOMPLETE: %', array_to_string(v_missing, ','); end if;
  update public.signup_applications set status = 'submitted', submitted_at = now(), updated_at = now() where id = a.id;
  select name into v_name from public.businesses where id = a.business_id;
  perform public.zella_platform_alert('signup_submitted', 'A new signup is ready for review',
    coalesce(v_name, 'A business') || ' finished its checklist. Review it in New signups.', 'warning',
    a.business_id, a.id::text, jsonb_build_object('application_id', a.id, 'test_call', v #>> '{test_call,state}'));
  perform public.zella_signup_audit(a, 'submitted', jsonb_build_object('test_call', v #>> '{test_call,state}'));
  return jsonb_build_object('status', 'submitted', 'review_minutes', 10);
end $$;

-- grants: the applicant functions for signed in users only; everything else server only
do $$
declare f text;
begin
  foreach f in array array['zella_signup_checklist_gate(text)', 'zella_signup_checklist_items(public.signup_applications)',
      'zella_signup_checklist_advance(uuid)', 'zella_signup_checklist_status()', 'zella_signup_identity_upload_check(uuid,text)',
      'zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer)', 'zella_signup_number_reserve(text,jsonb)',
      'zella_signup_notifications_save(jsonb)', 'zella_signup_test_call_request()', 'zella_signup_submit()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_signup_checklist_status()', 'zella_signup_identity_upload_check(uuid,text)',
      'zella_signup_number_reserve(text,jsonb)', 'zella_signup_notifications_save(jsonb)', 'zella_signup_test_call_request()',
      'zella_signup_submit()'] loop
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- after: every function is this file's version
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_checklist_gate(text)": "76a3dec751fb1bf0bba5fc362f79922a",
    "public.zella_signup_checklist_items(public.signup_applications)": "e7557dcaa71f93a3d4602a8d434617df",
    "public.zella_signup_checklist_advance(uuid)": "9945690a7df81b3ae6cb3fcc225155e8",
    "public.zella_signup_checklist_status()": "266e39bdea3fe54e5f9d3ba008fbdb1b",
    "public.zella_signup_identity_upload_check(uuid,text)": "c755455cb6d0884bb593d44821ad580e",
    "public.zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer)": "f3c30c4cd2c2beeafcacaabd263c9f85",
    "public.zella_signup_number_reserve(text,jsonb)": "c97e822440380176e08c64ac67bddd65",
    "public.zella_signup_notifications_save(jsonb)": "be21b9999fb63ccab7b8289d7b19b9b4",
    "public.zella_signup_test_call_request()": "cd3ced3f45c760f7fa86086dfd57acd3",
    "public.zella_signup_submit()": "19364814a1c23863e7eb34192d0d2e0b"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
  end loop;
end $$;
commit;
