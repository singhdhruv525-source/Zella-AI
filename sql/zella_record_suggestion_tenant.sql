-- Zella Voice: a booking's suggested record can only be one of the same business's records, and only the database sets
-- it (tenant isolation audit F-03, Sev1; owner, 5 Dec 2026, D-169; docs/TENANT_ISOLATION_AUDIT.md).
--
-- WHY: appointments.record_suggested_id points at crm_records by a single column key (sql/zella_appointment_records.sql).
-- Signed in members may update appointments directly (row security checks the row's own business only), and the
-- trigger zella_appointment_record_trg does not run when only record_suggested_id changes. So a manager of Business A
-- could set A's booking's suggestion to a record of Business B, and zella_appointments_needing_record, which reads the
-- suggested record by its ID alone, then returned B's record ID and title to A (NN-1, TEN-3, TEN-5). Proven on the
-- isolated copy: tests/tenant_isolation/proof_test.sql case F-03.
--
-- WHAT:
--   1. zella_appointment_record_trg owns the suggestion. It now also runs when record_suggested_id or business_id
--      changes. On an update the suggestion keeps its stored value whoever writes it (a person, the API or server
--      code): it is cleared when the customer, the linked record or the business changes, and is never set from
--      outside (only the foreign key's own cleanup clears it, once the suggested record is deleted). On an insert it is computed from the booking's own business, as before, and a value sent in is
--      dropped. A business change also checks the linked record again (BAD_RECORD), so moving a booking to another
--      business can't carry a link to the first business's record.
--      A column grant can't do this here: signed in users hold UPDATE and INSERT on the whole table, which a column
--      revoke does not remove, and narrowing the table grant would change every other column. The trigger covers
--      every writer, the service credential included.
--   2. zella_appointments_needing_record reads the suggestion only when it belongs to the booking's business.
--   Everything else is byte for byte the previous logic.
--
-- EXISTING ROWS (DB-5): the file first counts bookings whose suggestion is a record of another business. If there is
-- any, it stops (SUGGESTION_MISMATCH with the count) and changes nothing; the owner reviews those rows (read only
-- query in docs/admin/DEPLOY_ORDER.md under this file). It never rewrites them itself.
-- VERSION GUARD (DB-3): both functions must be production's versions (sql/zella_appointment_records.sql, applied):
--   zella_appointment_record_trg()                     md5(pg_get_functiondef) a460bac212eae3a416891bea9425171a
--   zella_appointments_needing_record(uuid,integer)    md5(pg_get_functiondef) 9d4945b4fc2e810fbf648e8f9f1e2224
-- or exactly this file's (already applied, see VERIFY), and the trigger zella_appointment_record production's or this file's,
-- switched on for every session. Otherwise VERSION_MISMATCH and nothing changes.
-- SAFE TO RUN TWICE (DB-2). Read committed, under the zella_schema_change lock (docs/admin/DEPLOY_ORDER.md), then
-- appointments is locked against writes until commit (reads go on), so no booking change lands between the mismatch
-- check and the new trigger; after 10 s busy it stops with LOCK_BUSY and changes nothing. The trigger change then takes
-- the lock no reader may hold, the same way: at most 10 s more, else LOCK_BUSY and nothing changes.
-- WHO CAN DO WHAT AFTER: unchanged, except that nobody can set a suggestion directly (clearing one is allowed).
-- VERIFY: select md5(pg_get_functiondef('public.zella_appointment_record_trg()'::regprocedure)),
--                md5(pg_get_functiondef('public.zella_appointments_needing_record(uuid,integer)'::regprocedure));
--           -- 3c32f27d5b8122ba56e118e129fb7821, 0b630e56097e73191fceffdd1cf86cf4
-- TESTS: tests/record_suggestion_tenant/run.sh and tests/tenant_isolation/suite.sh (isolated Postgres only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_record_suggestion_tenant_rollback.sql restores both functions and the
-- trigger exactly; it changes no rows.
-- DEPLOY: database only. Applying it is a production change and needs the owner's approval (NN-4).
-- Rules: NN-1, NN-4, NN-10, TEN-3, TEN-5, TEN-9, SEC-5, SEC-9, DB-1 to DB-5, DB-7, DB-14, QA-1, QA-3.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- No member write may land between the mismatch check below and the new trigger: appointments is locked against writes
-- (reads go on) until commit. NOWAIT in a loop, so the file never waits holding a lock; after 10 s it stops (LOCK_BUSY).
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.appointments in share row exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: appointments stayed busy for 10 seconds. Nothing was changed; run this file again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;


do $$
declare h1 text; h2 text; n bigint;
begin
  if to_regprocedure('public.zella_appointment_record_trg()') is null
     or to_regprocedure('public.zella_appointments_needing_record(uuid,integer)') is null then
    raise exception 'VERSION_MISMATCH: a function this file changes is missing';
  end if;
  h1 := md5(pg_get_functiondef('public.zella_appointment_record_trg()'::regprocedure));
  h2 := md5(pg_get_functiondef('public.zella_appointments_needing_record(uuid,integer)'::regprocedure));
  if h1 not in ('a460bac212eae3a416891bea9425171a', '3c32f27d5b8122ba56e118e129fb7821') then
    raise exception 'VERSION_MISMATCH: zella_appointment_record_trg is not the version this file was written for (%)', h1;
  end if;
  if h2 not in ('9d4945b4fc2e810fbf648e8f9f1e2224', '0b630e56097e73191fceffdd1cf86cf4') then
    raise exception 'VERSION_MISMATCH: zella_appointments_needing_record is not the version this file was written for (%)', h2;
  end if;
  -- the trigger this file replaces must be on for every session: one switched off (or on for replica sessions only) is
  -- drift, never switched back on here without the owner knowing
  if exists (select 1 from pg_trigger where tgname = 'zella_appointment_record' and tgrelid = 'public.appointments'::regclass and tgenabled <> 'O') then
    raise exception 'VERSION_MISMATCH: the zella_appointment_record trigger is switched off; nothing was changed';
  end if;
  -- and it must be production's trigger or this file's, nothing else
  if (select pg_get_triggerdef(oid) from pg_trigger where tgname = 'zella_appointment_record' and tgrelid = 'public.appointments'::regclass) not in (
       'CREATE TRIGGER zella_appointment_record BEFORE INSERT OR UPDATE OF record_id, customer_id ON public.appointments FOR EACH ROW EXECUTE FUNCTION zella_appointment_record_trg()',
       'CREATE TRIGGER zella_appointment_record BEFORE INSERT OR UPDATE OF record_id, customer_id, record_suggested_id, business_id ON public.appointments FOR EACH ROW EXECUTE FUNCTION zella_appointment_record_trg()')
     or not exists (select 1 from pg_trigger where tgname = 'zella_appointment_record' and tgrelid = 'public.appointments'::regclass) then
    raise exception 'VERSION_MISMATCH: the zella_appointment_record trigger is not the version this file was written for; nothing was changed';
  end if;
  select count(*) into n from public.appointments a join public.crm_records x on x.id = a.record_suggested_id
   where x.business_id <> a.business_id;
  if n > 0 then
    raise exception 'SUGGESTION_MISMATCH: % booking(s) suggest a record of another business; nothing was changed. Review them first.', n;
  end if;
end $$;

-- the suggestion is the database's alone, and every link stays inside the booking's business
create or replace function public.zella_appointment_record_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record; v_only uuid; v_n int;
begin
  -- nobody sets a suggestion: an update that writes a value keeps the stored one, an insert computes it below.
  -- Clearing it is allowed (the foreign key's own cleanup once the suggested record is gone, and customer erasure,
  -- which clears suggestions that point at the erased customer's records; FOLLOWUPS deploy blocker from #698):
  -- an empty suggestion shows nobody anything
  if tg_op = 'UPDATE' then
    if new.record_suggested_id is not null then
      new.record_suggested_id := old.record_suggested_id;
    end if;
  else new.record_suggested_id := null; end if;
  if tg_op = 'UPDATE' and (new.customer_id is distinct from old.customer_id or new.business_id is distinct from old.business_id
                          or new.record_id is distinct from old.record_id) then
    new.record_suggested_id := null;
  end if;
  if new.record_id is not null and (tg_op = 'INSERT' or new.record_id is distinct from old.record_id or new.business_id is distinct from old.business_id) then
    select x.id, x.business_id, x.customer_id, x.archived_at, t.appointment_link into r
      from public.crm_records x join public.crm_record_types t on t.business_id = x.business_id and t.key = x.type_key where x.id = new.record_id;
    if not found or r.business_id <> new.business_id or r.archived_at is not null or not r.appointment_link then raise exception 'BAD_RECORD'; end if;
    if r.customer_id is not null then
      if new.customer_id is null then new.customer_id := r.customer_id;
      elsif new.customer_id <> r.customer_id then raise exception 'RECORD_OTHER_CUSTOMER'; end if;
    end if;
    new.record_suggested_id := null;
  end if;
  if tg_op = 'INSERT' and new.record_id is null and new.customer_id is not null then
    select count(*), min(x.id::text)::uuid into v_n, v_only
      from public.crm_records x join public.crm_record_types t on t.business_id = x.business_id and t.key = x.type_key
     where x.business_id = new.business_id and x.customer_id = new.customer_id and x.archived_at is null and x.closed_at is null
       and t.enabled and t.appointment_link and t.key = any (public.zella_asset_type_keys());
    new.record_suggested_id := case when v_n = 1 then v_only end;
  end if;
  return new;
end $$;
-- The trigger change itself needs a lock no reader may hold (access exclusive). Taken the same way, NOWAIT in a loop,
-- so a long read never leaves the file waiting while it holds booking writes; after 10 s it stops (LOCK_BUSY) and,
-- as the whole file is one transaction, nothing changes.
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.appointments in access exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: appointments stayed in use for 10 seconds. Nothing was changed; run this file again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;
drop trigger if exists zella_appointment_record on public.appointments;
create trigger zella_appointment_record before insert or update of record_id, customer_id, record_suggested_id, business_id on public.appointments
  for each row execute function public.zella_appointment_record_trg();

-- upcoming bookings that still need to say which pet / vehicle / property ... they are for
create or replace function public.zella_appointments_needing_record(p_business_id uuid, p_days integer default 14) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.zella_is_member(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('appointment_id', a.id, 'title', a.title, 'start_time', a.start_time, 'customer_id', a.customer_id,
             'suggested', (select jsonb_build_object('id', x.id, 'title', x.title) from public.crm_records x where x.id = a.record_suggested_id and x.business_id = a.business_id),
             'choices', c.choices) order by a.start_time)
      from public.appointments a
      cross join lateral (
        select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title, 'type', t.singular) order by x.title) as choices, count(*) as n
          from public.crm_records x join public.crm_record_types t on t.business_id = x.business_id and t.key = x.type_key
         where x.business_id = a.business_id and x.customer_id = a.customer_id and x.archived_at is null and x.closed_at is null
           and t.enabled and t.appointment_link and t.key = any (public.zella_asset_type_keys())) c
     where a.business_id = p_business_id and a.record_id is null and a.customer_id is not null and c.n > 0
       and a.status in ('scheduled', 'confirmed') and a.start_time between now() - interval '1 day' and now() + make_interval(days => greatest(1, least(p_days, 90)))), '[]'::jsonb);
end $$;
commit;
