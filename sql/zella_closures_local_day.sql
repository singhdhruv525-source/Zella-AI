-- Zella Voice: the receptionist reads closed days in the business's own day (ADMIN_GAPS #1, gaps-A R-1,
-- TIMEZONE_AUDIT section 3; DB-10, NN-7, P2).
-- Before: zella_brain_context listed closures with "ends_on >= current_date". The database runs in UTC, so from 19:00
-- Eastern (00:00 UTC) a closure ending that day left the receptionist's instructions and it told callers a closed
-- business was open; east of UTC a closure that had already ended stayed listed for the first hours of the next day.
-- Now: zella_brain_closures(p_business_id, p_at) lists the closures that end on or after the business's own date at
-- p_at and start within 60 days of it, in the business's time zone (America/New_York when none is set, or when it is
-- blank or not a known zone, like the rest of the receptionist). zella_brain_context calls it with now(). There is no locations table yet (TEN-14): when
-- locations get their own zones, this helper is the one place to change.
-- Other closure readers were checked and already use the business's zone: zella_business_open (check_open_hours),
-- zella_available_slots (check_availability, booking), zella_recurring_generate. zella_business_settings (lists
-- closures from UTC yesterday on the settings screen) and zella_add_business_closure are not on the call path and are
-- left to the time zone work (claude/timezones-reminders, docs/admin/TIMEZONE_AUDIT.md).
-- Who can do what after it: unchanged. zella_brain_context keeps its grants; the helper is server only (no grant to
-- anon or authenticated; it runs inside zella_brain_context).
-- One function changed by exact text replacement of production's version (md5 checked first, archived in
-- zella_function_archive for the rollback), one helper added. Deploy order puts sql/zella_business_clock.sql first
-- (docs/admin/deploy-order.txt): its zella_brain_context (bbbffb62) already lists closures from the business's own date
-- through zella_business_today, so this file keeps it unchanged and only adds the helper (both files' behavior kept). Safe to run twice. Needs the owner's approval before it
-- is applied to production (NN-4).
-- Verify: select public.zella_brain_closures('<business id>', now()); the md5 of zella_brain_context is this file's.
-- Rollback: sql/rollback/zella_closures_local_day_rollback.sql. Tests: tests/closures_local_day/run.sh.
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- a blank or unknown zone (a business saved before zones were checked) falls back to America/New_York like a missing
-- one: the receptionist's closures never fail on it (CodeAnt on #288)
create or replace function public.zella_brain_closures(p_business_id uuid, p_at timestamptz)
returns jsonb language plpgsql stable set search_path = public as $$
declare v_tz text; v_today date;
begin
  select nullif(btrim(b.timezone), '') into v_tz from public.businesses b where b.id = p_business_id;
  begin
    v_today := (p_at at time zone coalesce(v_tz, 'America/New_York'))::date;
  exception when invalid_parameter_value then
    v_today := (p_at at time zone 'America/New_York')::date;
  end;
  return (select coalesce(jsonb_agg(jsonb_build_object('from', x.starts_on, 'to', x.ends_on, 'label', x.label) order by x.starts_on), '[]'::jsonb)
            from public.business_closures x
           where x.business_id = p_business_id and x.ends_on >= v_today and x.starts_on <= v_today + 60);
end $$;
revoke all on function public.zella_brain_closures(uuid, timestamptz) from public, anon, authenticated;

do $$
declare s text; d text; r jsonb;
  -- signature: [production's md5, this file's md5, [text to find, text to put instead]...]
  known constant jsonb := '{
    "public.zella_brain_context(uuid)": ["7a874aecaf328a72caa59638cf13445a", "dc1b2a0247fd05cffd11698fccd9ea9b",
      ["  select coalesce(jsonb_agg(jsonb_build_object(''from'', x.starts_on, ''to'', x.ends_on, ''label'', x.label) order by x.starts_on), ''[]''::jsonb) into v_closures\n    from public.business_closures x where x.business_id = p_business_id and x.ends_on >= current_date and x.starts_on <= current_date + 60;",
       "  v_closures := public.zella_brain_closures(p_business_id, now());   -- zella_closures_local_day: the business''s own date (DB-10)"]]
  }';
  -- sql/zella_business_clock.sql's version (it comes first in deploy order): it already lists closures from the
  -- business's own date (zella_business_today), so it is kept as it is; only the helper above is added
  kept constant jsonb := '{"public.zella_brain_context(uuid)": "bbbffb620a5a6a4ea953412f290f267b"}';
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 1 then continue; end if;   -- already this file's version
    if md5(d) = kept ->> s then continue; end if;          -- business clock's: the business's own date already
    if md5(d) <> known -> s ->> 0 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_closures_local_day', s, d, md5(d)) on conflict (migration, signature) do nothing;
    for r in select value from jsonb_array_elements(known -> s) with ordinality x(value, n) where n > 2 loop
      if position(r ->> 0 in d) = 0 then raise exception 'VERSION_MISMATCH: % lacks the text this file changes', s; end if;
      d := replace(d, r ->> 0, r ->> 1);
    end loop;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % did not come out as expected', s; end if;
  end loop;
end $$;

commit;
