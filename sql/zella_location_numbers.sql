-- Zella Voice: each location's number choice (COM-11, LO2, LO3, AA1, AP6, design "Add a location" step 3).
-- A location gets its own number one of two ways, never Main's number:
--   new:     a new Zella Voice number, ordered through the existing number orders (sql/zella_number_orders.sql): a
--            platform admin with telephony.manage places the request for a chosen number (zella_location_number_order),
--            and it is approved there by the Zella Voice owner (zella_number_order_decide). Nothing is bought here. When
--            the ordered number is added to the business, it lands at this location (trigger zella_location_chosen_number).
--   forward: the location's own existing number, forwarded; it is "not verified" until the location's setup test call
--            passes (zella_location_test_call_result, AA6), and the go-live number step stays to do until then.
-- Purpose:
--   1. location_number_choices: one per location (composite keys, TEN-5), status waiting_for_order, ordered, assigned,
--      forward_unverified, forward_verified. Audited.
--   2. zella_location_number_choose(location, mode, forward_number, reason): the business's owner or admin, or a platform
--      admin with businesses.manage and a reason; US numbers only for forwarding.
--   3. zella_location_add_with_number(business, name, time_zone, address, copy_from, mode, forward_number, reason): adds
--      the location (zella_location_add) and records the choice in one transaction; for a paid extra (a request) the
--      number is chosen after approval and the result says so.
--   4. zella_location_number_order(location, number, reason, key): the order request, linked to the choice.
--   4b. zella_location_number_clash(location), server only: a forwarded number another business has or forwards. The
--      choice never checks other businesses (its answer can't reveal them, NN-1); the setup test call is refused before
--      any call with "can't verify this number yet" and an urgent alert (owner decision, 4 Dec 2026).
--   5. zella_location_go_live_steps (sql/zella_location_go_live.sql), by exact text replacement: the number step is done
--      only when the location has an active number and no forwarding still waits for its test call.
-- Version guard (DB-3): zella_location_go_live_steps must be sql/zella_location_go_live.sql's version or this file's
-- (archived first); new functions absent or this file's. Safe to run twice. Verify: tests/location_numbers/run.sh.
-- Rollback: sql/rollback/zella_location_numbers_rollback.sql. Needs the owner's approval before production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_phone_numbers carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record; d text;
  owned constant jsonb := '{
    "public.zella_location_number_choose(uuid,text,text,text)": "2361c5c38cc5cc0687ad6950719e4180",
    "public.zella_location_add_with_number(uuid,text,text,jsonb,uuid,text,text,text)": "c97527c539acdce80ed0d005a0376325",
    "public.zella_location_number_order(uuid,text,text,uuid)": "3cb0211e8dd2c342fcb2171ff2c730d0",
    "public.zella_location_chosen_number_trg()": "19170e7159282f4e1560ba4f74f9adfb",
    "public.zella_location_forward_verified_trg()": "43d2f05feed7c47129b908b7e50454de",
    "public.zella_location_choice_revision_trg()": "a267bf265f9357537459d806875b72af",
    "public.zella_location_test_call_choice_trg()": "83c768cff8ef7d3f9d4454ea1d08512d",
    "public.zella_location_number_clash(uuid)": "52f0363abd0131f955fbf8f6afad15c3",
    "public.zella_location_closed_orders_trg()": "b9a754fabd86371faa606543500338a3"
  }';
begin
  if to_regprocedure('public.zella_location_go_live_steps(uuid)') is null or to_regprocedure('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)') is null
     or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_go_live.sql and sql/zella_number_orders.sql first';
  end if;
  d := pg_get_functiondef('public.zella_location_go_live_steps(uuid)'::regprocedure);
  if md5(d) not in ('80cc9f710b98270a968134ce5b12832e', '7702c6c60b54c69645c7051cd2c548c6') then
    raise exception 'VERSION_MISMATCH: zella_location_go_live_steps is not a version this file was written for';
  end if;
  if md5(d) = '80cc9f710b98270a968134ce5b12832e' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_location_numbers', 'public.zella_location_go_live_steps(uuid)', d, md5(d)) on conflict (migration, signature) do nothing;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create table if not exists public.location_number_choices (
  business_id uuid not null,
  location_id uuid not null,
  mode text not null check (mode in ('new', 'forward')),
  status text not null check (status in ('waiting_for_order', 'ordered', 'assigned', 'forward_unverified', 'forward_verified')),
  e164 text check (e164 is null or e164 ~ '^\+1[2-9][0-9]{9}$'),
  number_order_id uuid references public.number_orders (id),
  chosen_by uuid not null,
  reason text check (reason is null or length(reason) <= 300),
  verified_at timestamptz,
  revision integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (location_id),
  constraint location_number_choices_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id),
  constraint location_number_choices_shape check ((mode = 'new') = (status in ('waiting_for_order', 'ordered', 'assigned'))
                                                 and (mode <> 'forward' or e164 is not null))
);
comment on table public.location_number_choices is 'Zella Voice how each location gets its own number: a new number order or its own number forwarded (sql/zella_location_numbers.sql)';
-- one location per number within a business: two of its locations saving the same number at once can't both succeed.
-- Per business, so a save never fails because another business has the number (NN-1); that clash is checked by the
-- server at the setup test call (zella_location_number_clash)
create unique index if not exists location_number_choices_business_e164_key on public.location_number_choices (business_id, e164) where e164 is not null;
create index if not exists location_number_choices_e164_idx on public.location_number_choices (e164) where e164 is not null;
create index if not exists location_number_choices_business_idx on public.location_number_choices (business_id);
alter table public.location_number_choices enable row level security;
revoke all on table public.location_number_choices from public, anon, authenticated;

create or replace function public.zella_location_number_choose(p_location uuid, p_mode text, p_forward_number text default null, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; v_e164 text; v_old jsonb; v_status text;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  if p_mode is null or p_mode not in ('new', 'forward') then raise exception 'BAD_CHOICE'; end if;
  -- the locks a close takes (business, then location), read again under them: a close in flight finishes first and the
  -- location is then refused; a close that comes after waits for this choice
  perform 1 from public.businesses where id = l.business_id for update;
  select * into l from public.locations where id = l.id for update;
  if l.status = 'closed' then raise exception 'LOCATION_CLOSED'; end if;
  if p_mode = 'forward' then
    v_e164 := regexp_replace(coalesce(p_forward_number, ''), '[\s().-]', '', 'g');
    if v_e164 ~ '^[2-9][0-9]{9}$' then v_e164 := '+1' || v_e164; end if;
    if v_e164 !~ '^\+1[2-9][0-9]{9}$' then raise exception 'INVALID_NUMBER'; end if;
    -- only this business's own numbers are checked here: the answer never depends on another business's numbers (NN-1,
    -- owner decision 4 Dec 2026); a clash with another business is found by the server at the setup test call
    -- (zella_location_number_clash), which is then not asked for
    if exists (select 1 from public.location_number_choices c where c.e164 = v_e164 and c.business_id = l.business_id and c.location_id <> l.id) then raise exception 'NUMBER_IN_USE'; end if;
    -- a Zella Voice number of this business answering at another location (rows not yet filled count as the main's)
    if exists (select 1 from public.business_phone_numbers n where n.e164 = v_e164 and n.business_id = l.business_id
                and coalesce(n.location_id, public.zella_location_main(l.business_id)) <> l.id) then
      raise exception 'NUMBER_IN_USE';
    end if;
  end if;
  select to_jsonb(c) into v_old from public.location_number_choices c where c.location_id = l.id for update;
  -- an order the desk rejected, cancelled or failed lets the owner choose again
  if v_old ->> 'status' = 'assigned' or (v_old ->> 'status' = 'ordered' and not exists (select 1 from public.number_orders o
       where o.id = (v_old ->> 'number_order_id')::uuid and o.status in ('rejected', 'cancelled', 'failed'))) then
    raise exception 'NUMBER_ALREADY_ORDERED';
  end if;
  v_status := case when p_mode = 'new' then 'waiting_for_order' else 'forward_unverified' end;
  begin
    insert into public.location_number_choices (business_id, location_id, mode, status, e164, chosen_by, reason)
    values (l.business_id, l.id, p_mode, v_status, v_e164, auth.uid(), a ->> 'reason')
    on conflict (location_id) do update set mode = excluded.mode, status = excluded.status, e164 = excluded.e164, number_order_id = null,
      chosen_by = excluded.chosen_by, reason = excluded.reason, verified_at = null, updated_at = now();
  exception when unique_violation then raise exception 'NUMBER_IN_USE';   -- another location of this business saved it a moment earlier
  end;
  perform public.zella_actor_audit(auth.uid(), 'location.number_chosen', 'location', l.id, l.business_id,
    case when v_old is not null then jsonb_build_object('mode', v_old ->> 'mode', 'status', v_old ->> 'status') end,
    jsonb_build_object('mode', p_mode, 'status', v_status, 'forwarded', v_e164 is not null, 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('location_id', l.id, 'mode', p_mode, 'status', v_status, 'e164', v_e164);
end $$;
revoke all on function public.zella_location_number_choose(uuid, text, text, text) from public, anon;
grant execute on function public.zella_location_number_choose(uuid, text, text, text) to authenticated;

create or replace function public.zella_location_add_with_number(p_business uuid, p_name text, p_time_zone text, p_address jsonb, p_copy_from uuid,
                                                                 p_number_mode text, p_forward_number text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if p_number_mode is null or p_number_mode not in ('new', 'forward') then raise exception 'BAD_CHOICE'; end if;
  r := public.zella_location_add(p_business, p_name, p_time_zone, p_address, p_copy_from, p_reason);
  if r ->> 'result' = 'added' then
    return r || jsonb_build_object('number', public.zella_location_number_choose((r ->> 'location_id')::uuid, p_number_mode, p_forward_number, p_reason));
  end if;
  return r || jsonb_build_object('number', 'choose_after_approval');
end $$;
revoke all on function public.zella_location_add_with_number(uuid, text, text, jsonb, uuid, text, text, text) from public, anon;
grant execute on function public.zella_location_add_with_number(uuid, text, text, jsonb, uuid, text, text, text) to authenticated;

-- a platform admin with telephony.manage requests the number; the number order desk's approval rule decides (AA1)
create or replace function public.zella_location_number_order(p_location uuid, p_number text, p_reason text, p_key uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c public.location_number_choices; o jsonb;
begin
  if auth.uid() is null or not public.zella_admin_can('telephony.manage') or not public.zella_mfa_satisfied() then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.location_number_choices where location_id = p_location;
  if c.location_id is null then raise exception 'NO_NEW_NUMBER_CHOSEN'; end if;
  -- the close's locks first (business, then location), then the choice, read again: a close in flight finishes first
  perform 1 from public.businesses where id = c.business_id for update;
  if exists (select 1 from public.locations where id = c.location_id and status = 'closed' for update) then raise exception 'LOCATION_CLOSED'; end if;
  select * into c from public.location_number_choices where location_id = p_location for update;
  if c.location_id is null or c.mode <> 'new' then raise exception 'NO_NEW_NUMBER_CHOSEN'; end if;
  -- the same person sending the same key for the same number again (a reply that was lost): the order already placed
  select * into o from (select to_jsonb(x) as j from public.number_orders x where x.id = c.number_order_id and x.idempotency_key = p_key
                          and x.requested_by = auth.uid() and x.e164 = regexp_replace(coalesce(p_number, ''), '[\s()-]', '', 'g')) y;
  if o is not null then
    return jsonb_build_object('location_id', c.location_id, 'status', c.status, 'number_order_id', o ->> 'id', 'order_status', o ->> 'status', 'repeated', true);
  end if;
  if c.status <> 'waiting_for_order' and not (c.status = 'ordered' and exists (select 1 from public.number_orders o
       where o.id = c.number_order_id and o.status in ('rejected', 'cancelled', 'failed'))) then   -- a dead order can be placed again
    raise exception 'NUMBER_ALREADY_ORDERED';
  end if;
  if regexp_replace(coalesce(p_number, ''), '[\s()-]', '', 'g') !~ '^\+1[2-9][0-9]{9}$' then raise exception 'INVALID_NUMBER'; end if;
  o := public.zella_number_order_request(auth.uid(), 'purchase', p_number, c.business_id, null, p_reason, p_key);
  update public.location_number_choices set status = 'ordered', number_order_id = (o ->> 'id')::uuid, e164 = o ->> 'e164', updated_at = now() where location_id = c.location_id;
  perform public.zella_actor_audit(auth.uid(), 'location.number_ordered', 'location', c.location_id, c.business_id, null,
    jsonb_build_object('number_order_id', o ->> 'id', 'location_id', c.location_id, 'reason', btrim(p_reason)));
  return jsonb_build_object('location_id', c.location_id, 'status', 'ordered', 'number_order_id', o ->> 'id', 'order_status', o ->> 'status');
end $$;
revoke all on function public.zella_location_number_order(uuid, text, text, uuid) from public, anon;
grant execute on function public.zella_location_number_order(uuid, text, text, uuid) to authenticated;

-- the ordered number lands at its location (fires before zella_location_fill: chosen_number < fill)
create or replace function public.zella_location_chosen_number_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare c public.location_number_choices;
begin
  if new.location_id is not null then return new; end if;
  -- the location first, then its choice (the order a test call and a close take them, so they never deadlock): found
  -- without a lock, then locked and read again
  select * into c from public.location_number_choices where business_id = new.business_id and e164 = new.e164 and status = 'ordered';
  if c.location_id is null then return new; end if;
  -- the lock a close holds: a close in flight finishes first. A number that arrives after its location closed goes to the
  -- main location (zella_location_fill), as an extra number the owner can move, never to the closed one
  perform 1 from public.locations l where l.id = c.location_id for share;
  select * into c from public.location_number_choices where location_id = c.location_id and business_id = new.business_id and e164 = new.e164 and status = 'ordered' for update;
  if c.location_id is null then return new; end if;
  if (select l.status from public.locations l where l.id = c.location_id) = 'closed' then
    update public.location_number_choices set status = 'assigned', updated_at = now() where location_id = c.location_id;
    return new;
  end if;
  new.location_id := c.location_id;
  update public.location_number_choices set status = 'assigned', updated_at = now() where location_id = c.location_id;
  return new;
end $$;
revoke all on function public.zella_location_chosen_number_trg() from public, anon, authenticated;
drop trigger if exists zella_location_chosen_number on public.business_phone_numbers;
create trigger zella_location_chosen_number before insert on public.business_phone_numbers for each row execute function public.zella_location_chosen_number_trg();

-- every change to a choice is a new revision; a test call request records the revision it was asked for, reading the
-- choice row under a share lock (a change still in flight finishes first), so only that revision can be verified by it
create or replace function public.zella_location_choice_revision_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- the passed test call verifying this same forwarding is not a change of choice: it keeps its revision, so that test
  -- still counts for the go-live test call step (only a test of the current revision does)
  if old.status = 'forward_unverified' and new.status = 'forward_verified' and new.mode = old.mode and new.e164 is not distinct from old.e164 then
    return new;
  end if;
  new.revision := old.revision + 1;
  return new;
end $$;
revoke all on function public.zella_location_choice_revision_trg() from public, anon, authenticated;
drop trigger if exists zella_location_choice_revision on public.location_number_choices;
create trigger zella_location_choice_revision before update on public.location_number_choices for each row execute function public.zella_location_choice_revision_trg();
alter table public.location_test_calls add column if not exists choice_revision integer;
create or replace function public.zella_location_test_call_choice_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  select c.revision into new.choice_revision from public.location_number_choices c where c.location_id = new.location_id for share;
  return new;
end $$;
revoke all on function public.zella_location_test_call_choice_trg() from public, anon, authenticated;
drop trigger if exists zella_location_test_call_choice on public.location_test_calls;
create trigger zella_location_test_call_choice before insert on public.location_test_calls for each row execute function public.zella_location_test_call_choice_trg();

-- a passed setup test call verifies the location's forwarding
create or replace function public.zella_location_forward_verified_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'passed' and old.status is distinct from 'passed' then
    -- only the choice the test call was asked for: a forwarding changed after the request needs its own test call
    update public.location_number_choices set status = 'forward_verified', verified_at = now(), updated_at = now()
     where location_id = new.location_id and status = 'forward_unverified' and revision = new.choice_revision;
  end if;
  return null;
end $$;
revoke all on function public.zella_location_forward_verified_trg() from public, anon, authenticated;
drop trigger if exists zella_location_forward_verified on public.location_test_calls;
create trigger zella_location_forward_verified after update of status on public.location_test_calls for each row execute function public.zella_location_forward_verified_trg();

-- a location's forwarded number is another business's (its Zella Voice number, or a number it chose to forward): server
-- only, read by zella_location_test_call_request before any test call is asked for; never shown to a business
create or replace function public.zella_location_number_clash(p_location uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.location_number_choices c
                  where c.location_id = p_location and c.mode = 'forward' and c.e164 is not null
                    and (exists (select 1 from public.business_phone_numbers n where n.e164 = c.e164 and n.business_id <> c.business_id)
                         or exists (select 1 from public.location_number_choices o where o.e164 = c.e164 and o.business_id <> c.business_id)));
$$;
revoke all on function public.zella_location_number_clash(uuid) from public, anon, authenticated;

-- a closed location's number order that isn't placed yet (asked for, or approved) is cancelled, so it can't be bought
-- (owner decision, 4 Dec 2026; the same as the extra number add on): placing, done and being-checked orders are left
-- alone (a number that still arrives lands at the main location). Each is audited telephony.number_order_cancelled
create or replace function public.zella_location_closed_orders_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare o record;
begin
  if new.status <> 'closed' or old.status = 'closed' then return null; end if;
  for o in update public.number_orders n set status = 'cancelled', decided_by = auth.uid(), decided_at = now(),
                  decision_reason = 'The location was closed', updated_at = now()
            from public.location_number_choices c, (select x.id, x.status from public.number_orders x
                                                     join public.location_number_choices y on y.number_order_id = x.id
                                                    where y.location_id = new.id and x.status in ('requested', 'approved') for update of x) w
           where c.location_id = new.id and n.id = c.number_order_id and n.id = w.id
           returning n.id, n.business_id, w.status as was loop
    perform public.zella_actor_audit(auth.uid(), 'telephony.number_order_cancelled', 'number_order', o.id, o.business_id,
      jsonb_build_object('status', o.was), jsonb_build_object('status', 'cancelled', 'reason', 'The location was closed'));
  end loop;
  return null;
end $$;
revoke all on function public.zella_location_closed_orders_trg() from public, anon, authenticated;
drop trigger if exists zella_location_closed_orders on public.locations;
create trigger zella_location_closed_orders after update of status on public.locations for each row execute function public.zella_location_closed_orders_trg();

-- 5. the go-live number step waits for a forwarding's test call
do $$
declare d text := pg_get_functiondef('public.zella_location_go_live_steps(uuid)'::regprocedure);
  v_old constant text := 'where n.business_id = l.business_id and n.location_id = l.id and n.status = ''active'') then ''done'' else ''to_do'' end);';
  v_new constant text := 'where n.business_id = l.business_id and n.location_id = l.id and n.status = ''active'')
          and not exists (select 1 from public.location_number_choices c where c.location_id = l.id
                           and c.status in (''forward_unverified'', ''waiting_for_order'', ''ordered'')) then ''done'' else ''to_do'' end,
          ''detail'', (select c.status from public.location_number_choices c where c.location_id = l.id));   /* zella_location_numbers */';
  -- the test call step: only a test asked for the current choice counts (a changed choice, or a new number assigned, is a new revision)
  v_old2 constant text := 'select t.status into v_tc from public.location_test_calls t where t.location_id = l.id order by t.seq desc limit 1;';
  v_new2 constant text := 'select case when t.status = ''passed'' and t.choice_revision is distinct from (select c.revision from public.location_number_choices c where c.location_id = l.id)
               then ''stale'' else t.status end into v_tc from public.location_test_calls t where t.location_id = l.id order by t.seq desc limit 1;';
begin
  if position('/* zella_location_numbers */' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, v_old, ''))) / length(v_old) <> 1 then raise exception 'VERSION_MISMATCH: zella_location_go_live_steps block not found once'; end if;
  if (length(d) - length(replace(d, v_old2, ''))) / length(v_old2) <> 1 then raise exception 'VERSION_MISMATCH: zella_location_go_live_steps test call line not found once'; end if;
  execute replace(replace(d, v_old, v_new), v_old2, v_new2);
end $$;

commit;
