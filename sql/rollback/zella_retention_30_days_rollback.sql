-- Exact rollback of sql/zella_retention_30_days.sql: a canceled business is again kept 90 days (retention_days and the
-- triggers' fallbacks), the cancelled_business note says 90 again, call recordings go back to 90 days, and the privacy
-- draft 0.1 is the current draft again. Every value comes back from what the file kept in zella_migration_values
-- (no retention_days row again if there was none). The privacy draft 0.2 is removed if nobody accepted it; if someone
-- did, it stays (their acceptances point at it, DB-4) and is marked retired, so 0.1 is shown again.
-- Not changed: businesses canceled while the file was applied keep the retention_until they got (30 days); no row of
-- businesses is written, as in the file. Legal holds, legal status, the purge switch and every other period: untouched.
-- Refuses (ROLLBACK_DRIFT, nothing changes) if anything the file set was changed since. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  c_cb_old constant text := 'The whole business, after a final export offer. Never earlier than its retention date (retention_days, 90 today).';
  c_cb_new constant text := 'The whole business, after a final export offer. Never earlier than its retention date (retention_days, 30 today).';
  c_rec_new constant text := 'Owner decision 13 Dec 2026: 30 days, as PRV-4 says (was 90 from 18 Nov 2026), deleted automatically (zella_retention_auto_run). D-13, D-27. Recording is off until legal review, so there are none yet.';
  -- function, source hash (as it was), target hash (this file's), source text, target text
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_business_before_trigger()', '8ac378f4d85d8680cd85714ec2745bad', '5df7e35909ad084ea7cb73ba95984c08',
      $s$where key = 'retention_days'), 90);$s$, $t$where key = 'retention_days'), 30);$t$),
    jsonb_build_array('public.zella_business_lifecycle_trigger()', '3047795f461cf060dd97483f35419d61', 'ed716323bbc442ac77b735ca6ef0e2f5',
      $s$coalesce(new.retention_until, now() + interval '90 days')$s$, $t$coalesce(new.retention_until, now() + interval '30 days')$t$),
    jsonb_build_array('public.zella_business_lifecycle_trigger()', '346a04d1efad11eae8d362f9e7483789', '128d6cc30d2786b057fc54f3da860bbc',
      $s$coalesce(new.retention_until, now() + interval '90 days')$s$, $t$coalesce(new.retention_until, now() + interval '30 days')$t$));
  f jsonb; sig text; v_src text; v_ok boolean;
  v_set jsonb; v_cb jsonb; v_rec jsonb; s public.platform_settings; cb public.data_retention_policies; rec public.data_retention_policies;
begin
  -- ---- check everything first
  foreach sig in array array['public.zella_business_before_trigger()', 'public.zella_business_lifecycle_trigger()'] loop
    select prosrc into v_src from pg_proc where oid = to_regprocedure(sig);
    select bool_or(md5(v_src) in (x ->> 1, x ->> 2)) into v_ok from jsonb_array_elements(fns) x where x ->> 0 = sig;
    if not coalesce(v_ok, false) then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', sig; end if;
  end loop;
  if to_regclass('public.zella_migration_values') is not null then
    select value into v_set from public.zella_migration_values where migration = 'zella_retention_30_days' and key = 'setting:retention_days';
    select value into v_cb from public.zella_migration_values where migration = 'zella_retention_30_days' and key = 'policy:cancelled_business';
    select value into v_rec from public.zella_migration_values where migration = 'zella_retention_30_days' and key = 'policy:call_recordings';
  end if;
  select * into s from public.platform_settings where key = 'retention_days';
  select * into cb from public.data_retention_policies where data_class = 'cancelled_business';
  select * into rec from public.data_retention_policies where data_class = 'call_recordings';
  if v_set is null then
    -- not applied (or already rolled back): the values must be the earlier ones
    -- (retention_days alone proves nothing: it may have been 30 before the file, and a first rollback leaves it so)
    if cb.note = c_cb_new or rec.note = c_rec_new then
      raise exception 'ROLLBACK_DRIFT: the 30 day values are there but the values they replaced were not kept';
    end if;
  else
    if s.value is distinct from '30'::jsonb then raise exception 'ROLLBACK_DRIFT: retention_days was changed after this migration (now %)', s.value; end if;
    if cb.note is distinct from c_cb_new or cb.days <> (v_cb ->> 'days')::integer then
      raise exception 'ROLLBACK_DRIFT: the cancelled_business period was changed after this migration';
    end if;
    if rec.days <> 30 or rec.note is distinct from c_rec_new then
      raise exception 'ROLLBACK_DRIFT: the call_recordings period was changed after this migration';
    end if;
  end if;

  -- an edited draft 0.2 is never removed or retired over its edits (CodeAnt on #813)
  if exists (select 1 from public.legal_documents where kind = 'privacy' and version = '0.2' and md5(body) <> 'b0248ada9cb3ffb5364335763a8a99c0') then
    raise exception 'ROLLBACK_DRIFT: the privacy draft 0.2 was edited after this migration';
  end if;

  -- ---- the triggers
  for f in select x from jsonb_array_elements(fns) x loop
    sig := f ->> 0;
    select prosrc into v_src from pg_proc where oid = to_regprocedure(sig);
    if md5(v_src) = f ->> 2 then
      if md5(replace(v_src, f ->> 4, f ->> 3)) <> f ->> 1 then raise exception 'ROLLBACK_DRIFT: %', sig; end if;
      execute replace(pg_get_functiondef(to_regprocedure(sig)), f ->> 4, f ->> 3);
    end if;
  end loop;

  if v_set is not null then
    -- ---- the setting, exactly as it was (or no row)
    if v_set ? 'absent' then
      delete from public.platform_settings where key = 'retention_days';
    else
      update public.platform_settings set value = v_set -> 'value', updated_at = (v_set ->> 'updated_at')::timestamptz where key = 'retention_days';
    end if;
    -- ---- the two periods, exactly as they were
    update public.data_retention_policies set note = v_cb ->> 'note', updated_by = (v_cb ->> 'updated_by')::uuid,
           updated_at = (v_cb ->> 'updated_at')::timestamptz where data_class = 'cancelled_business';
    update public.data_retention_policies set days = (v_rec ->> 'days')::integer, note = v_rec ->> 'note',
           updated_by = (v_rec ->> 'updated_by')::uuid, updated_at = (v_rec ->> 'updated_at')::timestamptz where data_class = 'call_recordings';
    delete from public.zella_migration_values where migration = 'zella_retention_30_days';
  end if;

  -- ---- the privacy draft 0.2: removed, or retired if someone accepted it (the acceptances stay)
  delete from public.legal_documents d where d.kind = 'privacy' and d.version = '0.2'
     and not exists (select 1 from public.legal_acceptances a where a.document_id = d.id);
  update public.legal_documents set status = 'retired', updated_at = now() where kind = 'privacy' and version = '0.2' and status <> 'retired';
end $$;
commit;
