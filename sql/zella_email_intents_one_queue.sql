-- Zella Voice: one email intent queue (ARC-7). The location and number emails (sql/zella_location_emails.sql, codes P1
-- to P15 and S7) used their own queue (location_email_intents) next to the billing one (billing_email_intents,
-- sql/zella_stripe_emails.sql, codes A to I). After this file both use billing_email_intents: the same key rule
-- (email:<code>:<business object>[:<occurrence>], unique), the same claim and done functions, the same worker
-- (web/supabase/functions/_shared/billingEmails.ts, called by the billing worker and by platform-emails) and the same
-- strict catalogue rendering. sql/zella_stripe_emails.sql is not edited (DB-7).
-- Purpose:
--   1. billing_email_intents: the code and key checks also allow P1 to P99 and S7; a new column people (null: the
--      business's active owners, the billing rule, unchanged; otherwise the people named, as the location emails name
--      them: the owners and the acting admin, or one person for P15).
--   2. Every row of location_email_intents (queued, held or waiting alike) moves into billing_email_intents with its
--      status, facts, people and times; location_email_intents is dropped.
--   3. zella_location_email (replaced, archived first) writes into billing_email_intents.
--   4. zella_billing_email_claim (replaced, archived first; its result gains two columns, so it is dropped and made
--      again with the same grants): for a billing intent (people null) every value it returned before is returned
--      the same; for a named intent, each person's address from this business only, with their role, the app's
--      address and the support address, as platform-emails gave them before. mandatory: true for billing intents (the
--      billing worker always queued them as mandatory), null for the others (the catalogue decides).
--   5. zella_location_email_claim and zella_location_email_done are dropped (one claim, one done: the billing ones).
-- Behavior of applied files: unchanged for billing intents (same rows, keys, recipients and facts). The billing worker
-- must be deployed with the shared worker before this is applied, or it would also claim location intents.
-- Dependencies: sql/zella_stripe_emails.sql (live), sql/zella_location_emails.sql (built, not applied).
-- Version guard (DB-3): the four replaced or dropped functions must be the versions this file was written against
-- (archived first) or this file's. Safe to run twice (DB-2).
-- Verify: tests/email_intents/run.sh, tests/location_emails/run.sh, _shared/billingEmails_test.ts, platform-emails tests.
-- Rollback: sql/rollback/zella_email_intents_one_queue_rollback.sql (exact: named intents move back).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_billing_email_claim(integer)": ["00fe89f6414d3f17fe4bdf9e0e901e14", "35e78a1eb480b1b820a4a96a829fdbb8"],
    "public.zella_location_email(uuid,text,text,jsonb,jsonb)": ["3f9527bf66e90683b6429e822d6a5cf7", "2f762f4fbd32d782fb34bd9ab2c394ea"],
    "public.zella_location_email_people_trg()": ["5dd0ce1c58bffb2a2fb6c6273271acea", "0753c49b8ec2419d08543e22ff394b70"],
    "public.zella_location_email_requeue(uuid,uuid,text)": ["f14fe066aeb62793d6a909999c5f9826", "334c35a0ee5efa7c3aef9b21d19eb8c4"]
  }';
  gone constant jsonb := '{
    "public.zella_location_email_claim(integer)": "a3d1d13075f4a6c310db3db58a5d5435",
    "public.zella_location_email_done(uuid,text,text)": "2b8765868ee8e797e24aeb6de7f4ee36"
  }';
begin
  if to_regclass('public.billing_email_intents') is null or to_regprocedure('public.zella_location_email(uuid,text,text,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_stripe_emails.sql and sql/zella_location_emails.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_email_intents_one_queue', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(gone) loop
    if to_regprocedure(s) is not null then
      d := pg_get_functiondef(s::regprocedure);
      if md5(d) <> gone ->> s then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s; end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_email_intents_one_queue', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    end if;
  end loop;
end $$;

-- 1. the one queue takes every code the catalogue sends through intents
alter table public.billing_email_intents drop constraint if exists billing_email_intents_code_check;
alter table public.billing_email_intents add constraint billing_email_intents_code_check check (code ~ '^([A-I][0-9]{1,2}|P[0-9]{1,2}|S7)$');
alter table public.billing_email_intents drop constraint if exists billing_email_intents_dedupe_key_check;
alter table public.billing_email_intents add constraint billing_email_intents_dedupe_key_check check (dedupe_key ~ '^email:([A-I][0-9]{1,2}|P[0-9]{1,2}|S7):' and length(dedupe_key) <= 250);
alter table public.billing_email_intents add column if not exists people jsonb;
alter table public.billing_email_intents drop constraint if exists billing_email_intents_people_check;
alter table public.billing_email_intents add constraint billing_email_intents_people_check
  check (people is null or (jsonb_typeof(people) = 'array' and jsonb_array_length(people) between 1 and 50));
comment on column public.billing_email_intents.people is 'Zella Voice: who an intent is for; null = the business''s active owners (sql/zella_email_intents_one_queue.sql)';

-- 2. every location intent moves over, unchanged: each row (queued, held or waiting alike) with its status
do $$ begin
  if to_regclass('public.location_email_intents') is not null then
    lock table public.location_email_intents in access exclusive mode;
    insert into public.billing_email_intents (id, business_id, code, dedupe_key, data, people, status, error, claimed_at, created_at, queued_at)
    select id, business_id, code, dedupe_key, data, people, status, error, claimed_at, created_at, queued_at from public.location_email_intents
    on conflict (dedupe_key) do nothing;
    if exists (select 1 from public.location_email_intents l where not exists (select 1 from public.billing_email_intents b where b.id = l.id)) then
      raise exception 'VERSION_MISMATCH: a location email key is already used by a billing email';
    end if;
  end if;
end $$;
drop function if exists public.zella_location_email_claim(integer);
drop function if exists public.zella_location_email_done(uuid, text, text);
drop table if exists public.location_email_intents;

-- 3. the location emails write into the one queue (people as before)
create or replace function public.zella_location_email(p_business uuid, p_code text, p_event text, p_data jsonb, p_people jsonb default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; v_people jsonb := coalesce(p_people, public.zella_location_email_people(p_business, auth.uid()));
begin
  if jsonb_array_length(v_people) = 0 then return null; end if;
  insert into public.billing_email_intents (business_id, code, dedupe_key, data, people)
  values (p_business, p_code, 'email:' || p_code || ':' || p_event,
          jsonb_strip_nulls(jsonb_build_object('business', (select b.name from public.businesses b where b.id = p_business))) || coalesce(p_data, '{}'::jsonb), v_people)
  on conflict (dedupe_key) do nothing returning id into v;
  return v;
end $$;
revoke all on function public.zella_location_email(uuid, text, text, jsonb, jsonb) from public, anon, authenticated;

-- 3b. P15 (where a person works) and re-queueing a held location email, as sql/zella_location_emails.sql made them,
-- on the one queue (replaced, archived first): the final list of a replacement and the re-queue read and write
-- billing_email_intents; the re-queue takes location codes only (P, S7)
create or replace function public.zella_location_email_people_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare r record; v_by text; v_list text;
begin
  v_by := coalesce((select nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), '') from public.profiles p where p.id = auth.uid()), 'Your team');
  if tg_table_name = 'member_locations' then
    for r in select distinct m.id, m.business_id, m.user_id, m.role from changed c join public.business_members m on m.id = c.member_id where m.status = 'active' loop
      v_list := coalesce((select string_agg(l.name, ', ' order by l.name) from public.member_locations x join public.locations l on l.id = x.location_id and l.business_id = x.business_id
                           where x.member_id = r.id), 'All locations');
      perform public.zella_location_email(r.business_id, 'P15', 'member:' || r.id || ':' || txid_current(), jsonb_build_object('changedBy', v_by,
        'locations', v_list), jsonb_build_array(jsonb_build_object('user_id', r.user_id, 'role', r.role)));
      -- a replacement is a delete then an insert in one transaction: the one email keeps the list as it is after the last
      update public.billing_email_intents set data = data || jsonb_build_object('locations', v_list)
       where business_id = r.business_id and dedupe_key = 'email:P15:member:' || r.id || ':' || txid_current() and status = 'pending';
    end loop;
  else
    for r in select distinct s.id, s.business_id from changed c join public.staff_members s on s.id = c.staff_id where s.email is not null and s.is_active loop
      v_list := coalesce((select string_agg(l.name, ', ' order by l.name) from public.staff_locations x join public.locations l on l.id = x.location_id and l.business_id = x.business_id
                           where x.staff_id = r.id), 'All locations');
      perform public.zella_location_email(r.business_id, 'P15', 'staff:' || r.id || ':' || txid_current(), jsonb_build_object('changedBy', v_by,
        'locations', v_list), jsonb_build_array(jsonb_build_object('staff_id', r.id, 'role', 'staff')));
      update public.billing_email_intents set data = data || jsonb_build_object('locations', v_list)
       where business_id = r.business_id and dedupe_key = 'email:P15:staff:' || r.id || ':' || txid_current() and status = 'pending';
    end loop;
  end if;
  return null;
end $$;

create or replace function public.zella_location_email_requeue(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare i public.billing_email_intents; v_reason text;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  -- a location email only (P codes and S7); a billing intent is not this function's
  select * into i from public.billing_email_intents where id = p_id and code ~ '^(P[0-9]{1,2}|S7)$' for update;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  if i.status = 'queued' then return jsonb_build_object('id', i.id, 'result', 'already_sent'); end if;
  if i.status <> 'held' then return jsonb_build_object('id', i.id, 'result', 'already_waiting'); end if;
  update public.billing_email_intents set status = 'pending', error = null, claimed_at = null where id = i.id;
  perform public.zella_actor_audit(p_actor, 'location.email_requeued', 'location_email_intent', i.id, i.business_id,
    jsonb_build_object('status', 'held', 'error', i.error), jsonb_build_object('status', 'pending', 'code', i.code, 'reason', v_reason));
  return jsonb_build_object('id', i.id, 'result', 'requeued');
end $$;

-- 4. one claim for every intent
do $$ begin
  if md5(pg_get_functiondef('public.zella_billing_email_claim(integer)'::regprocedure)) = '00fe89f6414d3f17fe4bdf9e0e901e14' then
    drop function public.zella_billing_email_claim(integer);
  end if;
end $$;
create or replace function public.zella_billing_email_claim(p_limit integer default 20)
returns table (id uuid, business_id uuid, code text, dedupe_key text, data jsonb, recipients jsonb, mandatory boolean)
language plpgsql security definer set search_path = public as $$
declare v_app text := nullif(trim(public.zella_setting('app_base_url', '""'::jsonb) #>> '{}'), '');
        v_support text := nullif(trim(public.zella_setting('support_email', '""'::jsonb) #>> '{}'), '');
begin
  return query
  with due as (select i.id from public.billing_email_intents i
                where i.status = 'pending' or (i.status = 'claimed' and i.claimed_at < now() - interval '10 minutes')
                order by i.created_at limit greatest(1, least(coalesce(p_limit, 20), 100)) for update skip locked)
  update public.billing_email_intents i set status = 'claimed', claimed_at = now() from due where i.id = due.id
  returning i.id, i.business_id, i.code, i.dedupe_key,
    i.data || jsonb_strip_nulls(jsonb_build_object('appUrl', v_app, 'supportEmail', case when i.people is not null then v_support end)),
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
         where s.email is not null) x), '[]'::jsonb)
    end,
    case when i.people is null then true end;
end $$;
revoke execute on function public.zella_billing_email_claim(integer) from public, anon, authenticated;
grant execute on function public.zella_billing_email_claim(integer) to service_role;

commit;
