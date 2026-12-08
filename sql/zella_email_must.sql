-- Zella Voice: the Must emails of the email review (2 Dec 2026, M1 to M27) and usage emails at 80% and 100% for texts
-- and emails (owner decision MA4, BIL-5). Every email is one intent in the one email queue (billing_email_intents,
-- sql/zella_email_intents_one_queue.sql), written in the same transaction as its event, one key per event (AUT-3), to
-- people of that business only (TEN-7), rendered strictly by the shared catalogue (_shared/businessEmails.js) and held in
-- the platform outbox while email_live is off (NN-3, ARC-8). Dates are written on the business's own clock in American
-- style with the zone named (AA21, AA27). No customer or caller data in any of them (COM-5, PRV-3).
-- Purpose:
--   1. The queue takes the codes M1 to M27 and U1 to U4; a named person may also be an invitation of the same business
--      ({"invitation_id": ...}, M27), resolved by the claim from that business's invitations only.
--   2. Helpers: zella_business_email (the one call point every Must email uses, also for the events whose own function
--      doesn't exist yet), zella_email_people (active members of one business by role), zella_email_person (a person in
--      words: "Morgan Hale, owner", or "Zella Voice" for platform staff and the server), zella_email_number_words
--      (a number as its last 4 digits).
--   3. Triggers, each in the event's own transaction, never failing it (a failure raises a platform alert):
--      M2 and M3  message only on and off (business_message_only insert and delete)
--      M4 and M5  suspended by Zella Voice and lifted (businesses.suspended_at, other than for payment, which is D8 and
--                 D9, or the account deletion freeze)
--      M15        someone made an owner or admin (business_members), to the owners and that person
--      M16        a whole business export starts (business_export_jobs approved to running)
--      M17        a privacy request 21 days old, 28 days old, and overdue (data_rights_requests; an hourly sweep)
--      M21        texts or emails at 105%: the reminder reserve is used up too (allowance_buckets, buffer)
--      M24        Zella Voice changes the receptionist's languages or greeting (business_languages, by a non member), and
--                 the voice changes, by anyone (business_voice) or through the platform default it inherits
--                 (voice_tts_voice_id), named by display name only (AI-19)
--      M25        the fallback or transfer number changes, by anyone (ai_agent_configs.escalation_rules)
--      M27        an invitation expires (business_invitations), to the invited address
--      U1 to U4   texts and emails at 80% and 100% (zella_billing_usage_email_trg, replaced; minutes unchanged)
--   4. zella_location_when (replaced): American order ("Jan 15, 2027 at 9:00 AM, Chicago time"), the zone named by its
--      last part ("America/Indiana/Indianapolis" is "Indianapolis time"), and an unknown zone gives no date at all (the
--      email is held) instead of New York time.
--   5. zella_billing_email_claim (replaced): resolves invitation people and adds the footer's postal address once the
--      setting legal_postal_address is set (AA30); every other value as before.
-- Already wired elsewhere (built, not applied): M7 is P16, M19 is E14, M20 is E15 and M26 is D5 without a fallback
-- (sql/zella_billing_email_fixes.sql). Waiting for their event's own function (template and call point ready, nothing
-- calls them yet): M1 (no read only stage exists), M6 (emergency acknowledgement, claude/aiphone-backend), M8 (number
-- moves, claude/aiphone-backend), M9, M10 and M11 (texting registration and pauses: no table yet), M12 (ownership
-- transfer), M13 (support access), M14 (impersonation), M22 and M23 (industry updates and safety lines).
-- Who can do what after it: nothing new for signed in users. Every new function is server only (revoked from public,
-- anon and authenticated); the triggers run as the definer.
-- Dependencies (also sql/zella_business_voice.sql and sql/zella_cartesia_voices.sql, live): sql/zella_email_intents_one_queue.sql, sql/zella_billing_email_fixes.sql, sql/zella_location_emails.sql,
-- sql/zella_live_switches.sql (built, not applied); sql/zella_billing_allowances.sql, sql/zella_business_export.sql (live).
-- Version guard (DB-3): each replaced function must be the version this file was written against (archived first) or
-- this file's; each new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/email_system/run.sh, web/tests/emailLayout.test.mjs, _shared/billingEmails_test.ts.
-- Rollback: sql/rollback/zella_email_must_rollback.sql (exact; refused once a Must or usage email is in the queue).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses, business_members, platform_settings and ai_agent_configs carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_billing_email_claim(integer)": ["35e78a1eb480b1b820a4a96a829fdbb8", "70baac4dfaf5934d691db079e82bcb08"],
    "public.zella_billing_usage_email_trg()": ["e7b79085e5a2c83f7079b4b31757cc0e", "db3070b256f56b76628f714a52f79b95"],
    "public.zella_location_when(timestamp with time zone,text)": ["989aa29e2ea0ef22a37c243d143f20f8", "3d138356ed9eddf2da61cc8caa498171"]
  }';
  owned constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": "f9d61af903511d6b1ba281d578fde579",
    "public.zella_email_call_route_trg()": "109088e00f5ee79a96f92d1eba7e9214",
    "public.zella_email_default_voice()": "1e39de956c94c595c33eae826584301a",
    "public.zella_email_default_voice_trg()": "7d94a29cd7f5bdc441a77c13bb04236f",
    "public.zella_email_export_trg()": "5adfddb0f99bc84787294f3e2acc15d2",
    "public.zella_email_failed(uuid,text)": "aaf2be8ae5ee650766ba380a3bfd5d1a",
    "public.zella_email_invitation_trg()": "78f3fd8fa2bcab490a2c287dc0a73e6f",
    "public.zella_email_language_words(text,text[])": "0ca6f8094ddd96d0c9ab781bf20f5643",
    "public.zella_email_languages_trg()": "7e9333ec383952727aab024bc6944c60",
    "public.zella_email_message_only_trg()": "4b6fc4b408c41045500f986abdcebdd9",
    "public.zella_email_number_words(text)": "5497ab89c4f02f7bb38d71870f61678d",
    "public.zella_email_people(uuid,text[],uuid)": "f9585a8782e2d3c79a52c91cc8171369",
    "public.zella_email_person(uuid,uuid)": "1389000654134a53a974a1b178cb5c86",
    "public.zella_email_privacy_due_sweep()": "9a1b28ba0c8783e17ce834c3166e86e3",
    "public.zella_email_reserve_trg()": "72780db58b69622db6d67c1eaaa01103",
    "public.zella_email_role_trg()": "6dee1617ab1a9aaf24ad2062c7f80f31",
    "public.zella_email_suspension_trg()": "b3850e20d65ec7b418300c8a44551d41",
    "public.zella_email_voice_name(text)": "68c0c678f54bf78cfcbc02e20c45f5e7",
    "public.zella_email_voice_trg()": "fa29fa89bb7bd4b9c1691087907916ce"
  }';
begin
  if to_regclass('public.business_message_only') is null or to_regprocedure('public.zella_business_time_text(uuid,timestamp with time zone,boolean)') is null
     or to_regprocedure('public.zella_location_email_order_declined_trg()') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'billing_email_intents' and column_name = 'people') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql, sql/zella_location_number_billing.sql, sql/zella_email_intents_one_queue.sql and sql/zella_billing_email_fixes.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_email_must', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The queue takes the Must and usage codes; an invitation of the same business can be a named person
-- ---------------------------------------------------------------------------------------------------------------
alter table public.billing_email_intents drop constraint if exists billing_email_intents_code_check;
alter table public.billing_email_intents add constraint billing_email_intents_code_check check (code ~ '^([A-I][0-9]{1,2}|P[0-9]{1,2}|S7|M[0-9]{1,2}|U[1-4])$');
alter table public.billing_email_intents drop constraint if exists billing_email_intents_dedupe_key_check;
alter table public.billing_email_intents add constraint billing_email_intents_dedupe_key_check check (dedupe_key ~ '^email:([A-I][0-9]{1,2}|P[0-9]{1,2}|S7|M[0-9]{1,2}|U[1-4]):' and length(dedupe_key) <= 250);

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Helpers
-- ---------------------------------------------------------------------------------------------------------------
-- the active members of one business with one of these roles, plus one more of its members (the person a change is
-- about), as named people: [{"user_id": ...}]. Never anyone from another business (TEN-7).
create or replace function public.zella_email_people(p_business uuid, p_roles text[], p_also uuid default null)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('user_id', m.user_id) order by m.user_id), '[]'::jsonb)
    from (select distinct m.user_id from public.business_members m
           where m.business_id = p_business and m.status = 'active' and (m.role = any (p_roles) or m.user_id = p_also)) m;
$$;

-- a person in words, as the emails write them: "Morgan Hale, owner" for a member of this business, "An admin" when
-- the member has no name yet, and "Zella Voice" for platform staff and the server (no other business's people)
create or replace function public.zella_email_person(p_business uuid, p_user uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce((select coalesce(nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), '') || ', ' || m.role, case when m.role in ('owner', 'admin') then 'An ' else 'A ' end || m.role)
                     from public.business_members m left join public.profiles p on p.id = m.user_id
                    where m.business_id = p_business and m.user_id = p_user and m.status = 'active' limit 1), 'Zella Voice');
$$;

-- a phone number as its last 4 digits ("ending 0142"); none: "Not set"
create or replace function public.zella_email_number_words(p_number text)
returns text language sql immutable set search_path = '' as $$
  select case when length(regexp_replace(coalesce(p_number, ''), '\D', '', 'g')) >= 4 then 'ending ' || right(regexp_replace(p_number, '\D', '', 'g'), 4) else 'Not set' end;
$$;

-- The one call point for a business email (also for the events whose own function doesn't exist yet: they call this
-- in their own transaction). One intent per event: the key is email:<code>:<event>; the same event again queues
-- nothing. p_people: named members, staff or invitations of this business; null means the business's active owners.
-- No one to write to: nothing is queued and null is returned.
create or replace function public.zella_business_email(p_business uuid, p_code text, p_event text, p_data jsonb, p_people jsonb default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if p_business is null or p_event is null or p_code !~ '^(M[0-9]{1,2}|U[1-4])$' then raise exception 'BAD_INPUT'; end if;
  if p_people is not null and jsonb_array_length(p_people) = 0 then return null; end if;
  insert into public.billing_email_intents (business_id, code, dedupe_key, data, people)
  values (p_business, p_code, 'email:' || p_code || ':' || p_event,
          jsonb_strip_nulls(jsonb_build_object('business', (select b.name from public.businesses b where b.id = p_business)) || coalesce(p_data, '{}'::jsonb)), p_people)
  on conflict (dedupe_key) do nothing returning id into v;
  return v;
end $$;

-- the email never fails its event: a failure is a platform alert a person sees (AUT-4). Each caller's own exception
-- handler passes the code and its SQLSTATE ("M2: error 23505"): SQLERRM exists only inside that handler, and its text
-- can carry personal data.
create or replace function public.zella_email_failed(p_business uuid, p_code text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_platform_alert('business_email_failed', 'A business email could not be queued', left(p_code, 200), 'warning', p_business, 'business_email');
exception when others then null;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The triggers
-- ---------------------------------------------------------------------------------------------------------------
-- M2 and M3: message only on and off, to the owners and admins
create or replace function public.zella_email_message_only_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare b uuid := coalesce(new.business_id, old.business_id);
begin
  begin
    if tg_op = 'INSERT' then
      perform public.zella_business_email(b, 'M2', b || ':' || extract(epoch from new.set_at)::bigint,
        jsonb_build_object('since', public.zella_business_time_text(b, new.set_at, true), 'cause', new.reason), public.zella_email_people(b, array['owner', 'admin']));
    else
      perform public.zella_business_email(b, 'M3', b || ':' || extract(epoch from old.set_at)::bigint,
        jsonb_build_object('since', public.zella_business_time_text(b, old.set_at, true), 'time', public.zella_business_time_text(b, now(), true)),
        public.zella_email_people(b, array['owner', 'admin']));
    end if;
  exception when others then perform public.zella_email_failed(b, case tg_op when 'INSERT' then 'M2' else 'M3' end || ': error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_message_only on public.business_message_only;
create trigger zella_email_message_only after insert or delete on public.business_message_only for each row execute function public.zella_email_message_only_trg();

-- M4 and M5: suspended by Zella Voice and lifted (payment is D8 and D9; the account deletion freeze has its own flow)
create or replace function public.zella_email_suspension_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_skip text[] := array['Payment overdue']; c jsonb;
begin
  begin
    if to_regprocedure('public.zella_business_deletion_freeze_note()') is not null then v_skip := v_skip || public.zella_business_deletion_freeze_note(); end if;
    if new.suspended_at is not null and old.suspended_at is null and not (coalesce(new.suspension_reason, '') = any (v_skip)) then
      c := public.zella_billing_email_common(new.id);
      perform public.zella_business_email(new.id, 'M4', new.id || ':' || extract(epoch from new.suspended_at)::bigint, jsonb_build_object(
        'since', public.zella_business_time_text(new.id, new.suspended_at, true), 'cause', coalesce(nullif(btrim(new.suspension_reason), ''), 'A decision by Zella Voice about this account.'),
        'hasFallback', coalesce((c ->> 'hasFallback')::boolean, false), 'fallbackPhone', public.zella_location_phone_text(c ->> 'fallbackPhone')),
        public.zella_email_people(new.id, array['owner']));
    elsif new.suspended_at is null and old.suspended_at is not null and not (coalesce(old.suspension_reason, '') = any (v_skip)) then
      perform public.zella_business_email(new.id, 'M5', new.id || ':' || extract(epoch from old.suspended_at)::bigint,
        jsonb_build_object('time', public.zella_business_time_text(new.id, now(), true)), public.zella_email_people(new.id, array['owner']));
    end if;
  exception when others then perform public.zella_email_failed(new.id, 'M4: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_suspension on public.businesses;
create trigger zella_email_suspension after update of suspended_at on public.businesses for each row execute function public.zella_email_suspension_trg();

-- M15: someone becomes an owner or admin (a new member, or a higher role), to the owners and that person. Not for the
-- business's first owner: nobody else is there to tell.
create or replace function public.zella_email_role_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare rank constant jsonb := '{"owner": 5, "admin": 4, "manager": 3, "staff": 2, "viewer": 1}'; v_name text;
begin
  begin
    if new.status = 'active' and new.role in ('owner', 'admin')
       and (tg_op = 'INSERT' or old.status <> 'active' or coalesce((rank ->> new.role)::int, 0) > coalesce((rank ->> old.role)::int, 0))
       and exists (select 1 from public.business_members o where o.business_id = new.business_id and o.status = 'active' and o.role = 'owner' and o.user_id <> new.user_id) then
      select coalesce(nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
                      left(split_part(u.email, '@', 1), 2) || '***@' || split_part(u.email, '@', 2), 'A new team member')
        into v_name from auth.users u left join public.profiles p on p.id = u.id where u.id = new.user_id;
      perform public.zella_business_email(new.business_id, 'M15', new.id || ':' || new.role || ':' || txid_current(), jsonb_build_object(
        'person', coalesce(v_name, 'A new team member'), 'newRole', new.role, 'changedBy', public.zella_email_person(new.business_id, auth.uid()),
        'time', public.zella_business_time_text(new.business_id, now(), true)), public.zella_email_people(new.business_id, array['owner'], new.user_id));
    end if;
  exception when others then perform public.zella_email_failed(new.business_id, 'M15: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_role on public.business_members;
create trigger zella_email_role after insert or update of role, status on public.business_members for each row execute function public.zella_email_role_trg();

-- M16: a whole business export starts (approved, then claimed for the first time), to the owners
create or replace function public.zella_email_export_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    if new.business_id is not null and new.status = 'running' and old.status = 'approved' and old.started_at is null and new.started_at is not null then
      perform public.zella_business_email(new.business_id, 'M16', new.id::text, jsonb_build_object(
        'time', public.zella_business_time_text(new.business_id, new.started_at, true), 'changedBy', public.zella_email_person(new.business_id, new.requested_by),
        'scope', 'Every record of the business, as files you can download for 7 days'), public.zella_email_people(new.business_id, array['owner']));
    end if;
  exception when others then perform public.zella_email_failed(new.business_id, 'M16: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_export on public.business_export_jobs;
create trigger zella_email_export after update of status on public.business_export_jobs for each row execute function public.zella_email_export_trg();

-- M21: texts or emails at 105%: the reminder reserve (the buffer, 5%) is used up too, so nothing goes out
create or replace function public.zella_email_reserve_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_used numeric; v_incl numeric; v_end timestamptz;
begin
  begin
    if new.kind = 'buffer' and new.used >= new.granted and old.used < old.granted and public.zella_payments_live() then
      select sum(k.used), sum(k.granted) filter (where k.kind <> 'buffer') into v_used, v_incl
        from public.allowance_buckets k where k.period_id = new.period_id and k.resource = new.resource;
      select period_end into v_end from public.billing_periods where id = new.period_id;
      perform public.zella_business_email(new.business_id, 'M21', new.period_id || ':' || new.resource, jsonb_build_object(
        'resource', new.resource, 'used', to_char(v_used, 'FM999,999,990'), 'included', to_char(v_incl, 'FM999,999,990'),
        'renewDate', public.zella_business_time_text(new.business_id, v_end, false)), public.zella_email_people(new.business_id, array['owner']));
    end if;
  exception when others then perform public.zella_email_failed(new.business_id, 'M21: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_reserve on public.allowance_buckets;
create trigger zella_email_reserve after update of used on public.allowance_buckets for each row execute function public.zella_email_reserve_trg();

-- M24: Zella Voice changes the receptionist's languages or greeting (the change was not made by a member of this
-- business), to the owners
create or replace function public.zella_email_language_words(p_primary text, p_extras text[])
returns text language sql immutable set search_path = '' as $$
  select coalesce(string_agg(case when x like 'en%' then 'English' when x like 'es%' then 'Spanish' else x end, ' and ' order by o), 'Not set')
    from unnest(array[p_primary] || coalesce(p_extras, '{}'::text[])) with ordinality as t(x, o) where x is not null;
$$;
create or replace function public.zella_email_languages_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_was text; v_now text;
begin
  begin
    if auth.uid() is null or not exists (select 1 from public.business_members m where m.business_id = new.business_id and m.user_id = auth.uid() and m.status = 'active') then
      v_now := public.zella_email_language_words(new.primary_language, new.extra_languages);
      v_was := case when tg_op = 'UPDATE' then public.zella_email_language_words(old.primary_language, old.extra_languages) else 'Not set' end;
      if v_was is distinct from v_now then
        perform public.zella_business_email(new.business_id, 'M24', new.business_id || ':languages:' || txid_current(), jsonb_build_object('setting', 'Languages',
          'before', v_was, 'after', v_now, 'changedBy', 'Zella Voice', 'time', public.zella_business_time_text(new.business_id, now(), true)), public.zella_email_people(new.business_id, array['owner']));
      end if;
      if (case when tg_op = 'UPDATE' then old.greeting end) is distinct from new.greeting then
        perform public.zella_business_email(new.business_id, 'M24', new.business_id || ':greeting:' || txid_current(), jsonb_build_object('setting', 'Greeting',
          'before', coalesce(case when tg_op = 'UPDATE' then old.greeting end, 'The standard greeting'), 'after', coalesce(new.greeting, 'The standard greeting'),
          'changedBy', 'Zella Voice', 'time', public.zella_business_time_text(new.business_id, now(), true)), public.zella_email_people(new.business_id, array['owner']));
      end if;
    end if;
  exception when others then perform public.zella_email_failed(new.business_id, 'M24: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_languages on public.business_languages;
create trigger zella_email_languages after insert or update of primary_language, extra_languages, greeting on public.business_languages
  for each row execute function public.zella_email_languages_trg();

-- M24 also for the receptionist's voice (owner's item, 2 Dec 2026): a business's own voice (business_voice: a person or
-- Zella Voice chose it) or the platform default voice it inherits (voice_tts_voice_id, changed for every business that
-- has no voice of its own). Voices are named by their display names from voice_tts_choices, never by an id (AI-19).
create or replace function public.zella_email_voice_name(p_voice text)
returns text language sql stable security definer set search_path = public as $$
  select case when nullif(p_voice, '') is null then 'The standard voice'
              else coalesce((select c ->> 'name' from jsonb_array_elements(public.zella_voice_choices()) c where c ->> 'id' = p_voice limit 1), 'A voice no longer on the list') end;
$$;
create or replace function public.zella_email_default_voice() returns text
language sql stable security definer set search_path = public as $$
  select nullif(nullif(public.zella_setting('voice_tts_voice_id', 'null'::jsonb) #>> '{}', ''), 'null');
$$;
create or replace function public.zella_email_voice_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare b uuid := coalesce(new.business_id, old.business_id); v_was text; v_now text;
begin
  begin
    v_was := public.zella_email_voice_name(case when tg_op = 'INSERT' then public.zella_email_default_voice() else old.voice_id end);
    v_now := public.zella_email_voice_name(case when tg_op = 'DELETE' then public.zella_email_default_voice() else new.voice_id end);
    if v_was is distinct from v_now and exists (select 1 from public.businesses where id = b) then
      perform public.zella_business_email(b, 'M24', b || ':voice:' || txid_current(), jsonb_build_object('setting', 'Voice', 'before', v_was, 'after', v_now,
        'changedBy', public.zella_email_person(b, auth.uid()), 'time', public.zella_business_time_text(b, now(), true)), public.zella_email_people(b, array['owner']));
    end if;
  exception when others then perform public.zella_email_failed(b, 'M24: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_voice on public.business_voice;
create trigger zella_email_voice after insert or update of voice_id or delete on public.business_voice for each row execute function public.zella_email_voice_trg();
-- the platform default reaches every business with no voice of its own
create or replace function public.zella_email_default_voice_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_was text; v_now text; r record;
begin
  if new.key <> 'voice_tts_voice_id' then return null; end if;
  v_was := public.zella_email_voice_name(case when tg_op = 'UPDATE' then nullif(nullif(old.value #>> '{}', ''), 'null') end);
  v_now := public.zella_email_voice_name(nullif(nullif(new.value #>> '{}', ''), 'null'));
  if v_was is not distinct from v_now then return null; end if;
  for r in select b.id from public.businesses b where b.cancelled_at is null and not exists (select 1 from public.business_voice v where v.business_id = b.id) loop
    begin
      perform public.zella_business_email(r.id, 'M24', r.id || ':voice:' || txid_current(), jsonb_build_object('setting', 'Voice', 'before', v_was, 'after', v_now,
        'changedBy', 'Zella Voice', 'time', public.zella_business_time_text(r.id, now(), true)), public.zella_email_people(r.id, array['owner']));
    exception when others then perform public.zella_email_failed(r.id, 'M24: error ' || sqlstate);
    end;
  end loop;
  return null;
end $$;
drop trigger if exists zella_email_default_voice on public.platform_settings;
create trigger zella_email_default_voice after insert or update of value on public.platform_settings for each row
  when (new.key = 'voice_tts_voice_id') execute function public.zella_email_default_voice_trg();

-- M25: the fallback or transfer number changes, by anyone, to the owners (last 4 digits only)
create or replace function public.zella_email_call_route_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_biz uuid; k text;
begin
  select a.business_id into v_biz from public.ai_agents a where a.id = new.agent_id;
  if v_biz is null then return null; end if;
  begin
    foreach k in array array['fallback_number', 'transfer_number'] loop
      if nullif(old.escalation_rules ->> k, '') is distinct from nullif(new.escalation_rules ->> k, '') then
        perform public.zella_business_email(v_biz, 'M25', new.id || ':' || k || ':' || txid_current(), jsonb_build_object(
          'setting', case k when 'fallback_number' then 'Fallback number' else 'Transfer number' end,
          'before', public.zella_email_number_words(old.escalation_rules ->> k), 'after', public.zella_email_number_words(new.escalation_rules ->> k),
          'changedBy', public.zella_email_person(v_biz, auth.uid()), 'time', public.zella_business_time_text(v_biz, now(), true)), public.zella_email_people(v_biz, array['owner']));
      end if;
    end loop;
  exception when others then perform public.zella_email_failed(v_biz, 'M25: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_call_route on public.ai_agent_configs;
create trigger zella_email_call_route after update of escalation_rules on public.ai_agent_configs for each row execute function public.zella_email_call_route_trg();

-- M27: an invitation expires, to the invited address (an invitation of this business only)
create or replace function public.zella_email_invitation_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    if new.status = 'expired' and old.status is distinct from 'expired' then
      perform public.zella_business_email(new.business_id, 'M27', new.id::text, jsonb_build_object('expiredOn',
        public.zella_business_time_text(new.business_id, coalesce(new.expires_at, now()), true)), jsonb_build_array(jsonb_build_object('invitation_id', new.id)));
    end if;
  exception when others then perform public.zella_email_failed(new.business_id, 'M27: error ' || sqlstate);
  end;
  return null;
end $$;
drop trigger if exists zella_email_invitation on public.business_invitations;
create trigger zella_email_invitation after update of status on public.business_invitations for each row execute function public.zella_email_invitation_trg();

-- M17: a privacy request 21 days old, 28 days old, and overdue (one email per stage; a request found late gets only its
-- latest stage), to the owners. The request's kind only, never who asked (COM-5). Hourly, scheduled by the database.
create or replace function public.zella_email_privacy_due_sweep() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0; v_stage text;
begin
  -- the batch limit counts only requests not yet told about their current stage, so the oldest 500 never hold back the rest
  for r in select q.*, st.stage from public.data_rights_requests q
             cross join lateral (select case when q.due_at < now() then 'overdue' when q.created_at <= now() - interval '28 days' then '28' else '21' end as stage) st
            where q.status = 'open' and q.created_at <= now() - interval '21 days'
              and not exists (select 1 from public.billing_email_intents i where i.dedupe_key = 'email:M17:' || q.id || ':' || st.stage)
            order by q.created_at limit 500 loop
    v_stage := r.stage;
    if public.zella_business_email(r.business_id, 'M17', r.id || ':' || v_stage, jsonb_build_object('stage', v_stage,
         'requestKind', case r.kind when 'export' then 'A request to see their data' when 'correct' then 'A request to correct their data'
                                    when 'stop_use' then 'A request to stop using their data' else 'A request to delete their data' end,
         'receivedOn', public.zella_business_time_text(r.business_id, r.created_at, false), 'dueOn', public.zella_business_time_text(r.business_id, r.due_at, false),
         'daysToGo', greatest(0, ceil(extract(epoch from r.due_at - now()) / 86400))::int), public.zella_email_people(r.business_id, array['owner'])) is not null then
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
do $$ begin
  -- cron.job is read only once it is known to exist (a query naming a missing table fails before AND is evaluated)
  if to_regclass('cron.job') is not null then
    if not exists (select 1 from cron.job where jobname = 'zella_email_privacy_due_sweep') then
      perform cron.schedule('zella_email_privacy_due_sweep', '23 * * * *', 'select public.zella_email_privacy_due_sweep()');
    end if;
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. Usage emails at 80% and 100% for texts and emails too (BIL-5); minutes exactly as before
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_billing_usage_email_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_pct int := nullif(split_part(new.threshold_key, ':pct:', 2), '')::int; p public.business_plans; u public.business_usage_preferences; v_end timestamptz;
begin
  if v_pct is null or not public.zella_payments_live() then return null; end if;
  if new.resource in ('texts', 'emails') then
    begin   -- zella_email_must: U1 to U4, to the owners like every usage email
      if v_pct >= 80 then
        select per.period_end into v_end from public.billing_periods per where per.business_id = new.business_id and per.period_start <= now() and now() < per.period_end
         order by per.period_start desc limit 1;
        perform public.zella_billing_email(new.business_id, case when new.resource = 'texts' then (case when v_pct >= 100 then 'U2' else 'U1' end)
                                                                 else (case when v_pct >= 100 then 'U4' else 'U3' end) end,
          new.business_id::text || ':' || new.period_key || ':' || new.resource, case when v_pct >= 100 then '100' else '80' end, jsonb_strip_nulls(jsonb_build_object(
          'used', to_char(new.usage_minutes, 'FM999,999,990'), 'included', to_char(new.limit_minutes, 'FM999,999,990'),
          'renewDate', public.zella_business_time_text(new.business_id, v_end, false))));
      end if;
    exception when others then
      perform public.zella_platform_alert('billing_email_failed', 'A usage email could not be decided', left(sqlerrm, 200), 'info', new.business_id, 'usage_email');
    end;
    return null;
  end if;
  if new.resource <> 'minutes' then return null; end if;
  begin   -- never fails the usage entry that recorded the threshold
    -- the plan the usage's period is billed on (its bound version), never a newer version saved since; no period found:
    -- no rate, so the F2 notice is held for a person rather than quoting a guess
    select bp.* into p from public.billing_periods per join public.business_plans bp on bp.id = per.business_plan_id
     where per.business_id = new.business_id and per.period_start <= now() and now() < per.period_end order by per.period_start desc limit 1;
    select * into u from public.business_usage_preferences where business_id = new.business_id;
    select current_period_end into v_end from public.subscriptions where business_id = new.business_id;
    if v_pct >= 100 then
      perform public.zella_billing_email(new.business_id, 'F2', new.business_id::text || ':' || new.period_key, '100', jsonb_strip_nulls(jsonb_build_object(
        'overageMode', coalesce(u.overage_mode, 'stop'), 'fallbackChoice', coalesce(u.fallback, 'take_message'),
        'rate', public.zella_usd_text(p.overage_cents_per_minute), 'limit', public.zella_usd_text(u.spend_limit_cents))));
    elsif v_pct >= 80 then
      perform public.zella_billing_email(new.business_id, 'F1', new.business_id::text || ':' || new.period_key, v_pct::text, jsonb_strip_nulls(jsonb_build_object(
        'minutesUsed', floor(new.usage_minutes)::int, 'minutesIncluded', floor(new.limit_minutes)::int,
        'daysLeft', case when v_end is not null then greatest(0, ceil(extract(epoch from v_end - now()) / 86400))::int end)));
    end if;
  exception when others then
    perform public.zella_platform_alert('billing_email_failed', 'A usage email could not be decided', left(sqlerrm, 200), 'info', new.business_id, 'usage_email');
  end;
  return null;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A moment on a place's own clock, American style, the zone named; an unknown zone: no date (the email is held)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_location_when(p_at timestamptz, p_tz text)
returns text language plpgsql stable set search_path = '' as $$
declare v_tz text := (select z.name from pg_catalog.pg_timezone_names z where z.name = p_tz);
begin
  if p_at is null or v_tz is null then return null; end if;
  return to_char(p_at at time zone v_tz, 'Mon FMDD, YYYY "at" FMHH12:MI AM') || ', ' || replace(regexp_replace(v_tz, '^.*/', ''), '_', ' ') || ' time';
end $$;
revoke all on function public.zella_location_when(timestamptz, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. One claim for every intent; a named invitation is resolved from this business's invitations only
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_billing_email_claim(p_limit integer default 20)
returns table (id uuid, business_id uuid, code text, dedupe_key text, data jsonb, recipients jsonb, mandatory boolean)
language plpgsql security definer set search_path = public as $$
declare v_app text := nullif(trim(public.zella_setting('app_base_url', '""'::jsonb) #>> '{}'), '');
        v_support text := nullif(trim(public.zella_setting('support_email', '""'::jsonb) #>> '{}'), '');
        -- owner decision AA30: the postal address in the footer's legal line, once it is set (a go live item)
        v_legal text := nullif(trim(public.zella_setting('legal_postal_address', '""'::jsonb) #>> '{}'), '');
begin
  return query
  with due as (select i.id from public.billing_email_intents i
                where i.status = 'pending' or (i.status = 'claimed' and i.claimed_at < now() - interval '10 minutes')
                order by i.created_at limit greatest(1, least(coalesce(p_limit, 20), 100)) for update skip locked)
  update public.billing_email_intents i set status = 'claimed', claimed_at = now() from due where i.id = due.id
  returning i.id, i.business_id, i.code, i.dedupe_key,
    i.data || jsonb_strip_nulls(jsonb_build_object('appUrl', v_app, 'supportEmail', case when i.people is not null then v_support end, 'legalAddress', v_legal)),
    case when i.people is null then
      coalesce((select jsonb_agg(jsonb_build_object('user_id', u.id, 'email', u.email, 'owner', coalesce(u.raw_user_meta_data ->> 'first_name', split_part(u.email, '@', 1))))
                  from public.business_members m join auth.users u on u.id = m.user_id
                 where m.business_id = i.business_id and m.role = 'owner' and m.status = 'active' and u.email is not null), '[]'::jsonb)
    else
      coalesce((select jsonb_agg(x.r) from (
        select jsonb_build_object('key', u.id, 'user_id', u.id, 'email', u.email, 'role', m.role) as r
          from jsonb_array_elements(i.people) p join public.business_members m on m.user_id = (p ->> 'user_id')::uuid and m.business_id = i.business_id and m.status = 'active'
          -- still allowed now (sql/zella_location_emails.sql): never someone moved to a lower role since it was written,
          -- except P15, which is about the person themself and reaches them whatever their role
          and (i.code = 'P15' or coalesce(array_position(array['viewer', 'staff', 'manager', 'admin', 'owner'], m.role), 0) >= coalesce(array_position(array['viewer', 'staff', 'manager', 'admin', 'owner'], p ->> 'role'), 0))
          join auth.users u on u.id = m.user_id where u.email is not null
        union all
        select jsonb_build_object('key', s.id, 'user_id', null, 'email', s.email, 'role', 'staff')
          from jsonb_array_elements(i.people) p join public.staff_members s on s.id = (p ->> 'staff_id')::uuid and s.business_id = i.business_id
         where s.email is not null
        union all   -- zella_email_must: an invitation of this business (M27)
        select jsonb_build_object('key', v.id, 'user_id', null, 'email', lower(btrim(v.email)), 'role', 'invited')
          from jsonb_array_elements(i.people) p join public.business_invitations v on v.id = (p ->> 'invitation_id')::uuid and v.business_id = i.business_id
         where coalesce(v.email, '') <> '') x), '[]'::jsonb)
    end,
    -- billing intents are mandatory as before, except the usage notices: the catalogue decides those (U1 and U3 at 80%
    -- follow the owner's email settings, U2 and U4 at 100% are always sent)
    case when i.people is null and i.code !~ '^U[1-4]$' then true end;
end $$;
revoke execute on function public.zella_billing_email_claim(integer) from public, anon, authenticated;
grant execute on function public.zella_billing_email_claim(integer) to service_role;

revoke all on function public.zella_email_people(uuid, text[], uuid), public.zella_email_person(uuid, uuid), public.zella_email_number_words(text),
  public.zella_business_email(uuid, text, text, jsonb, jsonb), public.zella_email_failed(uuid, text), public.zella_email_message_only_trg(),
  public.zella_email_suspension_trg(), public.zella_email_role_trg(), public.zella_email_export_trg(), public.zella_email_reserve_trg(),
  public.zella_email_language_words(text, text[]), public.zella_email_languages_trg(), public.zella_email_call_route_trg(),
  public.zella_email_invitation_trg(), public.zella_email_privacy_due_sweep(), public.zella_email_voice_name(text), public.zella_email_default_voice(),
  public.zella_email_voice_trg(), public.zella_email_default_voice_trg() from public, anon, authenticated;

commit;
