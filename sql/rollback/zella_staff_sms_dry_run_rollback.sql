-- Undoes sql/zella_staff_sms_dry_run.sql exactly: zella_mark_staff_sms and zella_claim_staff_sms come back from
-- zella_function_archive (production's bodies, same signatures and grants), zella_staff_sms_off_reason goes, and the
-- status check is production's again. Both functions must be exactly this file's versions first, otherwise
-- ROLLBACK_DRIFT and nothing changes. Rows recorded as dry_run become 'skipped' (production's word for "not sent"),
-- keeping their reason; the sms_reason column is dropped only while no row holds a reason, otherwise it is kept with
-- its values (never deleting records, DB-4) and only its check goes. Safe to run twice.
begin;
do $$
declare a record; f record;
begin
  if to_regclass('public.zella_function_archive') is null
     or not exists (select 1 from public.zella_function_archive where migration = 'zella_staff_sms_dry_run') then
    return;   -- not applied, or already rolled back
  end if;
  if (select count(*) from public.zella_function_archive where migration = 'zella_staff_sms_dry_run') <> 2 then
    raise exception 'ROLLBACK_DRIFT: an archived original is missing';
  end if;
  for f in select * from (values ('public.zella_mark_staff_sms()', '6edb21f836499808bafd4a5917f4d5ee'),
                                 ('public.zella_claim_staff_sms(integer)', 'e1a4e95fbb43045187d99acf7bff1ac4')) t(sig, mine) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  for a in select definition from public.zella_function_archive where migration = 'zella_staff_sms_dry_run' loop
    execute a.definition;
  end loop;
  drop function if exists public.zella_staff_sms_off_reason();
  lock table public.staff_notifications in share row exclusive mode;
  update public.staff_notifications set sms_status = 'skipped' where sms_status = 'dry_run';
  alter table public.staff_notifications drop constraint if exists staff_notifications_sms_status_check;
  alter table public.staff_notifications add constraint staff_notifications_sms_status_check
    check (sms_status in ('pending', 'sending', 'done', 'skipped'));
  alter table public.staff_notifications drop constraint if exists staff_notifications_sms_reason_check;
  if not exists (select 1 from public.staff_notifications where sms_reason is not null) then
    alter table public.staff_notifications drop column if exists sms_reason;
  else
    raise notice 'staff_notifications.sms_reason kept: rows hold reasons';
  end if;
  delete from public.zella_function_archive where migration = 'zella_staff_sms_dry_run';
end $$;
commit;
