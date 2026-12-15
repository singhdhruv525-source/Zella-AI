-- Zella Voice: number orders per business (owner, 14 Dec 2026: "They can have two number if they purchase" and "Our
-- pricing plans includes that"; SCL-1, NN-6, ARC-7, UX-3).
-- Before this file zella_number_orders_list(actor, limit) returned only the 50 newest orders of all businesses, so once
-- 50 newer orders existed elsewhere a business's own open purchase dropped out of it and the setup panel offered
-- "Pick a free number and ask" again; nothing stopped a second open purchase of the business's main number; and a purchase
-- beyond the plan's number allowance could be asked for, approved and bought at Telnyx, failing only when the number was
-- made active (zella_phone_capacity_trg, PHONE_NUMBER_LIMIT_REACHED).
--   1. number_orders.purpose (new, nullable text): what a purchase is for: main (the business's own number), extra
--      (the extra phone number add-on) or location (a location's own number); null for a release. Existing purchases are
--      classified once: extra when the add-on asked for it (its reason starts "Extra phone number add on"), location
--      when a location asked for it (location_number_choices links it, or its location.number_ordered audit row names
--      it), otherwise main. Check constraint number_orders_purpose_check.
--   2. zella_number_order_request(..., p_purpose text default 'main', p_replacement boolean default false,
--      p_replacement_reason text default null) replaces the seven argument version (dropped in
--      the same transaction, so no second overload; every existing caller reaches the new one unchanged, a plain purchase
--      is main). zella_addons_request_numbers asks with 'extra' and zella_location_number_order with 'location'.
--      A key used again must be the same request, purpose, business, reason and Vapi number id included, compared as
--      stored (trimmed); KEY_REUSED otherwise, also for one that arrives at the same moment (its insert meets the key).
--      A second open (requested, approved, placing, needs_check) main purchase for the same business is refused:
--      BUSINESS_MAIN_ORDER_OPEN. Extra and location purchases are allowed alongside it. Two main purchases open before
--      this file are kept, but only one is approved and bought: approval is refused while another main one is approved,
--      being bought, needs a check or is bought with its number not in Zella Voice yet, and the claim while another is
--      being bought, needs a check or is bought (BUSINESS_MAIN_ORDER_OPEN).
--   5. A second main number (owner, 15 Dec 2026): while the business has an active main number of its own
--      (zella_business_has_main_number, the setup panel's rule), a main purchase is approved and bought only when it was
--      asked for as a replacement (number_orders.replacement, with replacement_reason of 5 to 300 characters, check
--      number_orders_replacement_check): BUSINESS_HAS_MAIN_NUMBER otherwise, at approval and at the claim. A replacement
--      without a valid reason is refused when asked (REPLACEMENT_REASON_REQUIRED), and only a main purchase can be one
--      (REPLACEMENT_MAIN_ONLY).
--   3. The plan's number allowance (plan plus add-ons, zella_entitlement_allows 'phone_numbers', the one rule) is
--      checked when a purchase is asked for, again when it is approved and again just before it is bought (claim):
--      active numbers + purchases on their way (zella_number_order_fits: open ones, and completed ones whose number
--      isn't in Zella Voice yet; never one whose number is already active) + 1 must fit, otherwise
--      PHONE_NUMBER_LIMIT_REACHED, the code activation already uses. A business with no current subscription (in setup,
--      for example) is not limited, as zella_entitlement_allows already decides. The add-on's own rows are saved before
--      its orders are asked for, so its extra numbers already count. A request, an approval, a placing and a number made
--      active (zella_number_capacity_lock, sql/zella_admin_number_assign.sql) all take the business's
--      zella_phone_capacity lock, after the number's own lock, so no two of them can take the same last slot.
--   4. zella_number_orders_list(actor, limit, business) replaces zella_number_orders_list(actor, limit): with a business,
--      only that business's orders, newest first, with the same limit (1 to 200, 50 by default; BUSINESS_NOT_FOUND for a
--      business that doesn't exist); without one (or a null
--      one) the newest of all, as before. Each row also carries purpose. Served by number_orders_biz_id_key.
-- Every replaced function must be exactly production's version, or already this file's; otherwise VERSION_MISMATCH and
-- nothing changes. Each is archived first (zella_function_archive). Adds the trigger zella_number_orders_reserved on
-- business_phone_numbers (3, a purchase holds its slot from the claim). Writes: the column, its check and the one time
-- classification of existing purchases (number_orders.purpose), and the archive rows. Safe to run twice. Read committed,
-- under the zella_schema_change lock. Needs the owner's approval (NN-4); apply it before deploying the
-- owner-provision-business edge function that passes a business. Verify: tests/number_orders_per_business/run.sh.
-- Rollback: sql/rollback/zella_number_orders_per_business_rollback.sql (exact; ROLLBACK_DRIFT if a function changed or
-- was dropped after this file).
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
declare f record; v_old text; v_new text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.number_orders') is null
     or to_regclass('public.location_number_choices') is null or to_regclass('public.business_phone_numbers') is null
     or to_regclass('public.audit_logs') is null or to_regclass('public.locations') is null or to_regprocedure('public.zella_location_main(uuid)') is null or to_regclass('public.released_phone_numbers') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regprocedure('public.zella_entitlement_allows(uuid,text,numeric)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- new: absent, or exactly this file's
  if to_regprocedure('public.zella_number_order_fits(uuid,uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_number_order_fits(uuid,uuid)'))) <> 'e94da648b3d0f15ecab65c64d67e2768' then
    raise exception 'VERSION_MISMATCH: zella_number_order_fits exists and is not this file''s version';
  end if;
  if to_regprocedure('public.zella_business_has_main_number(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_business_has_main_number(uuid)'))) <> '6b06ac66f789e1078d7474d53c11cad8' then
    raise exception 'VERSION_MISMATCH: zella_business_has_main_number exists and is not this file''s version';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'number_orders'
               and ((column_name = 'replacement' and data_type <> 'boolean') or (column_name = 'replacement_reason' and data_type <> 'text'))) then
    raise exception 'VERSION_MISMATCH: number_orders.replacement or replacement_reason exists and is not this file''s';
  end if;
  if to_regprocedure('public.zella_number_orders_reserved_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_number_orders_reserved_trg()'))) <> '0b90face54642d96749099b3e486e95f' then
    raise exception 'VERSION_MISMATCH: zella_number_orders_reserved_trg exists and is not this file''s version';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_number_orders_reserved'
               and (md5(pg_get_triggerdef(oid)) <> '84c1045c14b9b2211aab22a1dbead7e0' or tgenabled <> 'O')) then
    raise exception 'VERSION_MISMATCH: the trigger zella_number_orders_reserved exists and is not this file''s';
  end if;
  -- the capacity lock it runs after (sql/zella_admin_number_assign.sql, applied)
  if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_number_capacity_lock' and tgenabled = 'O') then
    raise exception 'VERSION_MISMATCH: the trigger zella_number_capacity_lock is missing or not enabled';
  end if;
  -- a new signature in place of an old one: production's old one and no new one, or (a second run) only this file's
  for f in select * from (values
      ('public.zella_number_orders_list(uuid,integer)', 'c25a1977dc4dad1a8457a033e24baa96', 'public.zella_number_orders_list(uuid,integer,uuid)', '7ad690bfbdf14f324c7ab877f1d4e060'),
      ('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)', '6b077df156b56b6b2f12e89b926ff295',
       'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text)', '05c4c692b6e6ae69ba6301dc035a81c1')) v(old_sig, was, new_sig, want) loop
    v_old := md5(pg_get_functiondef(to_regprocedure(f.old_sig)));
    v_new := md5(pg_get_functiondef(to_regprocedure(f.new_sig)));
    if not ((v_old = f.was and v_new is null) or (v_old is null and v_new = f.want)) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against, or already this file''s', f.old_sig;
    end if;
  end loop;
  -- replaced in place: production's version (sql/zella_number_order_approvers.sql, sql/zella_business_addons.sql,
  -- sql/zella_location_numbers.sql; no pending file changes them), or already this file's
  for f in select * from (values
      ('public.zella_number_order_decide(uuid,uuid,boolean,text)', '87881845d2ef72610b9784522a970e9a', '7784037f63b3a3ae4736eec1c6da282e'),
      ('public.zella_number_order_claim(uuid,uuid)', 'a1a434572c60e6295af080c577150026', '1a355c2978a83e3568ed600462f9012b'),
      ('public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'f0b8d2bcf3aaffeca28fd1a0de901e7a', 'bdf882e763def918120b1d4ff7b6dc91'),
      ('public.zella_location_number_order(uuid,text,text,uuid)', '3cb0211e8dd2c342fcb2171ff2c730d0', '603007060db9ac2099c12e9655127600')) v(sig, was, want) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) not in (f.was, f.want) then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against', f.sig;
    end if;
  end loop;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'number_orders' and column_name = 'purpose' and data_type <> 'text') then
    raise exception 'VERSION_MISMATCH: number_orders.purpose exists and is not this file''s';
  end if;
end $$;

-- archive what is replaced (first run only: the archive keeps production's version)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_number_orders_per_business', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_number_orders_list(uuid,integer)', 'public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)',
                    'public.zella_number_order_decide(uuid,uuid,boolean,text)', 'public.zella_number_order_claim(uuid,uuid)',
                    'public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'public.zella_location_number_order(uuid,text,text,uuid)']) s
 where to_regprocedure(s) is not null
   and md5(pg_get_functiondef(to_regprocedure(s))) in ('c25a1977dc4dad1a8457a033e24baa96', '6b077df156b56b6b2f12e89b926ff295', '87881845d2ef72610b9784522a970e9a',
                                                       'a1a434572c60e6295af080c577150026', 'f0b8d2bcf3aaffeca28fd1a0de901e7a', '3cb0211e8dd2c342fcb2171ff2c730d0')
on conflict (migration, signature) do nothing;

-- 1. what a purchase is for, and the one time classification of the purchases there are
alter table public.number_orders add column if not exists purpose text;
update public.number_orders o
   set purpose = case
     when o.request_reason like 'Extra phone number add on%' then 'extra'
     when exists (select 1 from public.location_number_choices c where c.number_order_id = o.id)
       or exists (select 1 from public.audit_logs a where a.business_id = o.business_id and a.action = 'location.number_ordered'
                    and a.new_data ->> 'number_order_id' = o.id::text) then 'location'
     else 'main' end
 where o.kind = 'purchase' and o.purpose is null;
-- a main number purchase asked for as a replacement of the business's main number, with its reason (owner, 15 Dec 2026)
alter table public.number_orders add column if not exists replacement boolean not null default false;
alter table public.number_orders add column if not exists replacement_reason text;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.number_orders'::regclass and conname = 'number_orders_replacement_check') then
    alter table public.number_orders add constraint number_orders_replacement_check
      check ((not replacement and replacement_reason is null)
             or (replacement and kind = 'purchase' and purpose = 'main' and char_length(replacement_reason) between 5 and 300));
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.number_orders'::regclass and conname = 'number_orders_purpose_check') then
    alter table public.number_orders add constraint number_orders_purpose_check
      check (purpose is null or (kind = 'purchase' and purpose in ('main', 'extra', 'location')));
  end if;
end $$;

drop function if exists public.zella_number_order_request(uuid, text, text, uuid, text, text, uuid);
drop function if exists public.zella_number_orders_list(uuid, integer);

-- 3. the plan's number allowance, as one rule: zella_entitlement_allows counts the business's active numbers
--    (zella_usage_counts); its purchases still on their way are added here, plus the one being asked for or placed:
--    open ones, and completed ones whose number has not been added to Zella Voice yet (bought at Telnyx, so already
--    paid for; CodeAnt on #832). A completed purchase is settled once its number is in business_phone_numbers (for any
--    business, in any state: from then on that row is what counts), or was released after it was bought. Never p_order
--    itself, and never one whose number is already active for the business, so nothing is counted twice.
create or replace function public.zella_number_order_fits(p_business uuid, p_order uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.zella_entitlement_allows(p_business, 'phone_numbers', 1 + (
    select count(*) from public.number_orders x
     where x.business_id = p_business and x.kind = 'purchase' and x.id is distinct from p_order
       and (x.status in ('requested', 'approved', 'placing', 'needs_check')
            or (x.status = 'completed'
                and not exists (select 1 from public.business_phone_numbers n where n.e164 = x.e164)
                and not exists (select 1 from public.released_phone_numbers r where r.e164 = x.e164 and r.released_at >= x.created_at)
                and not exists (select 1 from public.number_orders r where r.kind = 'release' and r.e164 = x.e164
                                  and r.status = 'completed' and r.created_at >= x.created_at)))
       and not exists (select 1 from public.business_phone_numbers n where n.business_id = p_business and n.e164 = x.e164 and n.status = 'active')));
$$;

-- 5. the business's own main number (owner, 15 Dec 2026), the setup panel's rule (businessNumberProgress in
--    web/src/admin/numberOrders.js, business_detail's main flag): an active number of the business with no location,
--    on its main location (zella_location_main), or on any location when it has no main location; and not one an extra
--    or location purchase bought (the newest purchase of that number for the business says what it was for; a number
--    with none counts as main).
create or replace function public.zella_business_has_main_number(p_business uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.business_phone_numbers n
     where n.business_id = p_business and n.status = 'active'
       and (n.location_id is null or public.zella_location_main(p_business) is null or n.location_id = public.zella_location_main(p_business))
       and coalesce((select coalesce(x.purpose, 'main') from public.number_orders x
                      where x.business_id = p_business and x.kind = 'purchase' and x.e164 = n.e164
                      order by x.created_at desc limit 1), 'main') = 'main');
$$;

-- 3. and from the claim until the order completes or fails, the purchase holds its slot against every other number
--    made active (a hand assignment, another order's number, a paused number switched on): an active number added,
--    switched on or moved in must fit with the purchases being bought (placing), waiting for a check (needs_check) or
--    bought and not in Zella Voice yet (completed), as zella_number_order_fits counts them: never its own purchase,
--    nor one whose number is already active for the business. zella_number_capacity_lock runs first (its name sorts
--    before this one), so this reads under the business's capacity lock, the one the claim takes;
--    zella_phone_capacity_trg still checks the active numbers alone (CodeAnt on #832). PHONE_NUMBER_LIMIT_REACHED, as the
--    plan limit always says.
create or replace function public.zella_number_orders_reserved_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'active' and new.business_id is not null
     and (tg_op = 'INSERT' or old.status is distinct from 'active' or old.business_id is distinct from new.business_id)
     and not public.zella_entitlement_allows(new.business_id, 'phone_numbers', 1 + (
       select count(*) from public.number_orders x
        where x.business_id = new.business_id and x.kind = 'purchase' and x.e164 is distinct from new.e164
          and (x.status in ('placing', 'needs_check')
               or (x.status = 'completed'
                   and not exists (select 1 from public.business_phone_numbers n where n.e164 = x.e164)
                   and not exists (select 1 from public.released_phone_numbers r where r.e164 = x.e164 and r.released_at >= x.created_at)
                   and not exists (select 1 from public.number_orders r where r.kind = 'release' and r.e164 = x.e164
                                     and r.status = 'completed' and r.created_at >= x.created_at)))
          -- one whose number is already active for the business counts once, as that number
          and not exists (select 1 from public.business_phone_numbers n where n.business_id = new.business_id and n.e164 = x.e164 and n.status = 'active'))) then
    raise exception 'PHONE_NUMBER_LIMIT_REACHED';
  end if;
  return new;
end $$;
-- business_phone_numbers routes every inbound call (AI-12): wait at most 2 seconds for it; CREATE OR REPLACE TRIGGER
-- takes share row exclusive, so a re-run never waits behind a reader
set local lock_timeout = '2s';
create or replace trigger zella_number_orders_reserved before insert or update of status, business_id on public.business_phone_numbers
  for each row execute function public.zella_number_orders_reserved_trg();
set local lock_timeout = '3s';

-- 2 and 3. the request records what the purchase is for (main by default; releases have none), refuses a second open
-- main number order for the business, and refuses a purchase beyond the plan's number allowance
create or replace function public.zella_number_order_request(p_actor uuid, p_kind text, p_e164 text, p_business uuid, p_vapi_id text,
                                                            p_reason text, p_key uuid, p_purpose text default 'main',
                                                            p_replacement boolean default false, p_replacement_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.number_orders; v_reason text := left(btrim(coalesce(p_reason, '')), 300); v_e164 text := regexp_replace(coalesce(p_e164, ''), '[\s()-]', '', 'g');
  v_purpose text := case when p_kind = 'purchase' then coalesce(p_purpose, 'main') end;
  v_replacement boolean := coalesce(p_replacement, false);
  v_replacement_reason text := case when coalesce(p_replacement, false) then btrim(coalesce(p_replacement_reason, '')) end;
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  if p_key is null then raise exception 'KEY_REQUIRED'; end if;
  select * into o from public.number_orders where idempotency_key = p_key;
  if o.id is not null then
    -- the same request, purpose, business, reason, Vapi number id and replacement included (as stored, trimmed): a key reused for
    -- another one is refused, never answered with the old order as if the new one was made (CodeAnt on #832)
    if o.requested_by <> p_actor or o.kind <> p_kind or o.e164 <> v_e164 or o.purpose is distinct from v_purpose
       or o.business_id is distinct from p_business or o.request_reason is distinct from v_reason
       or o.vapi_phone_number_id is distinct from nullif(btrim(coalesce(p_vapi_id, '')), '')
       or o.replacement is distinct from v_replacement or o.replacement_reason is distinct from v_replacement_reason then
      raise exception 'KEY_REUSED';
    end if;
    return to_jsonb(o) || jsonb_build_object('repeated', true);
  end if;
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  if p_kind not in ('purchase', 'release') then raise exception 'INVALID_KIND'; end if;
  if v_purpose is not null and v_purpose not in ('main', 'extra', 'location') then raise exception 'INVALID_PURPOSE'; end if;
  -- a replacement of the business's main number (owner, 15 Dec 2026): a main number purchase only, with its reason
  if v_replacement and v_purpose is distinct from 'main' then raise exception 'REPLACEMENT_MAIN_ONLY'; end if;
  if v_replacement and char_length(v_replacement_reason) not between 5 and 300 then raise exception 'REPLACEMENT_REASON_REQUIRED'; end if;
  if v_e164 !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'INVALID_NUMBER'; end if;
  if p_business is not null and not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  -- the number's lock first (an assignment of the number takes the same one, zella_number_assign_guard), then, for a
  -- purchase for a business, the business's capacity lock (the order a number made active takes them,
  -- zella_number_capacity_lock in sql/zella_admin_number_assign.sql): one request, approval, placing or activation at a
  -- time, so two can't both take the same number or the same last slot. Everything about the number and the business
  -- is read after them, so an assignment or an order that committed while this waited is seen (CodeAnt on #832).
  perform pg_advisory_xact_lock(hashtextextended('zella_number:' || v_e164, 0));
  if v_purpose is not null and p_business is not null then
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_capacity:' || p_business::text, 0));
  end if;
  -- a retry with the same key that finished while this one waited
  select * into o from public.number_orders where idempotency_key = p_key;
  if o.id is not null then
    if o.requested_by <> p_actor or o.kind <> p_kind or o.e164 <> v_e164 or o.purpose is distinct from v_purpose
       or o.business_id is distinct from p_business or o.request_reason is distinct from v_reason
       or o.vapi_phone_number_id is distinct from nullif(btrim(coalesce(p_vapi_id, '')), '')
       or o.replacement is distinct from v_replacement or o.replacement_reason is distinct from v_replacement_reason then
      raise exception 'KEY_REUSED';
    end if;
    return to_jsonb(o) || jsonb_build_object('repeated', true);
  end if;
  if exists (select 1 from public.business_phone_numbers where e164 = v_e164) then
    raise exception '%', case when p_kind = 'release' then 'RELEASE_IN_USE' else 'ALREADY_OURS' end;
  end if;
  if exists (select 1 from public.number_orders where e164 = v_e164 and status in ('requested', 'approved', 'placing', 'needs_check')) then
    raise exception 'ORDER_OPEN';
  end if;
  if v_purpose is not null and p_business is not null then
    if v_purpose = 'main' and exists (select 1 from public.number_orders x where x.business_id = p_business and x.kind = 'purchase'
         and coalesce(x.purpose, 'main') = 'main' and x.status in ('requested', 'approved', 'placing', 'needs_check')) then
      raise exception 'BUSINESS_MAIN_ORDER_OPEN';
    end if;
    if not public.zella_number_order_fits(p_business, null) then raise exception 'PHONE_NUMBER_LIMIT_REACHED'; end if;
  end if;
  -- a request with the same key that committed meanwhile without sharing a lock with this one (another number): the
  -- same replay check, never the unique key error (CodeAnt on #832)
  begin
    insert into public.number_orders (kind, e164, business_id, vapi_phone_number_id, idempotency_key, requested_by, request_reason, purpose,
                                      replacement, replacement_reason)
    values (p_kind, v_e164, p_business, nullif(btrim(coalesce(p_vapi_id, '')), ''), p_key, p_actor, v_reason, v_purpose,
            v_replacement, v_replacement_reason)
    returning * into o;
  exception when unique_violation then
    select * into o from public.number_orders where idempotency_key = p_key;
    if o.id is null then raise; end if;
    if o.requested_by <> p_actor or o.kind <> p_kind or o.e164 <> v_e164 or o.purpose is distinct from v_purpose
       or o.business_id is distinct from p_business or o.request_reason is distinct from v_reason
       or o.vapi_phone_number_id is distinct from nullif(btrim(coalesce(p_vapi_id, '')), '')
       or o.replacement is distinct from v_replacement or o.replacement_reason is distinct from v_replacement_reason then
      raise exception 'KEY_REUSED';
    end if;
    return to_jsonb(o) || jsonb_build_object('repeated', true);
  end;
  perform public.zella_actor_audit(p_actor, 'telephony.number_order_requested', 'number_order', o.id, o.business_id, null,
    jsonb_build_object('kind', o.kind, 'e164', o.e164, 'reason', o.request_reason, 'purpose', o.purpose,
                       'replacement', o.replacement, 'replacement_reason', o.replacement_reason));
  return to_jsonb(o) || jsonb_build_object('repeated', false);
end $$;

-- 3. approving a purchase checks the allowance again (the plan may have changed since it was asked for)
create or replace function public.zella_number_order_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.number_orders; v_reason text := left(btrim(coalesce(p_reason, '')), 300);
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_number_order_approvers: the owner or the partner */
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  -- the number's lock, then the business's capacity lock, before the order's row (the order a request, a placing and a
  -- number made active take them)
  select * into o from public.number_orders where id = p_id;
  if p_approve and o.kind = 'purchase' and o.business_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('zella_number:' || o.e164, 0));
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_capacity:' || o.business_id::text, 0));
  end if;
  select * into o from public.number_orders where id = p_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status <> 'requested' then raise exception 'NOT_PENDING'; end if;
  if o.requested_by = p_actor then raise exception 'SECOND_PERSON_REQUIRED'; end if;
  if p_approve and o.kind = 'purchase' and o.business_id is not null and not public.zella_number_order_fits(o.business_id, o.id) then
    raise exception 'PHONE_NUMBER_LIMIT_REACHED';
  end if;
  -- one main number on its way per business: two main purchases open before zella_number_orders_per_business are kept,
  -- so approving one is refused while another main one is approved, being bought, needs a check, or is bought and its
  -- number not in Zella Voice yet (a requested one doesn't block, so either can be approved first; under the capacity
  -- lock above, so two approvals can't both pass; CodeAnt on #832)
  if p_approve and o.kind = 'purchase' and o.business_id is not null and coalesce(o.purpose, 'main') = 'main' and exists (select 1 from public.number_orders x
        where x.business_id = o.business_id and x.kind = 'purchase' and x.id <> o.id and coalesce(x.purpose, 'main') = 'main'
          and (x.status in ('approved', 'placing', 'needs_check')
               or (x.status = 'completed'
                   and not exists (select 1 from public.business_phone_numbers n where n.e164 = x.e164)
                   and not exists (select 1 from public.released_phone_numbers r where r.e164 = x.e164 and r.released_at >= x.created_at)
                   and not exists (select 1 from public.number_orders r where r.kind = 'release' and r.e164 = x.e164
                                     and r.status = 'completed' and r.created_at >= x.created_at)))) then
    raise exception 'BUSINESS_MAIN_ORDER_OPEN';
  end if;
  -- a second main number while the business has one is approved only as a replacement, with its reason (owner, 15 Dec
  -- 2026; zella_business_has_main_number is the setup panel's rule)
  if p_approve and o.kind = 'purchase' and o.business_id is not null and coalesce(o.purpose, 'main') = 'main' and not o.replacement
     and public.zella_business_has_main_number(o.business_id) then
    raise exception 'BUSINESS_HAS_MAIN_NUMBER';
  end if;
  update public.number_orders set status = case when p_approve then 'approved' else 'rejected' end, decided_by = p_actor, decided_at = now(),
         decision_reason = v_reason, updated_at = now()
   where id = o.id returning * into o;
  perform public.zella_actor_audit(p_actor, case when p_approve then 'telephony.number_order_approved' else 'telephony.number_order_rejected' end,
    'number_order', o.id, o.business_id, jsonb_build_object('status', 'requested'),
    jsonb_build_object('status', o.status, 'kind', o.kind, 'e164', o.e164, 'reason', v_reason));
  return to_jsonb(o);
end $$;

-- 3. and once more just before it is bought: nothing is sent to Telnyx for a purchase that no longer fits
create or replace function public.zella_number_order_claim(p_actor uuid, p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.number_orders;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_number_order_approvers: the owner or the partner */
  select * into o from public.number_orders where id = p_id;
  if o.id is null then raise exception 'NOT_APPROVED'; end if;
  -- a release is placed only while the number isn't assigned in Zella Voice (the same lock as an assignment)
  perform pg_advisory_xact_lock(hashtextextended('zella_number:' || o.e164, 0));
  -- then the business's capacity lock (as a number made active takes it), and the allowance once more
  if o.kind = 'purchase' and o.business_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('zella_phone_capacity:' || o.business_id::text, 0));
    if o.status = 'approved' and o.decided_by = p_actor and not public.zella_number_order_fits(o.business_id, o.id) then
      raise exception 'PHONE_NUMBER_LIMIT_REACHED';
    end if;
    -- two main purchases approved before zella_number_orders_per_business: only one is bought; the other is refused
    -- while that one is being bought, needs a check, or is bought and its number not in Zella Voice yet (CodeAnt on #832)
    if o.status = 'approved' and o.decided_by = p_actor and coalesce(o.purpose, 'main') = 'main' and exists (select 1 from public.number_orders x
        where x.business_id = o.business_id and x.kind = 'purchase' and x.id <> o.id and coalesce(x.purpose, 'main') = 'main'
          and (x.status in ('placing', 'needs_check')
               or (x.status = 'completed'
                   and not exists (select 1 from public.business_phone_numbers n where n.e164 = x.e164)
                   and not exists (select 1 from public.released_phone_numbers r where r.e164 = x.e164 and r.released_at >= x.created_at)
                   and not exists (select 1 from public.number_orders r where r.kind = 'release' and r.e164 = x.e164
                                     and r.status = 'completed' and r.created_at >= x.created_at)))) then
      raise exception 'BUSINESS_MAIN_ORDER_OPEN';
    end if;
    -- and bought only while the business still has no main number of its own, unless it is a replacement (owner, 15 Dec
    -- 2026): a number assigned by hand after the approval stops it here, before anything is sent to Telnyx
    if o.status = 'approved' and o.decided_by = p_actor and coalesce(o.purpose, 'main') = 'main' and not o.replacement
       and public.zella_business_has_main_number(o.business_id) then
      raise exception 'BUSINESS_HAS_MAIN_NUMBER';
    end if;
  end if;
  if o.kind = 'release' and exists (select 1 from public.business_phone_numbers where e164 = o.e164) then raise exception 'RELEASE_IN_USE'; end if;
  update public.number_orders set status = 'placing', updated_at = now()
   where id = p_id and status = 'approved' and decided_by = p_actor returning * into o;
  if o.id is null then raise exception 'NOT_APPROVED'; end if;
  perform public.zella_actor_audit(p_actor, 'telephony.number_order_placing', 'number_order', o.id, o.business_id,
    jsonb_build_object('status', 'approved'), jsonb_build_object('status', 'placing', 'kind', o.kind, 'e164', o.e164));
  return to_jsonb(o);
end $$;

-- 2. the extra number add-on's orders are extra numbers, never the business's main one
create or replace function public.zella_addons_request_numbers(p_actor uuid, p_business_id uuid, p_numbers jsonb, p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n text; v_ids jsonb := '[]'; o jsonb;
begin
  for n in select x #>> '{}' from jsonb_array_elements(coalesce(p_numbers, '[]'::jsonb)) x loop
    begin
      o := public.zella_number_order_request(p_actor, 'purchase', n, p_business_id, null, 'Extra phone number add on',
                                             md5(p_business_id::text || ':' || p_key || ':' || n)::uuid, 'extra');
    exception when raise_exception then
      if sqlerrm = 'NOT_ALLOWED' then raise exception 'TELEPHONY_MANAGE_REQUIRED'; end if;
      raise;
    end;
    v_ids := v_ids || jsonb_build_object('id', o ->> 'id', 'e164', o ->> 'e164', 'status', o ->> 'status');
  end loop;
  return v_ids;
end $$;
-- 2. a location's own number is never the business's main one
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
  o := public.zella_number_order_request(auth.uid(), 'purchase', p_number, c.business_id, null, p_reason, p_key, 'location');
  update public.location_number_choices set status = 'ordered', number_order_id = (o ->> 'id')::uuid, e164 = o ->> 'e164', updated_at = now() where location_id = c.location_id;
  perform public.zella_actor_audit(auth.uid(), 'location.number_ordered', 'location', c.location_id, c.business_id, null,
    jsonb_build_object('number_order_id', o ->> 'id', 'location_id', c.location_id, 'reason', btrim(p_reason)));
  return jsonb_build_object('location_id', c.location_id, 'status', 'ordered', 'number_order_id', o ->> 'id', 'order_status', o ->> 'status');
end $$;

-- 4. the list, with an optional business
create or replace function public.zella_number_orders_list(p_actor uuid, p_limit integer default 50, p_business uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_approver boolean := public.zella_platform_is_approver(p_actor);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  if p_business is not null and not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  -- with a business, only its orders (newest first, the same limit); without one, the newest of all, as before
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kind', o.kind, 'e164', o.e164, 'business_id', o.business_id,
      'business_name', b.name, 'status', o.status, 'requested_by', o.requested_by, 'requested_by_email', ru.email, 'request_reason', o.request_reason,
      'decided_by_email', du.email, 'decided_at', o.decided_at, 'decision_reason', o.decision_reason, 'provider_order_id', o.provider_order_id,
      'provider_number_id', o.provider_number_id, 'vapi_phone_number_id', o.vapi_phone_number_id, 'error', o.error,
      'created_at', o.created_at, 'updated_at', o.updated_at,
      'can_decide', v_approver and o.status = 'requested' and o.requested_by <> p_actor,
      'can_resolve', v_approver and o.status = 'needs_check',
      'waiting_hours', case when o.status = 'requested' then floor(extract(epoch from now() - o.created_at) / 3600)::int end,
      'reminded_at', o.reminded_at, 'purpose', o.purpose) order by o.created_at desc)
    from (select * from public.number_orders x where p_business is null or x.business_id = p_business
           order by x.created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) o
    left join public.businesses b on b.id = o.business_id
    left join auth.users ru on ru.id = o.requested_by
    left join auth.users du on du.id = o.decided_by), '[]'::jsonb);
end $$;

revoke all on function public.zella_number_order_fits(uuid, uuid) from public, anon, authenticated;
revoke all on function public.zella_number_orders_reserved_trg() from public, anon, authenticated;
revoke all on function public.zella_business_has_main_number(uuid) from public, anon, authenticated;
revoke all on function public.zella_number_order_request(uuid, text, text, uuid, text, text, uuid, text, boolean, text) from public, anon, authenticated;
grant execute on function public.zella_number_order_request(uuid, text, text, uuid, text, text, uuid, text, boolean, text) to service_role;
revoke all on function public.zella_number_orders_list(uuid, integer, uuid) from public, anon, authenticated;
grant execute on function public.zella_number_orders_list(uuid, integer, uuid) to service_role;

-- every function is now exactly this file's, and the old signatures are gone
do $$
declare f record;
begin
  if to_regprocedure('public.zella_number_orders_list(uuid,integer)') is not null
     or to_regprocedure('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)') is not null then
    raise exception 'VERSION_MISMATCH: an old signature is still there after applying this file';
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_number_orders_reserved'
                   and tgenabled = 'O' and tgfoid = 'public.zella_number_orders_reserved_trg()'::regprocedure
                   and md5(pg_get_triggerdef(oid)) = '84c1045c14b9b2211aab22a1dbead7e0') then
    raise exception 'VERSION_MISMATCH: the trigger zella_number_orders_reserved is missing after applying this file';
  end if;
  for f in select * from (values
      ('public.zella_number_order_fits(uuid,uuid)', 'e94da648b3d0f15ecab65c64d67e2768'),
      ('public.zella_number_orders_reserved_trg()', '0b90face54642d96749099b3e486e95f'),
      ('public.zella_business_has_main_number(uuid)', '6b06ac66f789e1078d7474d53c11cad8'),
      ('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text)', '05c4c692b6e6ae69ba6301dc035a81c1'),
      ('public.zella_number_order_decide(uuid,uuid,boolean,text)', '7784037f63b3a3ae4736eec1c6da282e'),
      ('public.zella_number_order_claim(uuid,uuid)', '1a355c2978a83e3568ed600462f9012b'),
      ('public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'bdf882e763def918120b1d4ff7b6dc91'),
      ('public.zella_location_number_order(uuid,text,text,uuid)', '603007060db9ac2099c12e9655127600'),
      ('public.zella_number_orders_list(uuid,integer,uuid)', '7ad690bfbdf14f324c7ab877f1d4e060')) v(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) is distinct from f.want then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.sig;
    end if;
  end loop;
end $$;
commit;
