-- Exact rollback of sql/zella_reminder_unknown.sql: drops zella_hold_reminder and zella_reminder_reconcile, restores
-- production's zella_admin_messaging_overview, the claim and production's zella_schedule_reminders from zella_function_archive and production's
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
  if to_regprocedure('public.zella_claim_reminders(integer,text)') is null then
    raise exception 'ROLLBACK_DRIFT: zella_claim_reminders is missing; nothing changed';
  end if;
  if not exists (select 1 from pg_constraint c where c.conrelid = 'public.appointment_reminders'::regclass and c.conname = 'appointment_reminders_status_check') then
    raise exception 'ROLLBACK_DRIFT: appointment_reminders_status_check is missing; nothing changed';
  end if;
  if f is not null and md5(pg_get_functiondef(f)) <> '4e79415c5342acb84ab4b112f45b7a6d' then
    raise exception 'ROLLBACK_DRIFT: zella_hold_reminder has changed since zella_reminder_unknown.sql';
  end if;
  if to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)'))) <> '87d1fed406bbe36449f643aa1652fef5' then
    raise exception 'ROLLBACK_DRIFT: zella_reminder_reconcile has changed since zella_reminder_unknown.sql';
  end if;
  if to_regprocedure('public.zella_reminder_channel_stale(uuid)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_reminder_channel_stale(uuid)'))) <> '8095280e7ac228c5bd82bc62aa09a3c1' then
    raise exception 'ROLLBACK_DRIFT: zella_reminder_channel_stale has changed since zella_reminder_unknown.sql';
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
              and signature not in ('public.zella_admin_messaging_overview(timestamptz,timestamptz)', 'public.zella_claim_reminders(integer,text)',
                                    'public.zella_schedule_reminders(uuid,jsonb,text)')) then
    raise exception 'ROLLBACK_DRIFT: the archive holds rows for zella_reminder_unknown that this rollback does not restore; nothing changed';
  end if;
  if md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure)) = 'b9f11dc598915131f450eaaa2fc7a02a'
     and (select count(*) from public.zella_function_archive
           where migration = 'zella_reminder_unknown' and signature = 'public.zella_admin_messaging_overview(timestamptz,timestamptz)'
             and definition_md5 = 'c845850aab5be0ca467bfb44a9a1eb76' and md5(definition) = definition_md5) <> 1 then
    raise exception 'ROLLBACK_DRIFT: the archived production zella_admin_messaging_overview is missing or altered; nothing changed';
  end if;
  -- the claim, the same way: this file's edit of an archived version (production's, sql/zella_reminder_times.sql's or sql/zella_contact_window.sql's)
  -- needs that archive row, unaltered; without a row it must already be one of those versions (a second run)
  declare
    a record; d text := pg_get_functiondef('public.zella_claim_reminders(integer,text)'::regprocedure);
    o constant text := $o$    v_email_ok := public.zella_valid_email(c.email) and not coalesce(c.do_not_email, false);
$o$;
    n constant text := $n$    v_email_ok := public.zella_valid_email(c.email) and not coalesce(c.do_not_email, false);
    /* zella_reminder_unknown: a reminder on a channel its automation no longer sends with is never sent, whichever path
       queued it (CodeAnt P2 on #677) */
    if public.zella_reminder_channel_stale(r.id) then
      update public.appointment_reminders set status = 'skipped', error = 'channel_changed' where id = r.id; continue;
    end if;
$n$;
  begin
    select * into a from public.zella_function_archive where migration = 'zella_reminder_unknown' and signature = 'public.zella_claim_reminders(integer,text)';
    if found then
      if a.definition_md5 not in ('dc0b1d2db6e560936555f28172dabab7', 'cbe05693c4237422400b37b7abe4dff2', 'f43db5aebd8b19abd1189a7423478cab') or md5(a.definition) <> a.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: the archived zella_claim_reminders is altered; nothing changed';
      end if;
      if md5(d) <> md5(replace(a.definition, o, n)) and md5(d) <> a.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: zella_claim_reminders has changed since zella_reminder_unknown.sql';
      end if;
    elsif md5(d) not in ('dc0b1d2db6e560936555f28172dabab7', 'cbe05693c4237422400b37b7abe4dff2', 'f43db5aebd8b19abd1189a7423478cab') then
      raise exception 'ROLLBACK_DRIFT: zella_claim_reminders is not a version this rollback can leave, and its archived version is missing; nothing changed';
    end if;
  end;
  -- the replans' planner (zella_schedule_reminders), the same way: this file's edit of production's version needs that
  -- archive row, unaltered; without a row it must already be production's (a second run). Missing: the file found none
  -- to edit (production before sql/zella_reminder_times.sql), so it has no archive row; with one, something removed
  -- it since, which this rollback never recreates over
  declare
    a record; f regprocedure := to_regprocedure('public.zella_schedule_reminders(uuid,jsonb,text)'); d text;
  begin
    select * into a from public.zella_function_archive where migration = 'zella_reminder_unknown' and signature = 'public.zella_schedule_reminders(uuid,jsonb,text)';
    if f is null then
      if found then raise exception 'ROLLBACK_DRIFT: zella_schedule_reminders is missing; nothing changed'; end if;
    else d := pg_get_functiondef(f); end if;
    if f is null then null;
    elsif found then
      if a.definition_md5 <> '373e5586e6e45137b6a05b153f64f0ad' or md5(a.definition) <> a.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: the archived zella_schedule_reminders is altered; nothing changed';
      end if;
      if md5(d) not in ('3250ea4b46151f99c74bcf3d41aa2858', '373e5586e6e45137b6a05b153f64f0ad') then
        raise exception 'ROLLBACK_DRIFT: zella_schedule_reminders has changed since zella_reminder_unknown.sql';
      end if;
    elsif md5(d) <> '373e5586e6e45137b6a05b153f64f0ad' then
      raise exception 'ROLLBACK_DRIFT: zella_schedule_reminders is not production''s version, and its archived version is missing; nothing changed';
    end if;
  end;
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
            where migration = 'zella_reminder_unknown' and signature in ('public.zella_admin_messaging_overview(timestamptz,timestamptz)', 'public.zella_claim_reminders(integer,text)',
                                                                       'public.zella_schedule_reminders(uuid,jsonb,text)') loop
    execute a.definition;
  end loop;
  if md5(pg_get_functiondef('public.zella_claim_reminders(integer,text)'::regprocedure)) not in ('dc0b1d2db6e560936555f28172dabab7', 'cbe05693c4237422400b37b7abe4dff2', 'f43db5aebd8b19abd1189a7423478cab') then
    raise exception 'RESTORE_FAILED: zella_claim_reminders is not the archived version after the restore; nothing changed';
  end if;
  if to_regprocedure('public.zella_schedule_reminders(uuid,jsonb,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_schedule_reminders(uuid,jsonb,text)'))) <> '373e5586e6e45137b6a05b153f64f0ad' then
    raise exception 'RESTORE_FAILED: zella_schedule_reminders is not production''s version after the restore; nothing changed';
  end if;
  -- what it put back is production's, exactly (or it already was)
  if md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure)) <> 'c845850aab5be0ca467bfb44a9a1eb76' then
    raise exception 'RESTORE_FAILED: zella_admin_messaging_overview is not production''s version after the restore; nothing changed';
  end if;
  delete from public.zella_function_archive where migration = 'zella_reminder_unknown';
end $$;
drop function if exists public.zella_reminder_reconcile(uuid, boolean, text);
drop function if exists public.zella_reminder_channel_stale(uuid);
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
