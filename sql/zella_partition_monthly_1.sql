-- Monthly partitions for audit_logs, notifications and automation_runs (backend check 13 Dec 2026, item 7; SCL-3;
-- owner, 13 Dec 2026: "you do item 7"). Safe to run twice; refuses unexpected table shapes. Rollback:
-- sql/rollback/zella_partition_monthly_1_rollback.sql. Verify: tests/partition_monthly_1/run.sh on an ISOLATED copy of
-- production (tests/lib/build_live.sh). Never production.
-- WHY (SCL-3): append-only, fast-growing tables are designed for monthly partitions and retention from the start. Done
-- now while they hold a few hundred rows, so the copy is instant.
-- HOW, per table T (in one transaction, T locked):
--   1. T is renamed T_pre_partition (its indexes and primary key get a _pp suffix); it is KEPT as the backup (DB-5),
--      locked down (no grants to anon, authenticated or public) and dropped only in a later, separately approved step.
--   2. A new T partitioned by range (created_at), with the same columns, defaults, checks, not nulls and comments;
--      primary key (id, created_at) (a partitioned table's keys must hold the partition column; nothing writes these
--      tables with ON CONFLICT, checked on production 13 Dec 2026), plus a trigger (zella_partition_id_guard) that keeps
--      ids unique across all months and unchangeable, as primary key (id) did; the same indexes (names
--      included), foreign keys, triggers, row security (forced if it was), policies and grants as before.
--   3. One partition per UTC month (bounds written in UTC, whatever the session's TimeZone) from the oldest row's month
--      to 24 months ahead, and a default partition. Every partition
--      has row security on with no policies and no grants for anon or authenticated (Supabase grants new tables to them
--      by default), so nobody reads a partition directly; the parent's policies decide everything.
--   4. Every row copied, then the table analyzed.
-- NEW: public.zella_partitions_extend(p_months int default 24): server only; adds the missing months up to now + p_months
--   for these tables (row security on, grants removed). It refuses (DEFAULT_HAS_ROWS) a month whose rows already sit in
--   the default partition, so nothing moves silently. Run it at least once a year (a scheduled job is the owner's switch).
-- NOT HERE: ai_tool_calls (its idempotency key is unique per business across all time, AI-13; a partitioned table can
--   only enforce it per month: it needs its own design), and the tables other tables link to (calls, sms_messages,
--   email_messages, automation_events, billing_events: a later batch).
-- WHO CAN DO WHAT AFTER: unchanged. The same policies and grants on the parent; partitions unreachable directly.
-- VERSION GUARD (DB-3): each table must be either production's plain table (relkind r, only its primary key (id) unique,
--   created_at not null, no table or view depends on it) or this file's partitioned one with its backup; else
--   VERSION_MISMATCH.
-- VERIFY: select relname, relkind from pg_class where relname in ('audit_logs', 'notifications', 'automation_runs');
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- The primary key of a partitioned table must hold created_at, so it can't by itself stop the same id in two months.
-- This trigger keeps ids unique across all months (and ids immutable), as primary key (id) did before. It reads the
-- whole table (security definer: rows another business owns count too); the primary key's index (id first) serves it.
create or replace function public.zella_partition_id_guard() returns trigger
language plpgsql security definer set search_path = public as $g$
declare dup boolean;
begin
  if tg_op = 'UPDATE' then
    if new.id is distinct from old.id then raise exception 'ID_IMMUTABLE' using errcode = '23505'; end if;
    return new;
  end if;
  -- one insert of a given id at a time: a second one waits for the first to commit, then sees it (read committed)
  perform pg_advisory_xact_lock(hashtextextended(tg_argv[0] || ':' || new.id::text, 0));
  execute format('select exists (select 1 from public.%I where id = $1)', tg_argv[0]) into dup using new.id;
  if dup then raise exception 'DUPLICATE_ID: %', tg_argv[0] using errcode = '23505'; end if;
  return new;
end $g$;
revoke all on function public.zella_partition_id_guard() from public, anon, authenticated;

create or replace function public.zella_partitions_extend(p_months int default 24) returns int
language plpgsql security definer set search_path = public as $f$
declare t text; m date; last_m date; part text; n int := 0; has_rows boolean;
begin
  if p_months is null or p_months < 1 or p_months > 60 then raise exception 'BAD_INPUT'; end if;
  -- one extension at a time: two calls can't both create the same month
  perform pg_advisory_xact_lock(hashtextextended('zella_partitions_extend', 0));
  -- months are UTC months, whatever the caller's TimeZone (bounds below are written in UTC too)
  last_m := (date_trunc('month', now() at time zone 'UTC') + make_interval(months => p_months))::date;
  foreach t in array array['audit_logs', 'notifications', 'automation_runs'] loop
    if (select relkind from pg_class where oid = to_regclass('public.' || t)) is distinct from 'p' then continue; end if;
    m := (select coalesce(max(to_date(substring(c.relname from '_y(\d{4}m\d{2})$'), 'YYYY"m"MM')), date_trunc('month', now() at time zone 'UTC')::date)
            from pg_inherits i join pg_class c on c.oid = i.inhrelid
           where i.inhparent = ('public.' || t)::regclass and c.relname ~ '_y\d{4}m\d{2}$');
    while m <= last_m loop
      part := format('%s_y%s', t, to_char(m, 'YYYY"m"MM'));
      if to_regclass('public.' || part) is null then
        if to_regclass('public.' || t || '_default') is not null then
          -- EXECUTE doesn't set FOUND: read the answer into a variable
          execute format('select exists (select 1 from public.%I where created_at >= %L and created_at < %L)',
                         t || '_default', m || ' 00:00:00+00', (m + interval '1 month')::date || ' 00:00:00+00') into has_rows;
          if has_rows then raise exception 'DEFAULT_HAS_ROWS: %, %', t, to_char(m, 'YYYY-MM'); end if;
        end if;
        execute format('create table public.%I partition of public.%I for values from (%L) to (%L)', part, t,
                       m || ' 00:00:00+00', (m + interval '1 month')::date || ' 00:00:00+00');
        execute format('alter table public.%I enable row level security', part);
        execute format('revoke all on public.%I from public, anon, authenticated', part);
        n := n + 1;
      end if;
      m := (m + interval '1 month')::date;
    end loop;
  end loop;
  return n;
end $f$;
revoke all on function public.zella_partitions_extend(int) from public, anon, authenticated;
grant execute on function public.zella_partitions_extend(int) to service_role;

do $$
declare
  t text; old text; r record; first_m date; m date; last_m date; part text;
  idx_defs text[]; trg_defs text[]; fk_defs text[]; pol record; d text; force_rls boolean; tbl_comment text; n_old bigint; n_new bigint;
begin
  foreach t in array array['audit_logs', 'notifications', 'automation_runs'] loop
    old := t || '_pre_partition';
    -- already applied: the partitioned table and its backup
    if (select relkind from pg_class where oid = to_regclass('public.' || t)) = 'p' and to_regclass('public.' || old) is not null then
      continue;
    end if;
    -- production's shape, or stop
    if (select relkind from pg_class where oid = to_regclass('public.' || t)) is distinct from 'r' or to_regclass('public.' || old) is not null
       or (select count(*) from pg_index where indrelid = ('public.' || t)::regclass and indisunique) <> 1
       or not exists (select 1 from pg_constraint where conrelid = ('public.' || t)::regclass and contype = 'p'
                       and pg_get_constraintdef(oid) = 'PRIMARY KEY (id)')
       or not coalesce((select attnotnull from pg_attribute where attrelid = ('public.' || t)::regclass and attname = 'created_at' and not attisdropped), false)
       or exists (select 1 from pg_constraint where contype = 'f' and confrelid = ('public.' || t)::regclass)
       or exists (select 1 from pg_depend d join pg_rewrite rw on rw.oid = d.objid
                   where d.refobjid = ('public.' || t)::regclass and rw.ev_class <> ('public.' || t)::regclass) then
      raise exception 'VERSION_MISMATCH: public.% is not the shape this file was written for', t;
    end if;
    execute format('lock table public.%I in access exclusive mode', t);

    -- what the new table must have, read before anything is renamed (definitions name the table as T)
    select coalesce(array_agg(pg_get_indexdef(indexrelid)), '{}') into idx_defs
      from pg_index where indrelid = ('public.' || t)::regclass and not indisprimary;
    select coalesce(array_agg(pg_get_triggerdef(oid)), '{}') into trg_defs
      from pg_trigger where tgrelid = ('public.' || t)::regclass and not tgisinternal;
    select coalesce(array_agg(format('alter table public.%I add constraint %I %s', t, conname, pg_get_constraintdef(oid))), '{}') into fk_defs
      from pg_constraint where conrelid = ('public.' || t)::regclass and contype = 'f';
    select relforcerowsecurity into force_rls from pg_class where oid = ('public.' || t)::regclass;
    tbl_comment := obj_description(('public.' || t)::regclass, 'pg_class');

    -- 1. the backup: renamed with its indexes, foreign keys kept (they name it), locked down
    for r in select i.relname from pg_index x join pg_class i on i.oid = x.indexrelid where x.indrelid = ('public.' || t)::regclass loop
      execute format('alter index public.%I rename to %I', r.relname, left(r.relname, 60) || '_pp');
    end loop;
    for r in select conname from pg_constraint where conrelid = ('public.' || t)::regclass and contype = 'f' loop
      execute format('alter table public.%I rename constraint %I to %I', t, r.conname, left(r.conname, 60) || '_pp');
    end loop;
    execute format('alter table public.%I rename to %I', t, old);

    -- 2. the partitioned table, like the backup
    execute format('create table public.%I (like public.%I including defaults including constraints including generated'
                   ' including identity including storage including comments) partition by range (created_at)', t, old);
    execute format('alter table public.%I add constraint %I primary key (id, created_at)', t, t || '_pkey');
    if tbl_comment is not null then execute format('comment on table public.%I is %L', t, tbl_comment); end if;

    -- 3. the months, and the default partition
    execute format('select date_trunc(''month'', min(created_at) at time zone ''UTC'')::date from public.%I', old) into first_m;
    first_m := least(coalesce(first_m, date_trunc('month', now() at time zone 'UTC')::date), date_trunc('month', now() at time zone 'UTC')::date);
    last_m := (date_trunc('month', now() at time zone 'UTC') + interval '24 months')::date;
    m := first_m;
    while m <= last_m loop
      part := format('%s_y%s', t, to_char(m, 'YYYY"m"MM'));
      execute format('create table public.%I partition of public.%I for values from (%L) to (%L)', part, t,
                     m || ' 00:00:00+00', (m + interval '1 month')::date || ' 00:00:00+00');
      m := (m + interval '1 month')::date;
    end loop;
    execute format('create table public.%I partition of public.%I default', t || '_default', t);

    -- indexes (names as before), foreign keys, triggers
    foreach d in array idx_defs loop execute d; end loop;
    foreach d in array fk_defs loop execute d; end loop;
    foreach d in array trg_defs loop execute d; end loop;
    -- an id stays unique across every month, as the plain table's primary key (id) guaranteed
    execute format('create trigger zella_partition_id_guard before insert or update of id on public.%I'
                   ' for each row execute function public.zella_partition_id_guard(%L)', t, t);

    -- row security and policies, as before
    execute format('alter table public.%I enable row level security', t);
    if force_rls then execute format('alter table public.%I force row level security', t); end if;
    for pol in select * from pg_policies where schemaname = 'public' and tablename = old loop
      execute format('create policy %I on public.%I as %s for %s to %s%s%s', pol.policyname, t, pol.permissive, pol.cmd,
        (select string_agg(case when x = 'public' then 'public' else quote_ident(x) end, ', ') from unnest(pol.roles) x),
        case when pol.qual is not null then ' using (' || pol.qual || ')' else '' end,
        case when pol.with_check is not null then ' with check (' || pol.with_check || ')' else '' end);
    end loop;

    -- grants: exactly the backup's (Supabase's default grants on the new table are removed first)
    execute format('revoke all on public.%I from public, anon, authenticated, service_role', t);
    for r in select (aclexplode(c.relacl)).* from pg_class c where c.oid = ('public.' || old)::regclass loop
      if r.grantee = (select oid from pg_roles where rolname = current_user) then continue; end if;
      execute format('grant %s on public.%I to %s%s', r.privilege_type, t,
        case when r.grantee = 0 then 'public' else quote_ident((select rolname from pg_roles where oid = r.grantee)) end,
        case when r.is_grantable then ' with grant option' else '' end);
    end loop;

    -- every partition: row security on, no policies, no grants for the API roles
    for r in select c.relname from pg_inherits i join pg_class c on c.oid = i.inhrelid where i.inhparent = ('public.' || t)::regclass loop
      execute format('alter table public.%I enable row level security', r.relname);
      execute format('revoke all on public.%I from public, anon, authenticated', r.relname);
    end loop;

    -- 4. the rows
    execute format('insert into public.%I select * from public.%I', t, old);
    execute format('select count(*) from public.%I', old) into n_old;
    execute format('select count(*) from public.%I', t) into n_new;
    if n_old <> n_new then raise exception 'COPY_MISMATCH: % (% rows, copied %)', t, n_old, n_new; end if;
    execute format('analyze public.%I', t);

    -- the backup is for the owner's later decision only
    execute format('revoke all on public.%I from public, anon, authenticated', old);
    execute format('comment on table public.%I is %L', old,
      'Backup of ' || t || ' before monthly partitions (sql/zella_partition_monthly_1.sql, 13 Dec 2026). Not written to. '
      || 'Drop only in a separately approved step.');
  end loop;
end $$;
commit;
