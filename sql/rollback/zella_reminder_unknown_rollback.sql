-- Exact rollback of sql/zella_reminder_unknown.sql: drops zella_hold_reminder and zella_reminder_reconcile, restores
-- production's zella_admin_messaging_overview from zella_function_archive and production's
-- appointment_reminders_status_check and appointment_reminders_one_live_idx (pending and sending only). Refuses (UNKNOWN_REMINDERS) while any reminder is 'unknown': a person resolves
-- those first (nothing recorded is deleted, DB-4). Refuses (ROLLBACK_DRIFT) if a function, the status constraint or the live index is not that file's version (or production's),
-- and ("missing") if the constraint, the live index, the messaging overview or the function archive is missing, and
-- (archive) while the overview is this file's but the archived production version is missing or altered: never
-- recreated over a later change. The two functions the file made may be missing (a second run).
-- Roll back the SMS Sender workflow first. Read committed only, under the schema change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f regprocedure := to_regprocedure('public.zella_hold_reminder(uuid,uuid,text,text)');
begin
  -- missing objects, each a deliberate answer (tenant review on #677): the status constraint, the live index, the
  -- messaging overview and the function archive are there after the file (and after this rollback); one missing was
  -- removed by something since, which this rollback never recreates over: refused, nothing changes. The two functions
  -- the file made may be missing (a second run of this rollback).
  if to_regclass('public.zella_function_archive') is null then
    raise exception 'ROLLBACK_DRIFT: zella_function_archive is missing; nothing changed';
  end if;
  if to_regprocedure('public.zella_admin_messaging_overview(timestamptz,timestamptz)') is null then
    raise exception 'ROLLBACK_DRIFT: zella_admin_messaging_overview is missing; nothing changed';
  end if;
  if to_regclass('public.appointment_reminders_one_live_idx') is null then
    raise exception 'ROLLBACK_DRIFT: appointment_reminders_one_live_idx is missing; nothing changed';
  end if;
  if not exists (select 1 from pg_constraint c where c.conrelid = 'public.appointment_reminders'::regclass and c.conname = 'appointment_reminders_status_check') then
    raise exception 'ROLLBACK_DRIFT: appointment_reminders_status_check is missing; nothing changed';
  end if;
  if f is not null and md5(pg_get_functiondef(f)) <> '4e79415c5342acb84ab4b112f45b7a6d' then
    raise exception 'ROLLBACK_DRIFT: zella_hold_reminder has changed since zella_reminder_unknown.sql';
  end if;
  if to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)'))) <> '10ce967205456b4827e7b098dd311e84' then
    raise exception 'ROLLBACK_DRIFT: zella_reminder_reconcile has changed since zella_reminder_unknown.sql';
  end if;
  -- the overview: this file's version (to put production's back from the archive) or production's (already back). While
  -- it is this file's, the archive must hold exactly production's version for it, unaltered (its saved md5 is
  -- production's and matches its text), and nothing else for this file: otherwise the restore below could not put it
  -- back, and the rest must not be undone without it (CodeAnt P2 on #677)
  if md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure))
       not in ('b9f11dc598915131f450eaaa2fc7a02a', 'c845850aab5be0ca467bfb44a9a1eb76') then
    raise exception 'ROLLBACK_DRIFT: zella_admin_messaging_overview has changed since zella_reminder_unknown.sql';
  end if;
  if exists (select 1 from public.zella_function_archive where migration = 'zella_reminder_unknown'
              and signature <> 'public.zella_admin_messaging_overview(timestamptz,timestamptz)') then
    raise exception 'ROLLBACK_DRIFT: the archive holds rows for zella_reminder_unknown that this rollback does not restore; nothing changed';
  end if;
  if md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure)) = 'b9f11dc598915131f450eaaa2fc7a02a'
     and (select count(*) from public.zella_function_archive
           where migration = 'zella_reminder_unknown' and signature = 'public.zella_admin_messaging_overview(timestamptz,timestamptz)'
             and definition_md5 = 'c845850aab5be0ca467bfb44a9a1eb76' and md5(definition) = definition_md5) <> 1 then
    raise exception 'ROLLBACK_DRIFT: the archived production zella_admin_messaging_overview is missing or altered; nothing changed';
  end if;
  if pg_get_indexdef(to_regclass('public.appointment_reminders_one_live_idx')) is distinct from
       $i$CREATE UNIQUE INDEX appointment_reminders_one_live_idx ON public.appointment_reminders USING btree (appointment_id, kind, COALESCE(hours_before, (0)::numeric)) WHERE (status = ANY (ARRAY['pending'::text, 'sending'::text]))$i$
     and pg_get_indexdef(to_regclass('public.appointment_reminders_one_live_idx')) is distinct from
       $i$CREATE UNIQUE INDEX appointment_reminders_one_live_idx ON public.appointment_reminders USING btree (appointment_id, kind, COALESCE(hours_before, (0)::numeric)) WHERE (status = ANY (ARRAY['pending'::text, 'sending'::text, 'unknown'::text]))$i$ then
    raise exception 'ROLLBACK_DRIFT: appointment_reminders_one_live_idx has changed since zella_reminder_unknown.sql';
  end if;
  -- the status constraint is dropped and put back below: only from this file's definition (or production's, which it
  -- already is); any other means a later change, which the rollback never overwrites (CodeAnt P2 on #677, DB-4)
  if (select pg_get_constraintdef(c.oid) from pg_constraint c
       where c.conrelid = 'public.appointment_reminders'::regclass and c.conname = 'appointment_reminders_status_check')
     not in ('CHECK ((status = ANY (ARRAY[''pending''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text])))',
             'CHECK ((status = ANY (ARRAY[''pending''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text, ''unknown''::text])))') then
    raise exception 'ROLLBACK_DRIFT: appointment_reminders_status_check has changed since zella_reminder_unknown.sql';
  end if;
  if exists (select 1 from public.appointment_reminders where status = 'unknown') then
    raise exception 'UNKNOWN_REMINDERS: % reminder(s) are unknown; resolve them (sent or cancelled) before this rollback',
      (select count(*) from public.appointment_reminders where status = 'unknown');
  end if;
end $$;
do $$
declare a record;
begin
  for a in select definition from public.zella_function_archive
            where migration = 'zella_reminder_unknown' and signature = 'public.zella_admin_messaging_overview(timestamptz,timestamptz)' loop
    execute a.definition;
  end loop;
  -- what it put back is production's, exactly (or it already was)
  if md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure)) <> 'c845850aab5be0ca467bfb44a9a1eb76' then
    raise exception 'RESTORE_FAILED: zella_admin_messaging_overview is not production''s version after the restore; nothing changed';
  end if;
  delete from public.zella_function_archive where migration = 'zella_reminder_unknown';
end $$;
drop function if exists public.zella_reminder_reconcile(uuid, boolean, text);
drop function if exists public.zella_hold_reminder(uuid, uuid, text, text);
alter table public.appointment_reminders drop constraint if exists appointment_reminders_status_check;
alter table public.appointment_reminders add constraint appointment_reminders_status_check
  check (status = any (array['pending', 'sending', 'sent', 'failed', 'cancelled', 'skipped']));
-- production's live index (no row is unknown now, so it covers the same rows as this file's)
do $$ begin
  if pg_get_indexdef(to_regclass('public.appointment_reminders_one_live_idx')) like '%''unknown''%' then
    drop index public.appointment_reminders_one_live_idx;
    create unique index appointment_reminders_one_live_idx on public.appointment_reminders
      (appointment_id, kind, coalesce(hours_before, 0)) where status in ('pending', 'sending');
  end if;
end $$;
commit;
