-- Undoes sql/zella_record_suggestion_tenant.sql exactly: zella_appointment_record_trg and
-- zella_appointments_needing_record go back to production's versions (sql/zella_appointment_records.sql; md5 of
-- pg_get_functiondef a460bac212eae3a416891bea9425171a and 9d4945b4fc2e810fbf648e8f9f1e2224) and the trigger runs again
-- only on record_id and customer_id. No rows change. After it, finding F-03 is open again (a member can point a
-- booking's suggestion at another business's record).
-- Each function, and the zella_appointment_record trigger, must be exactly the migration's version or already
-- production's, otherwise ROLLBACK_DRIFT and nothing
-- changes. Safe to run twice. Read committed, under the zella_schema_change lock. Needs the owner's approval on
-- production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- No member write may land between this file's checks and the restored trigger: appointments is locked against writes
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
        raise exception 'LOCK_BUSY: appointments stayed busy for 10 seconds. Nothing was changed; run the rollback again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;

do $$
declare h1 text; h2 text;
begin
  if to_regprocedure('public.zella_appointment_record_trg()') is null
     or to_regprocedure('public.zella_appointments_needing_record(uuid,integer)') is null then
    raise exception 'ROLLBACK_DRIFT: a function this file restores is missing';
  end if;
  h1 := md5(pg_get_functiondef('public.zella_appointment_record_trg()'::regprocedure));
  h2 := md5(pg_get_functiondef('public.zella_appointments_needing_record(uuid,integer)'::regprocedure));
  if h1 not in ('a460bac212eae3a416891bea9425171a', '8c0e127268fba489c45c58d337893f17') then
    raise exception 'ROLLBACK_DRIFT: zella_appointment_record_trg has changed since this migration (%)', h1;
  end if;
  if h2 not in ('9d4945b4fc2e810fbf648e8f9f1e2224', '0b630e56097e73191fceffdd1cf86cf4') then
    raise exception 'ROLLBACK_DRIFT: zella_appointments_needing_record has changed since this migration (%)', h2;
  end if;
  -- the trigger too: its column list is part of what this rollback restores
  if (select pg_get_triggerdef(oid) from pg_trigger where tgname = 'zella_appointment_record' and tgrelid = 'public.appointments'::regclass) not in (
       'CREATE TRIGGER zella_appointment_record BEFORE INSERT OR UPDATE OF record_id, customer_id, record_suggested_id, business_id ON public.appointments FOR EACH ROW EXECUTE FUNCTION zella_appointment_record_trg()',
       'CREATE TRIGGER zella_appointment_record BEFORE INSERT OR UPDATE OF record_id, customer_id ON public.appointments FOR EACH ROW EXECUTE FUNCTION zella_appointment_record_trg()')
     or not exists (select 1 from pg_trigger where tgname = 'zella_appointment_record' and tgrelid = 'public.appointments'::regclass)
     -- switched off, or on for replica sessions only: pg_get_triggerdef doesn't show it, and restoring would switch it on
     or exists (select 1 from pg_trigger where tgname = 'zella_appointment_record' and tgrelid = 'public.appointments'::regclass and tgenabled <> 'O') then
    raise exception 'ROLLBACK_DRIFT: the zella_appointment_record trigger has changed (or been switched off) since this migration';
  end if;
  execute $def$CREATE OR REPLACE FUNCTION public.zella_appointment_record_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; v_only uuid; v_n int;
begin
  if tg_op = 'UPDATE' and new.customer_id is distinct from old.customer_id then new.record_suggested_id := null; end if;
  if new.record_id is not null and (tg_op = 'INSERT' or new.record_id is distinct from old.record_id) then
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
end $function$
$def$;
  execute $def$CREATE OR REPLACE FUNCTION public.zella_appointments_needing_record(p_business_id uuid, p_days integer DEFAULT 14)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is not null and not public.zella_is_member(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('appointment_id', a.id, 'title', a.title, 'start_time', a.start_time, 'customer_id', a.customer_id,
             'suggested', (select jsonb_build_object('id', x.id, 'title', x.title) from public.crm_records x where x.id = a.record_suggested_id),
             'choices', c.choices) order by a.start_time)
      from public.appointments a
      cross join lateral (
        select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title, 'type', t.singular) order by x.title) as choices, count(*) as n
          from public.crm_records x join public.crm_record_types t on t.business_id = x.business_id and t.key = x.type_key
         where x.business_id = a.business_id and x.customer_id = a.customer_id and x.archived_at is null and x.closed_at is null
           and t.enabled and t.appointment_link and t.key = any (public.zella_asset_type_keys())) c
     where a.business_id = p_business_id and a.record_id is null and a.customer_id is not null and c.n > 0
       and a.status in ('scheduled', 'confirmed') and a.start_time between now() - interval '1 day' and now() + make_interval(days => greatest(1, least(p_days, 90)))), '[]'::jsonb);
end $function$
$def$;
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
        raise exception 'LOCK_BUSY: appointments stayed in use for 10 seconds. Nothing was changed; run the rollback again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;
drop trigger if exists zella_appointment_record on public.appointments;
create trigger zella_appointment_record before insert or update of record_id, customer_id on public.appointments
  for each row execute function public.zella_appointment_record_trg();
commit;
